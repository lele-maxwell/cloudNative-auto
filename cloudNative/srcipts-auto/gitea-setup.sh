#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
GITEA_NAMESPACE="gitops"
GITEA_CONFIGMAP_FILE="/home/ubuntu/cloudNative/infra/gitops/gitea/configmap.yaml"
GITEA_DEPLOYMENT_FILE="/home/ubuntu/cloudNative/infra/gitops/gitea/deployment-service.yaml"
GITEA_INGRESS_FILE="/home/ubuntu/cloudNative/infra/gitops/gitea/ingress.yaml"
GITEA_URL="http://gitea.local"
ADMIN_USER="admin"
ADMIN_PASSWORD="admin123"
ADMIN_EMAIL="admin@gitea.local"
TOKEN_NAME="repo-automation"
INFRA_LOCAL_DIR="/home/ubuntu/cloudNative/infra"
APP_LOCAL_DIR="/home/ubuntu/cloudNative/app-source"
INFRA_REPO="cloudnative-infra"
APP_REPO="cloudnative-app"

# =========================
# 1. Apply Gitea ConfigMap and Deployment
# =========================
echo "🚀 Deploying Gitea..."
k3s kubectl apply -f "$GITEA_CONFIGMAP_FILE"
k3s kubectl apply -f "$GITEA_DEPLOYMENT_FILE"

# =========================
# 2. Wait for Gitea Pod Ready
# =========================
echo "⏳ Waiting for Gitea pod to be ready..."
k3s kubectl -n $GITEA_NAMESPACE wait --for=condition=ready pod -l app=gitea --timeout=180s
echo "✅ Gitea pod is ready"

# =========================
# 3. Apply Gitea Ingress
# =========================
echo "🌐 Applying Gitea ingress..."
k3s kubectl apply -f "$GITEA_INGRESS_FILE"
echo "✅ Gitea ingress applied"

# =========================
# 4. Wait for Gitea to be initialized
# =========================
echo "⏳ Waiting for Gitea to be initialized..."
until $(curl --output /dev/null --silent --head --fail "$GITEA_URL"); do
  echo "Waiting for Gitea to be available at $GITEA_URL..."
  sleep 5
done
echo "✅ Gitea is available"

# =========================
# 5. Grab Gitea pod dynamically
# =========================
POD=$(k3s kubectl -n $GITEA_NAMESPACE get pod -l app=gitea -o jsonpath='{.items[0].metadata.name}')

# =========================
# 6. Create admin user
# =========================
echo "👤 Creating admin user..."
k3s kubectl -n $GITEA_NAMESPACE exec "$POD" -- gitea admin user create \
  --username "$ADMIN_USER" \
  --password "$ADMIN_PASSWORD" \
  --email "$ADMIN_EMAIL" \
  --admin \
  --must-change-password=false || echo "Admin user already exists or failed to create."

# =========================
# 7. Generate admin API token
# =========================
echo "🔑 Generating admin API token..."
k3s kubectl -n $GITEA_NAMESPACE exec "$POD" -- \
  gitea admin user delete-access-token --username "$ADMIN_USER" --name "$TOKEN_NAME" || true

ADMIN_TOKEN=$(k3s kubectl -n $GITEA_NAMESPACE exec "$POD" -- \
  gitea admin user generate-access-token \
    --username "$ADMIN_USER" \
    --token-name "$TOKEN_NAME" | tail -n1)

if [[ -z "$ADMIN_TOKEN" ]]; then
  echo "❌ Failed to get admin token"
  exit 1
fi
echo "✅ Admin token obtained"

# =========================
# 6. Create repositories
# =========================
for REPO_NAME in "$INFRA_REPO" "$APP_REPO"; do
  echo "🔨 Creating repository '$REPO_NAME'..."
  resp=$(curl -s -X POST \
    -H "Content-Type: application/json" \
    -H "Authorization: token $ADMIN_TOKEN" \
    "$GITEA_URL/api/v1/user/repos" \
    -d "{
      \"name\": \"$REPO_NAME\",
      \"private\": false
    }")

  if echo "$resp" | jq -e '.id' >/dev/null; then
    echo "✅ Repository '$REPO_NAME' created"
  else
    echo "❌ Repository '$REPO_NAME' creation failed or already exists"
  fi
done

# =========================
# 7. Push local content to repos
# =========================
push_to_gitea() {
  LOCAL_DIR="$1"
  REPO_NAME="$2"

  cd "$LOCAL_DIR"

  if [ ! -d ".git" ]; then
    git init
    git add .
    git commit -m "Initial commit for $REPO_NAME"
  fi

  git remote remove origin 2>/dev/null || true
  git remote add origin "http://$ADMIN_USER:$ADMIN_TOKEN@${GITEA_URL#http://}/$ADMIN_USER/$REPO_NAME.git"
  git push -u origin main --force
  echo "✅ Pushed $LOCAL_DIR to Gitea repo $REPO_NAME"
}

push_to_gitea "$INFRA_LOCAL_DIR" "$INFRA_REPO"
push_to_gitea "$APP_LOCAL_DIR" "$APP_REPO"

echo "🎉 All repositories initialized and pushed to Gitea!"
