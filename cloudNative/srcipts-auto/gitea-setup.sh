#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
GITEA_NAMESPACE="gitops"
GITEA_DEPLOYMENT_FILE="/home/ubuntu/cloudNative/infra/k8s/gitea-deployment.yaml"
GITEA_INGRESS_FILE="/home/ubuntu/cloudNative/infra/k8s/gitea-ingress.yaml"
GITEA_URL="http://gitea.local"
ADMIN_USER="admin"
TOKEN_NAME="repo-automation"
INFRA_LOCAL_DIR="/home/ubuntu/cloudNative/infra"
APP_LOCAL_DIR="/home/ubuntu/cloudNative/app-source"
INFRA_REPO="cloudnative-infra"
APP_REPO="cloudnative-app"

# =========================
# 1. Apply Gitea Deployment
# =========================
echo "🚀 Deploying Gitea..."
kubectl apply -f "$GITEA_DEPLOYMENT_FILE"

# =========================
# 2. Wait for Gitea Pod Ready
# =========================
echo "⏳ Waiting for Gitea pod to be ready..."
kubectl -n $GITEA_NAMESPACE wait --for=condition=ready pod -l app=gitea --timeout=180s
echo "✅ Gitea pod is ready"

# =========================
# 3. Apply Gitea Ingress
# =========================
echo "🌐 Applying Gitea ingress..."
kubectl apply -f "$GITEA_INGRESS_FILE"
echo "✅ Gitea ingress applied"

# =========================
# 4. Grab Gitea pod dynamically
# =========================
POD=$(kubectl -n $GITEA_NAMESPACE get pod -l app=gitea -o jsonpath='{.items[0].metadata.name}')

# =========================
# 5. Generate admin API token
# =========================
echo "🔑 Generating admin API token..."
kubectl -n $GITEA_NAMESPACE exec "$POD" -- \
  gitea admin user delete-access-token --username "$ADMIN_USER" --name "$TOKEN_NAME" || true

ADMIN_TOKEN=$(kubectl -n $GITEA_NAMESPACE exec "$POD" -- \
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
