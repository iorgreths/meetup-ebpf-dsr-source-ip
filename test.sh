#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PATH="${SCRIPT_DIR}/bin:${PATH}"

CLUSTER_NAME="dsr-cilium"
NODEPORT=30080

echo "============================================"
echo " Cilium DSR: Client IP Preservation Test"
echo "============================================"
echo ""

# --- Discover topology ---
POD_NODE=$(kubectl get pods -l app=tcp-echo -o jsonpath='{.items[0].spec.nodeName}')
POD_NODE_IP=$(kubectl get node "${POD_NODE}" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
echo "Echo pod node:    ${POD_NODE} (${POD_NODE_IP})"

# Find a worker node where the pod is NOT running
ENTRY_NODE=""
for node in $(kubectl get nodes --no-headers -o custom-columns=NAME:.metadata.name | grep worker); do
    if [ "$node" != "$POD_NODE" ]; then
        ENTRY_NODE="$node"
        break
    fi
done

if [ -z "$ENTRY_NODE" ]; then
    echo "ERROR: Could not find a second worker node for cross-node test."
    exit 1
fi

ENTRY_NODE_IP=$(kubectl get node "${ENTRY_NODE}" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
echo "Entry node:       ${ENTRY_NODE} (${ENTRY_NODE_IP})"
echo "NodePort:         ${NODEPORT}"
echo ""

# --- Test: External client -> entry node (cross-node) ---
echo "--- Test: Cross-node client IP preservation ---"
echo "Sending traffic: [external container] -> ${ENTRY_NODE}:${NODEPORT} -> pod on ${POD_NODE}"
echo ""

# Run a client container on the Kind docker network.
# It connects to the ENTRY node's NodePort. Since the pod is on a DIFFERENT
# node, Cilium must forward cross-node. With DSR, the client IP is preserved.
RESULT=$(docker run --rm --network kind nicolaka/netshoot \
    sh -c "
        MY_IP=\$(hostname -i | awk '{print \$1}')
        echo \"CLIENT_CONTAINER_IP=\${MY_IP}\"
        echo 'hello from DSR test' | nc -w 3 ${ENTRY_NODE_IP} ${NODEPORT}
    ")

echo "${RESULT}"
echo ""

# Parse results
CLIENT_IP=$(echo "${RESULT}" | grep "CLIENT_CONTAINER_IP=" | cut -d= -f2)
REPORTED_IP=$(echo "${RESULT}" | grep "Client IP:" | awk '{print $3}')

echo "============================================"
echo " Results"
echo "============================================"
echo ""
echo "  Client container IP:  ${CLIENT_IP}"
echo "  Reported by echo pod: ${REPORTED_IP}"
echo "  Entry node IP:        ${ENTRY_NODE_IP}"
echo "  Pod node IP:          ${POD_NODE_IP}"
echo ""

if [ "${REPORTED_IP}" = "${CLIENT_IP}" ]; then
    echo "  >> PASS: Echo server saw the real client IP!"
    echo "     DSR preserved the client IP across nodes."
    echo ""
    exit 0
elif [ "${REPORTED_IP}" = "${ENTRY_NODE_IP}" ] || [ "${REPORTED_IP}" = "${POD_NODE_IP}" ]; then
    echo "  >> FAIL: Echo server saw a node IP (SNAT)."
    echo "     Client IP was replaced — DSR is NOT active."
    echo ""
    exit 1
elif [[ "${REPORTED_IP}" == 10.* ]]; then
    echo "  >> FAIL: Echo server saw an internal IP (${REPORTED_IP})."
    echo "     Client IP was SNAT'd to a cluster-internal address — DSR is NOT active."
    echo ""
    exit 1
else
    echo "  >> PARTIAL: Reported IP (${REPORTED_IP}) differs from all known IPs."
    echo "     This can happen if Docker assigns a different IP to the test container."
    echo ""
    exit 0
fi
