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
TOKEN_NAME="automation-token"
INFRA_LOCAL_DIR="/home/ubuntu/cloudNative/infra"
APP_LOCAL_DIR="/home/ubuntu/cloudNative/app-source"
INFRA_REPO="infra"
APP_REPO="app-source"

# =========================
# 1. Wait for Gitea to be ready
# =========================
echo "⏳ Waiting for Gitea to be available..."
k3s kubectl -n "$GITEA_NAMESPACE" rollout status deployment/"$GITEA_RELEASE"
until curl -s --head "$GITEA_URL" | grep "200 OK" >/dev/null; do
  echo "Waiting for Gitea at $GITEA_URL..."
  sleep 5
done
echo "✅ Gitea is ready"

# Short delay to ensure full initialization
echo "😴 Giving Gitea a moment to fully initialize..."
sleep 10

# =========================
# 2. Generate admin API token with proper scopes
# =========================
echo "🔑 Generating admin API token with proper scopes..."

GITEA_POD=$(k3s kubectl -n "$GITEA_NAMESPACE" get pod -l app=gitea -o jsonpath='{.items[0].metadata.name}')
if [[ -z "$GITEA_POD" ]]; then
  echo "❌ No Gitea pod found in namespace $GITEA_NAMESPACE"
  exit 1
fi
echo "✅ Found Gitea pod: $GITEA_POD"

MAX_RETRIES=10
RETRY_COUNT=0
ADMIN_TOKEN=""

while [[ -z "$ADMIN_TOKEN" || "$ADMIN_TOKEN" == "null" ]] && (( RETRY_COUNT < MAX_RETRIES )); do
  if (( RETRY_COUNT > 0 )); then
    echo "Retrying token generation in 5 seconds... (Attempt $((RETRY_COUNT + 1))/$MAX_RETRIES)"
    sleep 5
  fi

  # Delete old token if exists
  k3s kubectl -n "$GITEA_NAMESPACE" exec "$GITEA_POD" -- \
    gitea admin user delete-access-token --username "$ADMIN_USER" --name "$TOKEN_NAME" 2>/dev/null || true

  # Generate new token with all necessary scopes
  ADMIN_TOKEN=$(k3s kubectl -n "$GITEA_NAMESPACE" exec "$GITEA_POD" -- \
    gitea admin user generate-access-token \
      --username "$ADMIN_USER" \
      --token-name "$TOKEN_NAME" \
      --scopes "all" \
    | grep -oE '[0-9a-f]{40}' | head -1)

  RETRY_COUNT=$((RETRY_COUNT + 1))
done

if [[ -z "$ADMIN_TOKEN" || ! "$ADMIN_TOKEN" =~ ^[0-9a-f]{40}$ ]]; then
  echo "❌ Failed to obtain valid admin token after $MAX_RETRIES attempts"
  exit 1
fi
echo "✅ Admin token created: $ADMIN_TOKEN"

# Test token validity
echo "🧪 Testing token validity..."
TOKEN_TEST=$(curl -s -H "Authorization: token $ADMIN_TOKEN" "$GITEA_URL/api/v1/user" | jq -r '.login // "failed"')
if [[ "$TOKEN_TEST" == "$ADMIN_USER" ]]; then
  echo "✅ Token is valid and working"
else
  echo "❌ Token validation failed"
  echo "Response: $TOKEN_TEST"
  exit 1
fi

