#!/usr/bin/env bash
# Source this file to set all env vars for the DSR demo.
# Usage: source kind-dsr-vars.sh

export PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/bin:${PATH}"

CLUSTER_NAME="dsr-cilium"

# --- Node names ---
export ENTRY_NODE="dsr-cilium-worker"
export POD_NODE="dsr-cilium-worker2"

# --- Node IPs ---
export ENTRY_NODE_IP=$(kubectl get node "$ENTRY_NODE" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
export POD_NODE_IP=$(kubectl get node "$POD_NODE" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')

# --- Pod info ---
export POD_NAME=$(kubectl get pods -l app=tcp-echo -o jsonpath='{.items[0].metadata.name}')
export POD_IP=$(kubectl get pods -l app=tcp-echo -o jsonpath='{.items[0].status.podIP}')

# --- Service ---
export NODEPORT=30080

# --- Host veth interfaces (entry node / pod node) ---
ENTRY_IFLINK=$(docker exec "$ENTRY_NODE" cat /sys/class/net/eth0/iflink)
POD_IFLINK=$(docker exec "$POD_NODE" cat /sys/class/net/eth0/iflink)
export ENTRY_VETH=$(ip -br link show | awk -v idx="$ENTRY_IFLINK" '$0 ~ "^veth" {split($1,a,"@"); cmd="cat /sys/class/net/" a[1] "/ifindex"; cmd | getline ifidx; close(cmd); if (ifidx==idx) print a[1]}')
export POD_VETH=$(ip -br link show | awk -v idx="$POD_IFLINK" '$0 ~ "^veth" {split($1,a,"@"); cmd="cat /sys/class/net/" a[1] "/ifindex"; cmd | getline ifidx; close(cmd); if (ifidx==idx) print a[1]}')

# --- Cilium agent pod names ---
export CILIUM_ENTRY=$(kubectl get pods -n kube-system -l k8s-app=cilium -o jsonpath="{.items[?(@.spec.nodeName==\"$ENTRY_NODE\")].metadata.name}")
export CILIUM_POD=$(kubectl get pods -n kube-system -l k8s-app=cilium -o jsonpath="{.items[?(@.spec.nodeName==\"$POD_NODE\")].metadata.name}")

# --- Cilium endpoint ID for the echo pod ---
export ECHO_EP_ID=$(kubectl get cep "$POD_NAME" -o jsonpath='{.status.id}')

# --- Helper function: send test traffic with a configurable delay ---
# Usage: send_traffic <delay_seconds>
send_traffic() {
  docker run --rm --network kind nicolaka/netshoot \
    sh -c "sleep $1 && echo hello-dsr | nc -w 2 ${ENTRY_NODE_IP} ${NODEPORT}" \
    > /dev/null 2>&1 &
}
export -f send_traffic

# --- Write wrapper scripts (variables baked in at source time) ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KUBECTL="$(command -v kubectl)"
ECHO_IDENTITY=$(kubectl get cep "$POD_NAME" -o jsonpath='{.status.identity.id}')
TSHARK_FIELDS="-T fields -e frame.number -e frame.len -e ip.src -e ip.dst -e tcp.srcport -e tcp.dstport -e tcp.flags.str -e udp.dstport -e geneve.vni -E header=y -E separator='  '"

cat > "${SCRIPT_DIR}/cap_entry.sh" << EOF
#!/bin/bash
echo ">>> Capturing on $ENTRY_VETH (entry node $ENTRY_NODE = $ENTRY_NODE_IP)..."
sudo tshark -i $ENTRY_VETH -c 12 -f 'tcp port $NODEPORT or udp port 6081' $TSHARK_FIELDS
EOF

cat > "${SCRIPT_DIR}/cap_pod.sh" << EOF
#!/bin/bash
echo ">>> Capturing on $POD_VETH (pod node $POD_NODE = $POD_NODE_IP)..."
sudo tshark -i $POD_VETH -c 10 -f 'udp port 6081 or (tcp and host $ENTRY_NODE_IP)' $TSHARK_FIELDS
EOF

cat > "${SCRIPT_DIR}/cap_geneve.sh" << EOF
#!/bin/bash
echo ">>> Capturing GENEVE option on $ENTRY_VETH..."
sudo tshark -i $ENTRY_VETH -a duration:8 -f 'udp port 6081 and dst host $POD_NODE_IP' -V 2>&1 | /bin/grep -B 15 'Unknown Option Data'
EOF

cat > "${SCRIPT_DIR}/cap_monitor.sh" << EOF
#!/bin/bash
echo ">>> cilium monitor on $POD_NODE (pod node)..."
timeout 10 $KUBECTL exec -n kube-system $CILIUM_POD -- cilium monitor --type trace > /tmp/cm.txt 2>&1
/bin/grep -E '$ECHO_IDENTITY|$POD_IP' /tmp/cm.txt
EOF

chmod +x "${SCRIPT_DIR}/cap_entry.sh" "${SCRIPT_DIR}/cap_pod.sh" "${SCRIPT_DIR}/cap_geneve.sh" "${SCRIPT_DIR}/cap_monitor.sh"

echo "=== DSR Demo Environment ==="
echo "Entry node:   $ENTRY_NODE ($ENTRY_NODE_IP)  veth=$ENTRY_VETH  cilium=$CILIUM_ENTRY"
echo "Pod node:     $POD_NODE ($POD_NODE_IP)  veth=$POD_VETH  cilium=$CILIUM_POD"
echo "Echo pod:     $POD_NAME ($POD_IP)  endpoint=$ECHO_EP_ID"
echo "NodePort:     $NODEPORT"
echo "============================="
