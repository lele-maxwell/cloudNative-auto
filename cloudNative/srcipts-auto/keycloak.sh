#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
NAMESPACE="myapp"
MANIFEST_DIR="/home/ubuntu/cloudNative/infra/k8s/keycloak"
KUBECTL="k3s kubectl"

KEYCLOAK_DATA="/mnt/keycloak-data"
KEYCLOAK_IMPORT="/mnt/keycloak-import"
REALM_JSON="$KEYCLOAK_IMPORT/myrealm.json"

# =========================
# FUNCTIONS
# =========================
log() { echo -e "\n==> $*"; }

ensure_dir() {
  local dir=$1
  if [ ! -d "$dir" ]; then
    log "Creating directory $dir ..."
    sudo mkdir -p "$dir"
    sudo chmod 777 "$dir"
  else
    log "Directory $dir already exists"
  fi
}

apply_yaml() {
  local file=$1
  log "Applying $file ..."
  $KUBECTL apply -n "$NAMESPACE" --server-side -f "$file"
}

# =========================
# 1️⃣ Ensure host directories exist
# =========================
ensure_dir "$KEYCLOAK_DATA"
ensure_dir "$KEYCLOAK_IMPORT"

# =========================
# 2️⃣ Copy realm JSON to import directory
# =========================
log "Copying realm JSON to import directory..."
cp -f "$MANIFEST_DIR/myrealm.json" "$REALM_JSON"
sudo chown 1000:1000 "$REALM_JSON"
sudo chmod 644 "$REALM_JSON"

# =========================
# 3️⃣ Apply Keycloak manifests
# =========================
apply_yaml "$MANIFEST_DIR/deployment-service.yaml"
apply_yaml "$MANIFEST_DIR/ingress.yaml"

# =========================
# 4️⃣ Wait for Keycloak pod to be ready
# =========================
log "Waiting for Keycloak pod to be ready..."
$KUBECTL wait --for=condition=Ready pod -l app=keycloak -n "$NAMESPACE" --timeout=300s || log "Pod may take longer to become ready."

# =========================
# 5️⃣ Final check
# =========================
log "Keycloak deployment completed!"
$KUBECTL get pods -n "$NAMESPACE"
$KUBECTL get svc -n "$NAMESPACE"
$KUBECTL get ingress -n "$NAMESPACE"
log "You can access Keycloak at: http://keycloak.myapp.local"