# =========================
# 3. Create repositories using API
# =========================
create_repository() {
  local repo_name="$1"
  echo "🔨 Creating repository '$repo_name'..."
  
  # Check if repository already exists
  existing_repo=$(curl -s -H "Authorization: token $ADMIN_TOKEN" \
    "$GITEA_URL/api/v1/repos/$ADMIN_USER/$repo_name" | jq -r '.name // "not_found"')
  
  if [[ "$existing_repo" == "$repo_name" ]]; then
    echo "ℹ️ Repository '$repo_name' already exists, skipping creation"
    return 0
  fi
  
  # Create the repository
  resp=$(curl -s -w "\n%{http_code}" -X POST \
    -H "Content-Type: application/json" \
    -H "Authorization: token $ADMIN_TOKEN" \
    "$GITEA_URL/api/v1/user/repos" \
    -d "{
      \"name\": \"$repo_name\",
      \"description\": \"Repository for $repo_name\",
      \"private\": false,
      \"auto_init\": false,
      \"default_branch\": \"main\"
    }")

  local http_code=$(echo "$resp" | tail -n1)
  local response_body=$(echo "$resp" | head -n -1)

  if [[ "$http_code" == "201" ]]; then
    echo "✅ Repository '$repo_name' created successfully"
    return 0
  elif [[ "$http_code" == "409" ]]; then
    echo "ℹ️ Repository '$repo_name' already exists"
    return 0
  else
    echo "❌ Failed to create repository '$repo_name' (HTTP $http_code)"
    echo "Response: $response_body"
    return 1
  fi
}

# Create both repositories
create_repository "$INFRA_REPO"
create_repository "$APP_REPO"

# =========================
# 4. Push local content to repos
# =========================
push_to_gitea() {
  local local_dir="$1"
  local repo_name="$2"

  echo "📤 Processing directory: $local_dir for repository: $repo_name"
  
  if [[ ! -d "$local_dir" ]]; then
    echo "❌ Directory $local_dir does not exist"
    return 1
  fi

  cd "$local_dir"

  # Initialize git if needed
  if [[ ! -d ".git" ]]; then
    echo "🔧 Initializing git repository in $local_dir"
    git init
    git checkout -b main 2>/dev/null || git checkout main
  fi
  
  # Configure git user
  git config user.email "$ADMIN_EMAIL"
  git config user.name "$ADMIN_USER"
  
  # Add all files
  git add .
  
  # Check if there are changes to commit
  if git diff --cached --quiet; then
    echo "ℹ️ No changes to commit in $local_dir"
  else
    echo "📝 Committing changes in $local_dir"
    git commit -m "Initial commit for $repo_name - $(date '+%Y-%m-%d %H:%M:%S')"
  fi
  
  # Get current branch name
  current_branch=$(git rev-parse --abbrev-ref HEAD)
  echo "🌿 Current branch: $current_branch"

  # Configure remote
  git remote remove origin 2>/dev/null || true
  
  # Use token in URL (no need for URL encoding in this context)
  remote_url="http://$ADMIN_USER:$ADMIN_TOKEN@${GITEA_URL#http://}/$ADMIN_USER/$repo_name.git"
  git remote add origin "$remote_url"
  
  echo "🚀 Pushing to Gitea repository $repo_name..."
  
  # Push with retry logic
  max_push_retries=3
  push_retry=0
  
  while (( push_retry < max_push_retries )); do
    if git push -u origin "$current_branch"; then
      echo "✅ Successfully pushed $local_dir to Gitea repo $repo_name"
      return 0
    else
      push_retry=$((push_retry + 1))
      if (( push_retry < max_push_retries )); then
        echo "⚠️ Push failed, retrying in 5 seconds... (attempt $push_retry/$max_push_retries)"
        sleep 5
      fi
    fi
  done
  
  echo "❌ Failed to push $local_dir to Gitea repo $repo_name after $max_push_retries attempts"
  return 1
}

# Push content to both repositories
if push_to_gitea "$INFRA_LOCAL_DIR" "$INFRA_REPO"; then
  echo "✅ Infrastructure repository setup complete"
else
  echo "❌ Failed to setup infrastructure repository"
  exit 1
fi

if push_to_gitea "$APP_LOCAL_DIR" "$APP_REPO"; then
  echo "✅ Application repository setup complete"
else
  echo "❌ Failed to setup application repository"
  exit 1
fi

echo ""
echo "🎉 All repositories initialized and pushed to Gitea!"
echo "📋 Summary:"
echo "   • Gitea URL: $GITEA_URL"
echo "   • Repositories created: $INFRA_REPO, $APP_REPO"
echo "   • Admin token: $ADMIN_TOKEN"
echo ""
echo "🔗 You can now access your repositories at:"
echo "   • $GITEA_URL/$ADMIN_USER/$INFRA_REPO"
echo "   • $GITEA_URL/$ADMIN_USER/$APP_REPO"
