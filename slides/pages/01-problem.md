---
layout: lead
---

# The Source IP Problem

Why do we even care?

---

# Why Source IP Matters

<div v-click="1">

- **Security** - Rate limiting, IP-based access control, blocking attackers
- **Compliance** - Audit logs require real client IPs
- **Geolocation** - Geo-based routing and content delivery
- **Analytics** - Real visitor tracking and metrics
- **Communication** - Clients that are identified by their IP and comm. is initiated by server directly
- **AI** - The AI's response is more costly than the request.

</div>

<div v-click="2">

<br/>

> Without source IP, your pods see the **node's IP** instead of the **client's IP**

</div>

---

# What Happens by Default?

With `externalTrafficPolicy: Cluster` (the default):

<center>
<<< @/snippets/snat-problem.mmd mermaid {scale: 0.55}
</center>

---

# The SNAT Problem

When traffic **crosses nodes**, kube-proxy performs **Source NAT**:

```
Original: Client IP (1.2.3.4) → VIP → Node A → Node B → Pod
                                              ↓
                                        SNAT happens!
                                              ↓
Pod sees:  Node A IP (85.217.172.142) ❌
```

<div v-click>

<br/>

**Why does this happen?**

- kube-proxy needs return traffic to come back through the same path
- Without SNAT, the pod would reply directly to the client → asymmetric routing fails

</div>
