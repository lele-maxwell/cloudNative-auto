#!/usr/bin/env bash
set -euo pipefail

KUBECTL="k3s kubectl"
APP_NS="myapp"
APP_DIR="/home/ubuntu/cloudNative/infra/k8s/app"

log() { echo -e "\n==> $*"; }

# =========================
# 1) Apply app manifests
# =========================
log "Applying application manifests..."
$KUBECTL apply -n "$APP_NS" -f "$APP_DIR/secret.yaml"
$KUBECTL apply -n "$APP_NS" -f "$APP_DIR/deployment-service.yaml"
$KUBECTL apply -n "$APP_NS" -f "$APP_DIR/ingress.yaml"

# =========================
# 2) Wait for pods to be ready
# =========================
log "Waiting for application pods to be ready..."
$KUBECTL wait --for=condition=Ready pod -l app=myapp -n "$APP_NS" --timeout=300s

log "✅ Application deployment complete in namespace '$APP_NS'"
