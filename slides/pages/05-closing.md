---
layout: lead
---

# Closing Remarks

---

# Summary

<div v-click="1">

### The Problem
- `externalTrafficPolicy: Cluster` + cross-node traffic = **SNAT** => Source IP lost

</div>

<div v-click="2">

### The Tradeoffs
- **Local policy:** Preserves IP but sacrifices HA
- **L7 headers:** HTTP only, requires header parsing
- **Proxy Protocol:** Still needs Local policy

</div>

<div v-click="3">

### The Solution
- **Cilium DSR:** HA + L4 + Source IP preserved + No app changes
- Uses Geneve encapsulation to carry DSR metadata across nodes

</div>

---

# When Does DSR Shine?

<div class="grid grid-cols-2 gap-8 mt-4">

<div>

### Best For DSR

- AI/ML inference (asymmetric traffic)
- API gateways, CDN, streaming
- Image/video generation services
- Multiple workers behind one LB
- Mixed link speeds in cluster
- Preserving client source IP

</div>

<div>

### SNAT Still OK For

- Symmetric traffic patterns
- most web HTTPS
- Uniform high-speed links, few workers
- Simple debugging (single path)
- When client IP not needed

</div>

</div>

---

# References

- [Cilium Documentation - DSR](https://docs.cilium.io/en/stable/network/kubernetes/kubeproxy-free/#dsr-mode)
- [Kubernetes - Source IP](https://kubernetes.io/docs/tutorials/services/source-ip/)
- [HAProxy - Proxy Protocol Spec](https://www.haproxy.org/download/1.8/doc/proxy-protocol.txt)
- [Exoscale SKS Documentation](https://community.exoscale.com/documentation/sks/)
- [Cilium Hetzner Performance Testing](https://cilium.io/blog/2023/01/25/hetzner-performance-testing/)
- [Architecture: The 10G eBPF Edge with OPNsense & Istio-Ready Cilium DSR](https://www.fracturedarchitecture.com/architecture-the-10g-ebpf-edge-with-opnsense-istio-ready-cilium-dsr/)
- [Bringing eBPF and Cilium to GKE](https://cloud.google.com/blog/products/containers-kubernetes/bringing-ebpf-and-cilium-to-google-kubernetes-engine)
- [Amazon Titain Image Generator G1 Models](https://docs.aws.amazon.com/bedrock/latest/userguide/model-parameters-titan-image.html)
- [OpenAI: How to Count Tokens with Tiktoken](https://developers.openai.com/cookbook/examples/how_to_count_tokens_with_tiktoken)

---
layout: lead
---

# Thank You

Questions?

---
layout: empty
---

<div class="flex flex-col items-center">
<br/><br/><br/>

<QRCode
    :width="300"
    :height="300"
    type="svg"
    data="https://github.com/dklesev"
    :margin="10"
    :imageOptions="{ margin: 10 }"
    :dotsOptions="{ type: 'extra-rounded', color: '#00AEEF' }"
    :cornersSquareOptions="{ type: 'dot', color: '#000000' }"
    :cornersDotOptions="{ type: 'dot', color: '#000000' }"
    image="theme/ebpf-icon.png"
/>

</div>
