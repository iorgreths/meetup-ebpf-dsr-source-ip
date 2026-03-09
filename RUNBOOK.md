# Cilium DSR Deep-Dive Runbook

## Architecture

```
                      Kind Docker Network (172.19.0.0/16)

  ┌──────────────────┐        ┌───────────────────────┐          ┌───────────────────────┐
  │  Client (docker) │──TCP──▶│  ENTRY NODE (worker)  │──GENEVE─▶│  POD NODE (worker2)   │
  │  172.19.0.x      │        │  172.19.0.4           │  tunnel  │  172.19.0.3           │
  │                  │◀────────────────────────────────────DSR───│  echo pod: 10.244.2.40│
  └──────────────────┘  reply with src=172.19.0.4:30080          └───────────────────────┘
```

**Forward path:** Client → Entry Node:30080 → GENEVE encap → Pod Node → echo pod <br>
**Return path (DSR):** echo pod → Pod Node → **direct to Client** (bypasses Entry Node!)

---

## Prerequisites

```bash
# Run setup (creates Kind cluster, installs Cilium with DSR, deploys echo server)
./setup.sh

# Load all env vars into your shell
source kind-dsr-vars.sh
```

---

## Step 1: Verify DSR Configuration

Confirm Cilium is running in DSR mode with GENEVE dispatch.

```bash
cilium config view | /bin/grep -E "^(bpf-lb-mode|bpf-lb-dsr-dispatch|tunnel-protocol|kube-proxy-replacement) "
```

> Note: `cilium config view` is a **CLI** command (runs on the host). <br>
> Inside the agent pod, the equivalent is `kubectl exec -n kube-system $CILIUM_ENTRY -- cilium config -a`.

**Expected output:**
```
bpf-lb-dsr-dispatch                               geneve
bpf-lb-mode                                       dsr
kube-proxy-replacement                            true
tunnel-protocol                                   geneve
```

---

## Step 2: Examine BPF Load Balancer Entries

Show how Cilium's BPF datapath maps the NodePort to the backend pod, with the `dsr` flag.

```bash
kubectl exec -n kube-system $CILIUM_ENTRY -- cilium bpf lb list | \
  /bin/grep -E "30080|ADDRESS"
```

**Expected output:**
```
SERVICE ADDRESS             BACKEND ADDRESS (REVNAT_ID) (SLOT)
172.19.0.4:30080/TCP (0)    0.0.0.0:0 (7) (0) [NodePort, dsr]
172.19.0.4:30080/TCP (1)    10.244.2.40:9999/TCP (7) (1)
0.0.0.0:30080/TCP (0)       0.0.0.0:0 (6) (0) [NodePort, non-routable, dsr]
0.0.0.0:30080/TCP (1)       10.244.2.40:9999/TCP (6) (1)
```

Key: `[NodePort, dsr]` — Cilium marks this service for DSR processing.

---

## Step 3: Packet Capture — Entry Node (tshark)

Capture on the entry node's host veth to see:
- Original TCP packets arriving from client → `172.19.0.4:30080`
- GENEVE-encapsulated packets forwarded to pod node, **client IP preserved**
- **No reply packets** going back through this interface (DSR bypasses entry node)

> **Terminal 1** — start tshark (it waits for packets):
```bash
sudo tshark -i $ENTRY_VETH -c 10 \
  -f "tcp port 30080 or udp port 6081" \
  -T fields \
  -e frame.number -e frame.len \
  -e ip.src -e ip.dst \
  -e tcp.srcport -e tcp.dstport \
  -e tcp.flags.str \
  -e udp.dstport -e geneve.vni \
  -E header=y -E separator='  '
```

> **Terminal 2** — send test traffic through the entry node's NodePort:
```bash
docker run --rm --network kind nicolaka/netshoot \
  sh -c "echo 'hello-dsr' | nc -w 2 $ENTRY_NODE_IP $NODEPORT"
```

**Expected output (Terminal 1):**
```
frame.number  frame.len  ip.src                   ip.dst                    tcp.srcport  tcp.dstport  tcp.flags str  udp.dstport  geneve.vni
1             74         172.19.0.5               172.19.0.4                XXXXX        30080        ··········S·
2             136        172.19.0.4,172.19.0.5    172.19.0.3,10.244.2.40   XXXXX        9999         ··········S·   6081         0x000002
```

**What to observe:**
- **Packet 1** (74 bytes): Original SYN from client `172.19.0.5` to NodePort `172.19.0.4:30080`
- **Packet 2** (136 bytes): Same SYN encapsulated in GENEVE (outer: `172.19.0.4→172.19.0.3`, inner: `172.19.0.5→10.244.2.40:9999`)
- **62 bytes overhead** = GENEVE headers (outer Ethernet + IP + UDP + GENEVE + inner Ethernet)
- **Client IP `172.19.0.5` preserved** in the inner GENEVE packet — no SNAT!
- **No reply traffic** — replies go directly from pod node to client (DSR)

---

## Step 4: Packet Capture — Pod Node (tshark)

Capture on the pod node's host veth to see:
- GENEVE-encapsulated requests arriving from entry node
- **Direct replies to client** with source rewritten to `172.19.0.4:30080` (the NodePort address)

