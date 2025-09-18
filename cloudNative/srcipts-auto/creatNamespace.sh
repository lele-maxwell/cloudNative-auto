#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
NAMESPACES=(
  "argocd"
  "cnpg-sys"
  "drone"
  "gitops"
  "linkerd"
  "linkerd-viz"
  "myapp"
)

# =========================
# FUNCTIONS
# =========================
log() { echo -e "\n==> $*"; }

create_namespace() {
  local ns="$1"
  if k3s kubectl get namespace "$ns" >/dev/null 2>&1; then
    log "Namespace '$ns' already exists. Skipping..."
  else
    log "Creating namespace '$ns'..."
    k3s kubectl create namespace "$ns"
  fi
}

# =========================
# MAIN
# =========================
log "Starting namespace creation..."
for ns in "${NAMESPACES[@]}"; do
  create_namespace "$ns"
done

log "✅ All required namespaces are ready."
