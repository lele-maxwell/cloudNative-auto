#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
NAMESPACE="cnpg-sys"
MANIFEST_DIR="/home/ubuntu/cloudNative/infra/k8s/cnpg"
KUBECTL="k3s kubectl"   # Use k3s kubectl

# =========================
# FUNCTIONS
# =========================
log() { echo -e "\n==> $*"; }

apply_yaml() {
  local file=$1
  log "Applying $file ..."
  # Server-side apply to avoid conflicts and handle existing resources
  $KUBECTL apply -n "$NAMESPACE" --server-side -f "$file"
}

# =========================
# APPLY CNPG MANIFESTS IN ORDER
# =========================
# 1) CloudNative-PG CRD / controller
apply_yaml "$MANIFEST_DIR/cloudnative-pg.yaml"

# 2) Secret
apply_yaml "$MANIFEST_DIR/secret.yaml"

# 3) Cluster
apply_yaml "$MANIFEST_DIR/cluster.yaml"

# =========================
# WAIT FOR PODS TO BE READY
# =========================
log "Waiting for CNPG cluster pods to be ready..."
$KUBECTL wait --for=condition=Ready pod -l "postgresql.k8s.enterprisedb.io/cluster=$NAMESPACE" -n "$NAMESPACE" --timeout=600s || log "Pods may take longer to become ready."

# =========================
# FINAL CHECK
# =========================
log "CNPG deployment completed!"
$KUBECTL get pods -n "$NAMESPACE"
$KUBECTL get cluster -n "$NAMESPACE"
