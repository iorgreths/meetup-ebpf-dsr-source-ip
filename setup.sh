#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${SCRIPT_DIR}/bin"
CLUSTER_NAME="dsr-cilium"

# Latest versions as of 2026-02-12
KUBECTL_VERSION="v1.35.1"
CILIUM_CLI_VERSION="v0.19.0"

export PATH="${BIN_DIR}:${PATH}"
mkdir -p "${BIN_DIR}"

echo "============================================"
echo " Kind + Cilium DSR Setup"
echo "============================================"
echo ""

# --- Install kubectl if not available ---
if ! command -v kubectl &>/dev/null; then
    echo ">> Installing kubectl ${KUBECTL_VERSION}..."
    curl -sLo "${BIN_DIR}/kubectl" \
        "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
    chmod +x "${BIN_DIR}/kubectl"
    echo "   Installed to ${BIN_DIR}/kubectl"
else
    echo ">> kubectl already available: $(command -v kubectl)"
fi
echo "   Version: $(kubectl version --client 2>&1 | head -1)"
echo ""

# --- Install Cilium CLI if not available ---
if ! command -v cilium &>/dev/null; then
    echo ">> Installing Cilium CLI ${CILIUM_CLI_VERSION}..."
    curl -sL \
        "https://github.com/cilium/cilium-cli/releases/download/${CILIUM_CLI_VERSION}/cilium-linux-amd64.tar.gz" \
        | tar -xz -C "${BIN_DIR}"
    echo "   Installed to ${BIN_DIR}/cilium"
else
    echo ">> Cilium CLI already available: $(command -v cilium)"
fi
echo "   Version: $(cilium version --client 2>&1 | head -1)"
echo ""

# --- Delete existing cluster if present ---
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
    echo ">> Deleting existing Kind cluster '${CLUSTER_NAME}'..."
    kind delete cluster --name "${CLUSTER_NAME}"
    echo ""
fi

# --- Create Kind cluster ---
echo ">> Creating Kind cluster '${CLUSTER_NAME}' (1 control-plane + 2 workers)..."
kind create cluster --name "${CLUSTER_NAME}" --config "${SCRIPT_DIR}/kind-config.yaml"
echo ""

echo ">> Nodes (will be NotReady until Cilium is installed):"
kubectl get nodes -o wide
echo ""

# --- Install Cilium with DSR ---
echo ">> Installing Cilium with DSR mode (geneve dispatch)..."
cilium install \
    --set kubeProxyReplacement=true \
    --set loadBalancer.mode=dsr \
    --set loadBalancer.dsrDispatch=geneve \
    --set tunnelProtocol=geneve \
    --set bpf.masquerade=true \
    --set k8s.requireIPv4PodCIDR=true
echo ""

echo ">> Waiting for Cilium agents to be ready..."
kubectl -n kube-system wait --for=condition=Ready pod -l k8s-app=cilium --timeout=300s
echo ""

# Wait for nodes to become Ready (CNI is now installed)
echo ">> Waiting for all nodes to be Ready..."
kubectl wait --for=condition=Ready nodes --all --timeout=120s
echo ""

echo ">> Cilium status:"
cilium status || true
echo ""

echo ">> Nodes:"
kubectl get nodes -o wide
echo ""

# --- Deploy echo server ---
echo ">> Deploying TCP echo server (pinned to ${CLUSTER_NAME}-worker2)..."
kubectl apply -f "${SCRIPT_DIR}/echo-server.yaml"
echo ""

echo ">> Waiting for echo pod to be ready..."
kubectl wait --for=condition=Ready pod -l app=tcp-echo --timeout=180s
echo ""

echo ">> Echo pod status:"
kubectl get pods -l app=tcp-echo -o wide
echo ""

# --- Show Cilium DSR config summary ---
echo ">> Cilium DSR configuration:"
echo "   bpf-lb-mode:         $(cilium config view 2>/dev/null | awk '/^bpf-lb-mode /{print $2}')"
echo "   bpf-lb-dsr-dispatch: $(cilium config view 2>/dev/null | awk '/^bpf-lb-dsr-dispatch /{print $2}')"
echo "   tunnel-protocol:     $(cilium config view 2>/dev/null | awk '/^tunnel-protocol /{print $2}')"
echo "   kube-proxy-replace:  $(cilium config view 2>/dev/null | awk '/^kube-proxy-replacement /{print $2}')"
echo ""

echo "============================================"
echo " Setup complete!"
echo ""
echo " Echo pod is on: $(kubectl get pods -l app=tcp-echo -o jsonpath='{.items[0].spec.nodeName}')"
echo " NodePort: 30080"
echo ""
echo " Run: ./test.sh"
echo "============================================"
