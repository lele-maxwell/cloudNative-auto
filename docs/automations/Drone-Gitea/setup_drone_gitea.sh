#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Script: setup_drone_gitea.sh
# Purpose: Automate creation of Gitea OAuth2 app for Drone,
#          update drone-secret.yaml manifest, and apply it to K8s
# ============================================================

# === CONFIGURATION ===
GITEA_NAMESPACE="gitops"
GITEA_URL="http://gitea.local"
ADMIN_USER="admin"
ADMIN_PASS="adminpass"
ADMIN_EMAIL="admin@gitea.local"
TOKEN_NAME="drone-automation"
APP_NAME="drone"
DRONE_NAMESPACE="drone"
DRONE_SECRET_FILE="k8s/drone-secret.yaml"

# ============================================================
# 1. Resolve Gitea pod dynamically
# ============================================================
POD=$(kubectl -n $GITEA_NAMESPACE get pod -l app=gitea -o jsonpath='{.items[0].metadata.name}')
if [[ -z "$POD" ]]; then
  echo "❌ No Gitea pod found in namespace $GITEA_NAMESPACE"
  exit 1
fi
echo "✅ Found Gitea pod: $POD"

# ============================================================
# 2. Ensure admin user exists
# ============================================================
if ! curl -sf "$GITEA_URL/api/v1/users/$ADMIN_USER" > /dev/null; then
  echo "⚠️ Admin user not found, creating..."
  kubectl -n $GITEA_NAMESPACE exec "$POD" -- \
    gitea admin user create \
      --username "$ADMIN_USER" \
      --password "$ADMIN_PASS" \
      --email "$ADMIN_EMAIL" \
      --admin || true
else
  echo "✅ Admin user exists"
fi

# ============================================================
# 3. Generate admin API token
# ============================================================
echo "🔑 Generating admin token..."
kubectl -n $GITEA_NAMESPACE exec "$POD" -- \
  gitea admin user delete-access-token --username "$ADMIN_USER" --name "$TOKEN_NAME" || true

ADMIN_TOKEN=$(kubectl -n $GITEA_NAMESPACE exec "$POD" -- \
  gitea admin user generate-access-token \
    --username "$ADMIN_USER" \
    --token-name "$TOKEN_NAME" | tail -n1)

if [[ -z "$ADMIN_TOKEN" ]]; then
  echo "❌ Failed to obtain admin token"
  exit 1
fi
echo "✅ Got admin token"

# ============================================================
# 4. Create OAuth2 application in Gitea
# ============================================================
echo "🔎 Creating OAuth2 application for Drone..."
resp=$(curl -s -X POST \
  -H "Content-Type: application/json" \
  -H "Authorization: token $ADMIN_TOKEN" \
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
# 5. Generate random Drone RPC secret
# ============================================================
DRONE_RPC_SECRET=$(openssl rand -hex 32)
echo "🔑 Generated random DRONE_RPC_SECRET: $DRONE_RPC_SECRET"

# ============================================================
# 6. Update drone-secret.yaml manifest
# ============================================================
yq eval ".stringData.DRONE_GITEA_CLIENT_ID = \"$CLIENT_ID\" |
         .stringData.DRONE_GITEA_CLIENT_SECRET = \"$CLIENT_SECRET\" |
         .stringData.DRONE_RPC_SECRET = \"$DRONE_RPC_SECRET\"" \
    -i "$DRONE_SECRET_FILE"

echo "✅ Updated manifest: $DRONE_SECRET_FILE"

# ============================================================
# 7. Apply secret live to Kubernetes
# ============================================================
kubectl -n $DRONE_NAMESPACE create secret generic drone-gitea-secret \
  --from-literal=DRONE_GITEA_CLIENT_ID="$CLIENT_ID" \
  --from-literal=DRONE_GITEA_CLIENT_SECRET="$CLIENT_SECRET" \
  --from-literal=DRONE_RPC_SECRET="$DRONE_RPC_SECRET" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "✅ Applied Drone secret into Kubernetes namespace $DRONE_NAMESPACE"

# ============================================================
# DONE
# ============================================================
echo "🎉 Drone <-> Gitea integration setup complete!"
