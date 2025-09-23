#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Script: drone-gitea-corrected.sh
# Purpose: Automate creation of Gitea OAuth2 app for Drone using correct API endpoint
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
sleep 10 # Give Gitea API a moment to fully initialize

# === CONFIGURATION FOR TOKEN GENERATION ===
TOKEN_NAME="drone-integration-token"

# ============================================================
# 2️⃣ Generate admin API token
# ============================================================
echo "🔑 Generating admin API token..."
GITEA_POD=$(k3s kubectl -n "$GITEA_NAMESPACE" get pod -l app=gitea -o jsonpath='{.items[0].metadata.name}')
if [[ -z "$GITEA_POD" ]]; then
  echo "❌ No Gitea pod found in namespace $GITEA_NAMESPACE"
  exit 1
fi

echo "📋 Found Gitea pod: $GITEA_POD"

# Delete existing token if it exists (optional, for idempotency)
echo "🗑️  Cleaning up existing tokens..."
k3s kubectl -n "$GITEA_NAMESPACE" exec "$GITEA_POD" -- \
  gitea admin user delete-access-token --username "$ADMIN_USER" --name "$TOKEN_NAME" 2>/dev/null || true

echo "🔨 Generating new token..."
# Capture the full output for debugging
TOKEN_OUTPUT=$(k3s kubectl -n "$GITEA_NAMESPACE" exec "$GITEA_POD" -- \
  gitea admin user generate-access-token \
    --username "$ADMIN_USER" \
    --token-name "$TOKEN_NAME" \
    --scopes "all" 2>&1)

echo "🔍 Raw token output:"
echo "$TOKEN_OUTPUT"

# Extract the actual token (look for the success message pattern)
if echo "$TOKEN_OUTPUT" | grep -q "Access token was successfully created:"; then
  ADMIN_TOKEN=$(echo "$TOKEN_OUTPUT" | grep "Access token was successfully created:" | sed 's/.*: //')
elif echo "$TOKEN_OUTPUT" | grep -qE '^[a-f0-9]{40}$'; then
  # Fallback: look for 40-char hex string
  ADMIN_TOKEN=$(echo "$TOKEN_OUTPUT" | grep -E '^[a-f0-9]{40}$' | tail -n1)
else
  # Final fallback: extract any 40-character hex string
  ADMIN_TOKEN=$(echo "$TOKEN_OUTPUT" | grep -oE '[a-f0-9]{40}' | head -n1)
fi

# Clean the token (remove any whitespace/newlines)
ADMIN_TOKEN=$(echo "$ADMIN_TOKEN" | tr -d '\r\n\t ')

if [[ -z "$ADMIN_TOKEN" ]]; then
  echo "❌ Failed to obtain admin token"
  echo "🔍 Debug info:"
  echo "   Pod: $GITEA_POD"
  echo "   User: $ADMIN_USER"
  echo "   Full output: $TOKEN_OUTPUT"
  exit 1
fi

# Validate token format
if [[ ! "$ADMIN_TOKEN" =~ ^[a-f0-9]{40}$ ]]; then
  echo "❌ Token format invalid: '$ADMIN_TOKEN'"
  echo "Expected: 40-character hexadecimal string"
  exit 1
fi

echo "✅ Admin token generated successfully: ${ADMIN_TOKEN:0:8}...${ADMIN_TOKEN: -4}"

# ============================================================
# 3️⃣ Test API connectivity first
# ============================================================
echo "🔍 Testing Gitea API connectivity..."
echo "🔗 Testing URL: $GITEA_URL/api/v1/user"
echo "🔑 Using token: ${ADMIN_TOKEN:0:8}...${ADMIN_TOKEN: -4}"

# Test with verbose output for debugging
api_test=$(curl -s -w "%{http_code}" -o /tmp/api_test.json \
  -H "Authorization: token $ADMIN_TOKEN" \
  -H "Accept: application/json" \
  "$GITEA_URL/api/v1/user")

echo "📊 HTTP Status: $api_test"
echo "📄 Response: $(cat /tmp/api_test.json 2>/dev/null || echo 'No response file')"

