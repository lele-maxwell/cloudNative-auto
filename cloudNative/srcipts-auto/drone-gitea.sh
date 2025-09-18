#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Script: setup_drone_gitea.sh (Option 2)
# Purpose: Automate creation of Gitea OAuth2 app for Drone,
#          update drone-secret.yaml manifest, and apply it to K8s
# ============================================================

# === CONFIGURATION ===
GITEA_NAMESPACE="gitops"
GITEA_URL="http://gitea.local"
ADMIN_USER="admin"
ADMIN_PASS="admin123"
APP_NAME="drone"
DRONE_NAMESPACE="drone"
DRONE_SECRET_FILE="/home/ubuntu/cloudNative/infra/gitops/drone/drone-secret.yaml"

# ============================================================
# 1️⃣ Wait until Gitea is ready
# ============================================================
echo "⏳ Waiting for Gitea to be ready..."
k3s kubectl -n "$GITEA_NAMESPACE" wait --for=condition=ready pod -l app=gitea --timeout=180s
echo "✅ Gitea pod is ready"

# ============================================================
# 2️⃣ Create OAuth2 application for Drone
# ============================================================
echo "🔎 Creating OAuth2 application for Drone..."
resp=$(curl -s -u "$ADMIN_USER:$ADMIN_PASS" -X POST \
  -H "Content-Type: application/json" \
  "$GITEA_URL/api/v1/admin/applications/oauth2" \
  -d "{
    \"name\": \"$APP_NAME\",
    \"redirect_uris\": [\"http://drone-server:80/login\"],
    \"confidential_client\": true
  }")

CLIENT_ID=$(echo "$resp" | jq -r .client_id)
CLIENT_SECRET=$(echo "$resp" | jq -r .client_secret)

if [[ -z "$CLIENT_ID" || "$CLIENT_ID" == "null" ]]; then
  echo "❌ Failed to create OAuth2 app. Response: $resp"
  exit 1
fi

echo "✅ Created OAuth2 app:"
echo "   CLIENT_ID=$CLIENT_ID"
echo "   CLIENT_SECRET=$CLIENT_SECRET"

# ============================================================
# 3️⃣ Generate random Drone RPC secret
# ============================================================
DRONE_RPC_SECRET=$(openssl rand -hex 32)
echo "🔑 Generated random DRONE_RPC_SECRET: $DRONE_RPC_SECRET"

# ============================================================
# 4️⃣ Update drone-secret.yaml manifest
# ============================================================
yq eval ".stringData.DRONE_GITEA_CLIENT_ID = \"$CLIENT_ID\" |
         .stringData.DRONE_GITEA_CLIENT_SECRET = \"$CLIENT_SECRET\" |
         .stringData.DRONE_RPC_SECRET = \"$DRONE_RPC_SECRET\"" \
    -i "$DRONE_SECRET_FILE"

echo "✅ Updated manifest: $DRONE_SECRET_FILE"

# ============================================================
# 5️⃣ Apply the secret live to Kubernetes
# ============================================================
k3s kubectl -n "$DRONE_NAMESPACE" create secret generic drone-gitea-secret \
  --from-literal=DRONE_GITEA_CLIENT_ID="$CLIENT_ID" \
  --from-literal=DRONE_GITEA_CLIENT_SECRET="$CLIENT_SECRET" \
  --from-literal=DRONE_RPC_SECRET="$DRONE_RPC_SECRET" \
  --dry-run=client -o yaml | k3s kubectl apply -f -

echo "✅ Applied Drone secret into Kubernetes namespace $DRONE_NAMESPACE"
echo "🎉 Drone <-> Gitea integration setup complete!"
