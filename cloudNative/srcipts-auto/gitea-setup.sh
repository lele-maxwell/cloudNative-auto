#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
GITEA_NAMESPACE="gitops"
GITEA_RELEASE="gitea"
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
# 3. Wait for Gitea to be ready
# =========================
echo "⏳ Waiting for Gitea to be available..."
k3s kubectl -n "$GITEA_NAMESPACE" rollout status deployment/"$GITEA_RELEASE"
until curl -s --head "$GITEA_URL" | grep "200 OK" >/dev/null; do
  echo "Waiting for Gitea at $GITEA_URL..."
  sleep 5
done
echo "✅ Gitea is ready"

# =========================
# 4. Generate admin API token
# =========================
echo "🔑 Generating admin API token..."
ADMIN_TOKEN=$(curl -s -X POST "$GITEA_URL/api/v1/users/$ADMIN_USER/tokens" \
  -u "$ADMIN_USER:$ADMIN_PASSWORD" \
  -H "Content-Type: application/json" \
  -d "{\"name\": \"$TOKEN_NAME\"}" | jq -r .sha1)

if [[ -z "$ADMIN_TOKEN" || "$ADMIN_TOKEN" == "null" ]]; then
  echo "❌ Failed to obtain admin token"
  exit 1
fi
echo "✅ Admin token created: $ADMIN_TOKEN"

# =========================
# 5. Create repositories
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
    echo "ℹ️ Repository '$REPO_NAME' may already exist"
  fi
done

# =========================
# 6. Push local content to repos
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