if [[ "$api_test" != "200" ]]; then
  echo "❌ API test failed with status: $api_test"
  
  # Additional debugging
  echo "🔍 Additional debugging:"
  echo "   • Checking if Gitea is responding at all..."
  
  # Test basic connectivity
  basic_test=$(curl -s -w "%{http_code}" -o /tmp/basic_test.json "$GITEA_URL/api/v1/version" || echo "000")
  echo "   • Basic API test (no auth): $basic_test"
  echo "   • Basic API response: $(cat /tmp/basic_test.json 2>/dev/null || echo 'No response')"
  
  # Test if admin user exists
  echo "   • Verifying admin user exists..."
  k3s kubectl -n "$GITEA_NAMESPACE" exec "$GITEA_POD" -- \
    gitea admin user list | grep "$ADMIN_USER" || echo "   ❌ Admin user not found!"
  
  # Try to create the user if it doesn't exist
  echo "   • Attempting to create admin user..."
  k3s kubectl -n "$GITEA_NAMESPACE" exec "$GITEA_POD" -- \
    gitea admin user create \
      --username "$ADMIN_USER" \
      --password "$ADMIN_PASS" \
      --email "admin@gitea.local" \
      --admin 2>/dev/null || echo "   ℹ️  User creation failed (may already exist)"
  
  rm -f /tmp/basic_test.json
  exit 1
fi
echo "✅ API connectivity confirmed"

# ============================================================
# 4️⃣ Check if OAuth2 app already exists
# ============================================================
echo "🔍 Checking for existing OAuth2 applications..."
existing_apps=$(curl -s \
  -H "Authorization: token $ADMIN_TOKEN" \
  "$GITEA_URL/api/v1/user/applications/oauth2")

echo "Existing apps response: $existing_apps"

# Check if our app already exists
if echo "$existing_apps" | jq -e ".[] | select(.name == \"$APP_NAME\")" > /dev/null 2>&1; then
  echo "ℹ️  OAuth2 application '$APP_NAME' already exists"
  CLIENT_ID=$(echo "$existing_apps" | jq -r ".[] | select(.name == \"$APP_NAME\") | .client_id")
  echo "✅ Using existing CLIENT_ID: $CLIENT_ID"
  
  # Note: We can't retrieve the client secret for existing apps, so we'll need to regenerate
  echo "⚠️  Cannot retrieve existing client secret, will create a new application"
  
  # Delete existing app first (optional - you might want to keep it)
  APP_ID=$(echo "$existing_apps" | jq -r ".[] | select(.name == \"$APP_NAME\") | .id")
  if [[ "$APP_ID" != "null" && -n "$APP_ID" ]]; then
    echo "🗑️  Deleting existing application to recreate with known credentials..."
    curl -s -X DELETE \
      -H "Authorization: token $ADMIN_TOKEN" \
      "$GITEA_URL/api/v1/user/applications/oauth2/$APP_ID"
    echo "✅ Existing application deleted"
  fi
fi

# ============================================================
# 5️⃣ Create OAuth2 application for Drone (CORRECTED ENDPOINT)
# ============================================================
echo "🔎 Creating OAuth2 application for Drone..."

# Use the correct USER endpoint, not ADMIN endpoint
resp=$(curl -s -X POST \
  -H "Content-Type: application/json" \
  -H "Authorization: token $ADMIN_TOKEN" \
  "$GITEA_URL/api/v1/user/applications/oauth2" \
  -d "{
    \"name\": \"$APP_NAME\",
    \"redirect_uris\": [\"http://drone.local/login\"],
    \"confidential_client\": true
  }")

echo "API Response: $resp"

# Validate that the response is not empty and contains expected fields
if [[ -z "$resp" ]]; then
  echo "❌ Empty response from Gitea API"
  exit 1
fi

# Check if response contains error
if echo "$resp" | jq -e '.message' > /dev/null 2>&1; then
  echo "❌ API Error: $(echo "$resp" | jq -r '.message')"
  exit 1
fi

# Extract client credentials
CLIENT_ID=$(echo "$resp" | jq -r '.client_id // empty')
CLIENT_SECRET=$(echo "$resp" | jq -r '.client_secret // empty')

if [[ -z "$CLIENT_ID" || -z "$CLIENT_SECRET" || "$CLIENT_ID" == "null" || "$CLIENT_SECRET" == "null" ]]; then
  echo "❌ Failed to extract client credentials from response"
  echo "Full response: $resp"
  exit 1
