#!/usr/bin/env bash
set -euo pipefail

# === Configuration ===
NAMESPACE="argocd"
LOCAL_REGISTRY="registry.local:5000"
ARGOCD_VERSION="v3.1.5"
MANIFESTS_DIR="/home/ubuntu/cloudNative/infra/k8s/argocd/"
GITOPS_REPO="http://gitea.local/gitops-repo.git"
APP_NAMESPACE="myapp"

# Local image references
ARGOCD_IMAGE="$LOCAL_REGISTRY/argoproj/argocd:$ARGOCD_VERSION"
DEX_IMAGE="ghcr.io/dexidp/dex:v2.44.0"
REDIS_IMAGE="redis:7.2.7-alpine"

log() { echo -e "\n==> $*"; }

# === 1. Create namespace ===
log "Creating namespace: $NAMESPACE"
k3s kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | k3s kubectl apply -f -

# === 2. Prepare manifests ===
log "Preparing ArgoCD manifests..."
mkdir -p "$MANIFESTS_DIR"
if [ ! -f "$MANIFESTS_DIR/install.yaml" ]; then
  curl -sSL -o "$MANIFESTS_DIR/install.yaml" \
    https://raw.githubusercontent.com/argoproj/argo-cd/$ARGOCD_VERSION/manifests/install.yaml
fi

# === 3. Patch manifests to use local registry ===
log "Patching manifests to use local images..."
sed -i "s#quay.io/argoproj/argocd:.*#$ARGOCD_IMAGE#g" "$MANIFESTS_DIR/install.yaml"
sed -i "s#ghcr.io/dexidp/dex:.*#$DEX_IMAGE#g" "$MANIFESTS_DIR/install.yaml"
sed -i "s#public.ecr.aws/docker/library/redis:.*#$REDIS_IMAGE#g" "$MANIFESTS_DIR/install.yaml"

# === 4. Install ArgoCD ===
log "Installing ArgoCD..."
k3s kubectl apply -n "$NAMESPACE" -f "$MANIFESTS_DIR/install.yaml"

# === 5. Wait for pods ===
log "Waiting for ArgoCD deployments to become available..."
k3s kubectl wait --for=condition=Available deployment --all -n "$NAMESPACE" --timeout=600s

# === 6. Print admin password ===
log "ArgoCD Admin password:"
k3s kubectl -n "$NAMESPACE" get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d; echo

# === 7. Expose ArgoCD Server (NodePort) ===
log "Exposing ArgoCD server via NodePort..."
k3s kubectl patch svc argocd-server -n "$NAMESPACE" \
  -p '{"spec": {"type": "NodePort"}}'

# === 8. Create GitOps Application ===
log "Creating GitOps Application..."
k3s kubectl apply -f /home/ubuntu/cloudNative/infra/gitops/argocd/application.yaml

log "✅ Offline ArgoCD installation complete with GitOps Application!"
