#!/usr/bin/env bash
set -euo pipefail

CLUSTER_NAME="dsr-cilium"

echo ">> Deleting Kind cluster '${CLUSTER_NAME}'..."
kind delete cluster --name "${CLUSTER_NAME}"

echo ">> Removing any leftover test containers..."
docker rm -f dsr-test-client 2>/dev/null || true

echo ">> Done."