> **Terminal 1** — start tshark on pod node veth:
```bash
sudo tshark -i $POD_VETH -c 10 \
  -f "udp port 6081 or (tcp and host 172.19.0.4)" \
  -T fields \
  -e frame.number -e frame.len \
  -e ip.src -e ip.dst \
  -e tcp.srcport -e tcp.dstport \
  -e tcp.flags.str \
  -e udp.dstport -e geneve.vni \
  -E header=y -E separator='  '
```

> **Terminal 2** — send test traffic:
```bash
docker run --rm --network kind nicolaka/netshoot \
  sh -c "echo 'hello-dsr' | nc -w 2 $ENTRY_NODE_IP $NODEPORT"
```

**Expected output (Terminal 1):**
```
frame.number  frame.len  ip.src                   ip.dst                    tcp.srcport  tcp.dstport  tcp.flags.str  udp.dstport  geneve.vni
1             136        172.19.0.4,172.19.0.5    172.19.0.3,10.244.2.40   XXXXX        9999         ··········S·   6081         0x000002
2             74         172.19.0.4               172.19.0.5                30080        XXXXX        ·······A··S·
```

**What to observe:**
- **Packet 1** (136 bytes): GENEVE-encapsulated SYN arrives from entry node
- **Packet 2** (74 bytes): SYN-ACK reply goes **directly to client** `172.19.0.5`, **no GENEVE**!
- **Source IP rewritten**: Reply source is `172.19.0.4:30080` (NodePort address), not `10.244.2.40:9999` (pod address)
- The pod node uses the DSR metadata from the GENEVE option to know what source address to use

---

## Step 5: Cilium Monitor — See the DSR Source Rewrite

This is the smoking gun. Cilium monitor on the pod node shows two trace events for each reply packet — the **pre-rewrite** and **post-rewrite** source addresses.

> **Terminal 1** — start cilium monitor on the pod node:
```bash
kubectl exec -n kube-system $CILIUM_POD -- cilium monitor --type trace
```

> **Terminal 2** — send test traffic:
```bash
docker run --rm --network kind nicolaka/netshoot \
  sh -c "echo 'hello-dsr' | nc -w 2 $ENTRY_NODE_IP $NODEPORT"
```

**Key lines to look for (Terminal 1):**
```
-> endpoint 405 ... identity world->10497 ... orig-ip 172.19.0.5: 172.19.0.5:XXXXX -> 10.244.2.40:9999 tcp SYN
-> network flow ... identity 10497->world ... 10.244.2.40:9999 -> 172.19.0.5:XXXXX tcp SYN, ACK
-> network flow ... identity 10497->unknown ... 172.19.0.4:30080 -> 172.19.0.5:XXXXX tcp SYN, ACK
```

**What to observe:**
- **Line 1**: Request arrives at endpoint 405 (echo pod). `orig-ip 172.19.0.5` = client IP preserved!
- **Line 2**: Reply BEFORE DSR rewrite: source is `10.244.2.40:9999` (pod's real address)
- **Line 3**: Reply AFTER DSR rewrite: source is `172.19.0.4:30080` (NodePort address)
- This is where the BPF program rewrites the source IP/port so the client sees the reply as coming from the original NodePort

Press `Ctrl-C` to stop cilium monitor.

---

## Step 6: GENEVE DSR Option Decode

The entry node encodes the service address in a GENEVE TLV option so the pod node knows what source to use in replies.

> **Terminal 1** — capture GENEVE packets and extract the DSR option:
```bash
sudo tshark -i $ENTRY_VETH -a duration:8 -f "udp port 6081 and dst host $POD_NODE_IP" -V 2>&1 | \
  /bin/grep -B 15 "Unknown Option Data"
```

> **Terminal 2** — send traffic:
```bash
docker run --rm --network kind nicolaka/netshoot \
  sh -c "echo 'hello-dsr' | nc -w 2 $ENTRY_NODE_IP $NODEPORT"
```

**Expected output (Terminal 1):**
```
Generic Network Virtualization Encapsulation, VNI: 0x000002
    Version: 0
    Length: 12 bytes
    ...
    Options: (12 bytes)
        Unknown, Class: Unassigned (0x014b) Type: 0x81 (Critical)
            Unknown Option Data: ac13000475800000
```

**Decoding the DSR option:**
- Class `0x014b` (331) + Type `0x81`: Cilium's DSR GENEVE option
- Data `ac13000475800000`:
  - `ac130004` = `172.19.0.4` (NodePort IP, hex: ac=172, 13=19, 00=0, 04=4)
  - `7580` = `30080` (NodePort, hex: 0x7580 = 30080 decimal)
  - `0000` = padding

This option tells the pod node: "When replying, use source `172.19.0.4:30080`."

---

## Step 7: Functional Test

Run the end-to-end test to confirm client IP is preserved.

```bash
./test.sh
```

**Expected output:**
```
  Client container IP:  172.19.0.x
  Reported by echo pod: 172.19.0.x   <-- SAME as client!
  Entry node IP:        172.19.0.4   <-- NOT this (would mean SNAT)
  Pod node IP:          172.19.0.3   <-- NOT this either

  >> PASS: Echo server saw the real client IP!
     DSR preserved the client IP across nodes.
```

---

## Cleanup

```bash
./teardown.sh
```
