---
layout: lead
---

# The Tradeoffs

What options do we have today?

---

# Option 1: externalTrafficPolicy: Local

```yaml
apiVersion: v1
kind: Service
metadata:
  name: my-service
spec:
  type: LoadBalancer
  externalTrafficPolicy: Local  # 👈 The magic setting
  ports:
    - port: 80
```

<div v-click>

**How it works:** Traffic only goes to pods on the **same node** that received it

</div>

---

# Option 1: externalTrafficPolicy: Local | Flow

<center>
<<< @/snippets/local-policy.mmd mermaid {scale: 0.50}
</center>

---

# Option 1: externalTrafficPolicy: Local | Tradeoff

| Pros | Cons |
|------|------|
| ✅ Source IP preserved | ❌ Traffic only to nodes with pods |
| ✅ No app changes needed | ❌ Uneven load distribution |
| ✅ Works for any L4 protocol | ❌ **Services fail** if no local pod |

<div v-click>

<br/>

> **The fundamental problem:** You trade **high availability** for **source IP preservation**

</div>

<div v-click>

<br/>

> **"Workaround"**: You would need a pod on **every** node (and node health checks for VIP/LB/etc.)

</div>

---

# Option 2: L7 Headers (X-Forwarded-For)

Use an **Ingress Controller** that adds HTTP headers:

```yaml
# Traefik, NGINX Ingress, etc. add these headers
X-Forwarded-For: 1.2.3.4
Forwarded: for=1.2.3.4
```

<div v-click>

| Pros | Cons |
|------|------|
| ✅ Works with any traffic policy | ❌ **Only HTTP/HTTPS** |
| ✅ Well-supported by apps | ❌ Can't use for TCP/UDP services |
| ✅ Multiple proxies can chain | ❌ Headers can be spoofed |

</div>

---

# What About Proxy Protocol?

**Proxy Protocol** prepends client info to TCP stream:

```
PROXY TCP4 1.2.3.4 185.150.8.128 56789 8080\r\n
<actual TCP data follows>
```

<div v-click>

**The catch:** It doesn't solve cross-node forwarding!

- Proxy Protocol works **LB → first node** ✅
- But kube-proxy still SNATs when forwarding **Node A → Node B** ❌
- **Still requires `externalTrafficPolicy: Local`** to work properly

</div>

<div v-click>

<br/>

> Proxy Protocol is a **companion** to Local policy, not a replacement

</div>

---

# Summary of Current Options

| Approach | HA | L4 Support | No App Changes | Source IP |
|----------|------|------------|----------------|-----------|
| `Cluster` (default) | ✅ | ✅ | ✅ | ❌ Lost |
| `externalTrafficPolicy` | ❌ | ✅ | ✅ | ✅ |
| `X-Forwarded-For` | ✅ | ❌ HTTP only | ⚠️ Parse header | ✅ |
| `Proxy Protocol + e.T.P.` | ❌ | ✅ | ⚠️ Parse PP | ✅ |

<div v-click>

<br/>

### 🤔 Can we have it all?

**HA + L4 + No app changes + Source IP?**

</div>
