---
layout: lead
---

# Direct Server Return

The real solution with Cilium

---

# What is DSR?

**Direct Server Return (DSR)** is a load balancing technique where:

<div v-click="1">

1. **Request path:** Client → LB → Node A → Node B (pod)
2. **Response path:** Pod → **directly to Client** (bypasses Node A!)

</div>

<div v-click="2">

<br/>

### Why does this help?

- The pod can reply directly because it knows the **original client IP**
- No SNAT needed → source IP is **preserved at the packet level**
- Works with `externalTrafficPolicy: Cluster` → **full HA**

</div>

---

# Why Cilium?

<div class="grid grid-cols-2 gap-8">

<div>

### Traditional kube-proxy
- Uses iptables/IPVS
- Must SNAT for routing
- No DSR support

</div>

<div v-click>

### Cilium with eBPF
- Replaces kube-proxy entirely
- **Native DSR support**
- Preserves source IP in packet
- DSR Tunneling: Encapsulates DSR metadata via Geneve

</div>

</div>

<div v-click>

<br/>

```yaml
# cilium-values.yaml
kubeProxyReplacement: true
loadBalancer:
  mode: dsr
  dsrDispatch: geneve
```

</div>

---
layout: two-cols
---

# DSR Packet Flow

<<< @/snippets/dsr-flow.mmd mermaid {scale: 0.35}


::right::

# DSR Considerations

<div v-click="1">

* Most NLBs are stateful and use Destination NAT (DNAT)
* DSR needs the asymetric path
  * IP needs to be spoofed
  * or the NLB must be stateless
  * or spoof-protection must be disabled
* Another Alternative is the [Border Gateway Protocol (BGP)](https://www.cloudflare.com/en-gb/learning/security/glossary/what-is-bgp/)

</div>

---

# The Geneve Magic

When traffic must cross nodes, Cilium:

<div v-click="1">

1. **Encapsulates** the original packet in a Geneve tunnel
2. **Preserves** the original source IP in the inner packet
3. **Adds DSR metadata** (NLB IP for reply)

</div>

<div v-click="2">

```
┌─────────────────────────────────────────────────────────┐
│ Outer IP: src=Node A, dst=Node B                        │
├─────────────────────────────────────────────────────────┤
│ Geneve Header: DSR info (NLB IP: 185.150.8.128)         │
├─────────────────────────────────────────────────────────┤
│ Inner IP: src=1.2.3.4 (Client!) dst=Pod IP              │
└─────────────────────────────────────────────────────────┘
```

</div>

<div v-click="3">

The pod sees **1.2.3.4** as source IP, and replies using the **NLB IP** as source!

</div>

---

# Configuration


### 1. K8S Cluster Setup

```yaml {1-7}{lines: true}
# Example: Kind Cluster
# No default CNI and no kube-proxy
kind: Cluster
apiVersion: "kind.x-k8s.io/v1alpha4"
networking:
  disableDefaultCNI: true
  kubeProxyMode: none
```

<div v-click>

### 2. Cilium Helm Values

```yaml {1-7}{lines: true}
kubeProxyReplacement: true
routingMode: tunnel
tunnelProtocol: geneve

loadBalancer:
  mode: dsr
  dsrDispatch: geneve
```

</div>

---

# Verification: BPF LB Tables

```bash {}{lines: true, maxHeight: '10em'}
$ cilium bpf lb list
SERVICE ADDRESS          BACKEND ADDRESS
85.217.173.6:31000/TCP   0.0.0.0:0 (16) (0) [NodePort, dsr]
0.0.0.0:31000/TCP        192.168.1.36:8080/TCP (15) (1)
```

<div v-click>

The **`[NodePort, dsr]`** flag confirms DSR is active!

</div>

<div v-click>

### Hubble Flow Evidence

```bash {}{lines: true, maxHeight: '8em'}
# Traffic from external client to pod
1.2.3.4:9063 (world) -> tcp-echo:8080 to-overlay FORWARDED

# to-overlay = sent via Geneve tunnel with DSR
```

</div>

---

# Reply Rewrite

When the pod replies, eBPF rewrites the source:

<div class="grid grid-cols-2 gap-4">

<div>

### Without DSR
```
src: 10.0.1.50 (Pod IP)
dst: 1.2.3.4 (Client)
❌ Client rejects!
```

</div>

<div v-click>

### With DSR
```
src: 185.150.8.128 (Service IP)
dst: 1.2.3.4 (Client)
✅ Client accepts!
```

</div>

</div>

<div v-click>

<br/>

The reply bypasses Node A entirely → **Direct Server Return**

</div>

---

# The Full Picture

| Feature | Default | e.T.P.: Local | X-Forwarded-For | DSR |
|---------|---------|-------|-----|-----|
| High Availability | ✅ | ❌ | ✅ | ✅ |
| Source IP Preserved | ❌ | ✅ | ✅ | ✅ |
| Works for L4 (TCP/UDP) | ✅ | ✅ | ❌ | ✅ |
| No App Changes | ✅ | ✅ | ⚠️ | ✅ |

<div v-click>

<br/>

### DSR = Best of all worlds 🎉

</div>