fi

echo "✅ Created OAuth2 application successfully:"
echo "   CLIENT_ID: $CLIENT_ID"
echo "   CLIENT_SECRET: ${CLIENT_SECRET:0:8}..."

# ============================================================
# 6️⃣ Generate random Drone RPC secret
# ============================================================
DRONE_RPC_SECRET=$(openssl rand -hex 32)
echo "🔑 Generated DRONE_RPC_SECRET: ${DRONE_RPC_SECRET:0:8}..."

# ============================================================
# 7️⃣ Update drone-secret.yaml manifest (if exists)
# ============================================================
if [[ -f "$DRONE_SECRET_FILE" ]]; then
  echo "📝 Updating manifest: $DRONE_SECRET_FILE"
  yq eval ".stringData.DRONE_GITEA_CLIENT_ID = \"$CLIENT_ID\" |
          .stringData.DRONE_GITEA_CLIENT_SECRET = \"$CLIENT_SECRET\" |
          .stringData.DRONE_RPC_SECRET = \"$DRONE_RPC_SECRET\"" \
      -i "$DRONE_SECRET_FILE"
  echo "✅ Updated manifest successfully"
else
  echo "⚠️  Manifest file not found: $DRONE_SECRET_FILE"
  echo "   Secret will still be created in Kubernetes"
fi

# ============================================================
# 8️⃣ Apply the secret to Kubernetes
# ============================================================
echo "🚀 Applying Drone secret to Kubernetes..."
k3s kubectl -n "$DRONE_NAMESPACE" create secret generic drone-gitea-secret \
  --from-literal=DRONE_GITEA_CLIENT_ID="$CLIENT_ID" \
  --from-literal=DRONE_GITEA_CLIENT_SECRET="$CLIENT_SECRET" \
  --from-literal=DRONE_RPC_SECRET="$DRONE_RPC_SECRET" \
  --from-literal=DRONE_GITEA_SERVER="$GITEA_URL" \
  --dry-run=client -o yaml | k3s kubectl apply -f -

echo "✅ Applied Drone secret to Kubernetes namespace: $DRONE_NAMESPACE"

# ============================================================
# 9️⃣ Verification
# ============================================================
echo "🔍 Verifying setup..."

# Verify secret exists
if k3s kubectl -n "$DRONE_NAMESPACE" get secret drone-gitea-secret > /dev/null 2>&1; then
  echo "✅ Secret 'drone-gitea-secret' exists in namespace '$DRONE_NAMESPACE'"
else
  echo "❌ Failed to create secret in Kubernetes"
  exit 1
fi

# Verify OAuth2 app was created by listing all apps
echo "🔍 Verifying OAuth2 application creation..."
verification=$(curl -s \
  -H "Authorization: token $ADMIN_TOKEN" \
  "$GITEA_URL/api/v1/user/applications/oauth2")

if echo "$verification" | jq -e ".[] | select(.name == \"$APP_NAME\")" > /dev/null 2>&1; then
  echo "✅ OAuth2 application '$APP_NAME' verified in Gitea"
else
  echo "⚠️  Could not verify OAuth2 application in Gitea"
fi

# Clean up temporary files
rm -f /tmp/api_test.json

echo ""
echo "🎉 Drone <-> Gitea integration setup completed successfully!"
echo ""
echo "📋 Configuration Summary:"
echo "   • Gitea URL: $GITEA_URL"
echo "   • OAuth2 Application: $APP_NAME"
echo "   • Redirect URI: http://drone.local/login"
echo "   • Kubernetes Secret: drone-gitea-secret (namespace: $DRONE_NAMESPACE)"
echo ""
echo "🚀 Next Steps:"
echo "   1. Deploy your Drone server with the created secret"
echo "   2. Access Drone at: http://drone.local"
echo "   3. Sign in using your Gitea credentials"
echo ""
echo "🔧 Troubleshooting:"
echo "   • Check secret: k3s kubectl -n $DRONE_NAMESPACE describe secret drone-gitea-secret"
echo "   • View OAuth2 apps: curl -H 'Authorization: token $ADMIN_TOKEN' $GITEA_URL/api/v1/user/applications/oauth2"