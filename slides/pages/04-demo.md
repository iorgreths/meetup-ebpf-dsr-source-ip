---
layout: lead
---

# DEMO

kube-proxy vs Cilium DSR

Available at: [github.com/iorgreths/meetup-ebpf-dsr-source-ip/demos](https://github.com/iorgreths/meetup-ebpf-dsr-source-ip/tree/main/demos)

---

# SNAT Mode: Return Path Through LB Node

<div class="text-sm">

### Request Path (Client → Server)

```
Client (192.168.1.202)  ───100 Mbps───▶  LB Node (192.168.1.11)  ───1 Gbps───▶  Pod Node (192.168.1.13)
```

<br/>

### Response Path (Server → Client) <span class="text-red-400 font-bold animate-pulse">⚠ BOTTLENECK</span>

```
Client (192.168.1.202)  ◀───100 Mbps───  LB Node (192.168.1.11)  ◀───1 Gbps───  Pod Node (192.168.1.13)
                                          ▲ 100 Mbps LIMIT
```

</div>

<br/>
<br/>
<div v-click>

> All response traffic must traverse the LB node. With a **100 Mbps port limit**, the 1 Gbps backend→LB link floods the LB node's ingress, causing **TCP congestion collapse** (5,431 retransmits) and effective throughput of only **10.6 Mbps**.

</div>

---

# DSR Mode: Direct Return to Client

<div class="text-sm">

### Request Path (Client → Server)

```
Client (192.168.1.202)  ───100 Mbps───▶  LB Node (192.168.1.11)  ───1 Gbps───▶  Pod Node (192.168.1.13)
```

<br/>

### Response Path (Server → Client) <span class="text-green-400 font-bold">✓ DIRECT — 1 Gbps!</span>

```
Client (192.168.1.202)  ◀═══ 1 Gbps DIRECT ═══  Pod Node (192.168.1.13)

                        LB Node -- BYPASSED for responses
```

</div>

<br/>
<br/>
<div v-click>

> Response traffic goes **directly from backend to client** at full **1 Gbps**, completely bypassing the 100 Mbps LB node. Result: **936 Mbps** throughput.

</div>

---

<style>
.small {
    font-size: 0.7em;
}
</style>

# Why DSR Matters for AI Inference

AI inference has fundamentally asymmetric traffic — small requests, large responses

<div class="grid grid-cols-2 gap-6 mt-2">

<div>

### The Asymmetry Problem

| Direction | Size |
|-----------|------|
| Request (Inbound) | ~1-50 KB |
| Response (Outbound) | ~10 KB - 10 MB |

Response traffic can be **10-1000x** larger than request traffic, depending on the workload

</div>

<div>

### Inference Workload Examples

| Workload | In | Out |
|----------|-----|------|
| LLM Streaming | 1-50 KB | 10-100 KB |
| Image Gen | ~1 KB | 1-10 MB |
| Batch Embeddings | ~10 KB | ~6 MB |
| Video Analysis | ~2 MB frame | ~50 KB |

</div>

</div>

<div class="small">

*Sizes derived from typical API response formats. Image generation based on 1024×1024 PNG output. LLM token sizes based on ~4 chars/token average.

</div>

---

# Why DSR Matters for AI Inference (2)

<div>

> With SNAT, **all inference response traffic** is funneled through the LB node's NIC.
> 
> GPU nodes are expensive, their output shouldn't be bottlenecked by a non-GPU LB node.
> 
> **DSR eliminates this funnel entirely.**

</div>

---

# N:1 Oversubscription — The Real-World Problem

Even at uniform link speeds, multiple workers saturate the LB node's return path

<div class="grid grid-cols-2 gap-6 mt-4">

<div>

### SNAT: Workers share LB bandwidth

| Workers | Status |
|---------|--------|
| 1 worker (500 Mbps) | ✅ OK (< 1 Gbps) |
| 2 workers (1,000 Mbps) | ⚠️ Marginal (= 1 Gbps) |
| 3+ workers (1,500+ Mbps) | ❌ Congestion collapse |

</div>

<div>

### DSR: Workers respond directly

| Workers | Throughput |
|---------|------------|
| 1 worker | Up to 1 Gbps |
| 2 workers | Up to 2 Gbps aggregate |
| N workers | Up to N × 1 Gbps (linear) |

<div class="text-sm text-gray-400 mt-2">LB Node — only handles small inbound requests</div>

</div>

</div>

---

# N:1 Oversubscription (2)

> **This is what our DEMO simulates.** 
> 
> We limited the LB node to 100 Mbps to demonstrate what happens when return traffic exceeds LB capacity.
> 
> In production, the same effect occurs naturally when **N worker nodes × response bandwidth > LB node NIC capacity**.
> 
> DSR throughput **scales linearly** with worker count.
> 
> SNAT is **capped at LB node bandwidth**.

<div>



</div>
