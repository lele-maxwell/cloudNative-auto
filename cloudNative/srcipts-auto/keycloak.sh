#!/bin/bash
# Complete Keycloak Deployment and Setup Script using k3s kubectl

set -e

# Configuration
KEYCLOAK_URL="http://keycloak.local"
ADMIN_USER="admin"
ADMIN_PASS="admin123"
REALM_NAME="myrealm"
CLIENT_ID="myclient"
TEST_USER="testuser"
TEST_USER_PASSWORD="testpass123"
NAMESPACE="myapp"
SECRET_FILE_PATH="/home/ubuntu/cloudNative/infra/k8s/app/secret.yaml"
NC='\033[0m'

log() { echo -e "${GREEN}[INFO]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }
highlight() { echo -e "${BLUE}[HIGHLIGHT]${NC} $1"; }

# Deploy Keycloak
deploy_keycloak() {
    log "Deploying Keycloak..."
    DEPLOYMENT_FILE="/home/ubuntu/cloudNative/infra/k8s/keycloak/deployment-service.yaml"
    INGRESS_FILE="/home/ubuntu/cloudNative/infra/k8s/keycloak/ingress.yaml"

    if [ ! -f "$DEPLOYMENT_FILE" ]; then
        error "Deployment file not found: $DEPLOYMENT_FILE"
        exit 1
    fi

    k3s kubectl apply -f "$DEPLOYMENT_FILE"
    k3s kubectl apply -f "$INGRESS_FILE"
    log "Keycloak deployment and ingress applied."
}

# Wait for deployment
wait_for_deployment() {
    log "Waiting for Keycloak deployment to be ready..."
    k3s kubectl wait --for=condition=available --timeout=300s deployment/keycloak -n $NAMESPACE
    log "Deployment is ready."
}

# Wait for Keycloak HTTP endpoint
wait_for_keycloak() {
    log "Waiting for Keycloak HTTP endpoint..."
    for i in {1..30}; do
        if curl -s -f "$KEYCLOAK_URL/realms/master" > /dev/null 2>&1; then
            log "Keycloak HTTP endpoint is ready!"
            return
        fi
        echo -n "."
        sleep 10
    done
    error "Keycloak HTTP endpoint not responding after 5 minutes."
    log "Checking pod status..."
    k3s kubectl get pods -n $NAMESPACE -l app=keycloak
    k3s kubectl describe pods -n $NAMESPACE -l app=keycloak
    exit 1
}

# Get admin token
get_admin_token() {
    log "Getting admin token..."
    TOKEN=$(curl -s -X POST \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "username=${ADMIN_USER}" \
        -d "password=${ADMIN_PASS}" \
        -d "grant_type=password" \
        -d "client_id=admin-cli" \
        "${KEYCLOAK_URL}/realms/master/protocol/openid-connect/token" | jq -r '.access_token')
    
    if [ -z "$TOKEN" ] || [ "$TOKEN" = "null" ]; then
        error "Failed to obtain admin token"
        exit 1
    fi
    log "Admin token obtained."
}

# Create realm
create_realm() {
    log "Creating realm $REALM_NAME..."
    EXISTING_REALM=$(curl -s -H "Authorization: Bearer $TOKEN" \
        "${KEYCLOAK_URL}/admin/realms/${REALM_NAME}" | jq -r '.realm // empty')
    
    if [ "$EXISTING_REALM" = "$REALM_NAME" ]; then
        warn "Realm already exists, skipping."
        return
    fi
    
    REALM_DATA=$(cat <<EOF
{
  "realm": "$REALM_NAME",
  "enabled": true,
  "displayName": "My Application Realm",
  "accessTokenLifespan": 3600,
  "ssoSessionMaxLifespan": 36000,
  "loginWithEmailAllowed": true,
  "duplicateEmailsAllowed": false,
  "registrationAllowed": false
}
EOF
)
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        -d "$REALM_DATA" \
        "${KEYCLOAK_URL}/admin/realms")
    
    if [ "$HTTP_CODE" = "201" ]; then
        log "Realm created successfully."
    else
        error "Failed to create realm. HTTP code: $HTTP_CODE"
    fi
}

# Create test user
create_test_user() {
    log "Creating test user $TEST_USER..."
    EXISTING_USER=$(curl -s -H "Authorization: Bearer $TOKEN" \
        "${KEYCLOAK_URL}/admin/realms/${REALM_NAME}/users?username=${TEST_USER}" | jq -r '.[0].username // empty')
    
    if [ "$EXISTING_USER" = "$TEST_USER" ]; then
        warn "User exists, skipping."
        return
    fi
    
    USER_DATA=$(cat <<EOF
{
  "username": "$TEST_USER",
  "email": "test@example.com",
  "firstName": "Test",
  "lastName": "User",
  "enabled": true,
  "emailVerified": true,
  "credentials":[{"type":"password","value":"$TEST_USER_PASSWORD","temporary":false}]
}
EOF
)
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        -d "$USER_DATA" \
        "${KEYCLOAK_URL}/admin/realms/${REALM_NAME}/users")
    
    if [ "$HTTP_CODE" = "201" ]; then
        log "Test user created."
    else
        error "Failed to create user. HTTP code: $HTTP_CODE"
    fi
}

# Create client
create_client() {
    log "Creating client $CLIENT_ID..."
    EXISTING_CLIENT=$(curl -s -H "Authorization: Bearer $TOKEN" \
        "${KEYCLOAK_URL}/admin/realms/${REALM_NAME}/clients?clientId=${CLIENT_ID}" | jq -r '.[0].clientId // empty')
    
    if [ "$EXISTING_CLIENT" = "$CLIENT_ID" ]; then
        warn "Client exists, fetching secret..."
        CLIENT_UUID=$(curl -s -H "Authorization: Bearer $TOKEN" \
            "${KEYCLOAK_URL}/admin/realms/${REALM_NAME}/clients?clientId=${CLIENT_ID}" | jq -r '.[0].id')
        CLIENT_SECRET=$(curl -s -H "Authorization: Bearer $TOKEN" \
            "${KEYCLOAK_URL}/admin/realms/${REALM_NAME}/clients/${CLIENT_UUID}/client-secret" | jq -r '.value')
        return
    fi
    
    CLIENT_SECRET=$(openssl rand -hex 16)
    CLIENT_DATA=$(cat <<EOF
{
  "clientId":"$CLIENT_ID",
  "name":"My Application Client",
  "enabled":true,
  "clientAuthenticatorType":"client-secret",
  "secret":"$CLIENT_SECRET",
  "redirectUris":["http://myapp.local/*"],
  "webOrigins":["http://myapp.local"],
  "protocol":"openid-connect",
  "publicClient":false,
  "directAccessGrantsEnabled":true,
  "serviceAccountsEnabled":true,
  "standardFlowEnabled":true
}
EOF
)
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        -d "$CLIENT_DATA" \
        "${KEYCLOAK_URL}/admin/realms/${REALM_NAME}/clients")
    
    if [ "$HTTP_CODE" = "201" ]; then
        log "Client created."
    else
        error "Failed to create client. HTTP code: $HTTP_CODE"
    fi
}

# Update secret file
update_secret_file() {
    log "Updating secret file..."
    if [ ! -f "$SECRET_FILE_PATH" ]; then
        error "Secret file not found: $SECRET_FILE_PATH"
        return
    fi
    
    cp "$SECRET_FILE_PATH" "${SECRET_FILE_PATH}.backup.$(date +%Y%m%d_%H%M%S)"
    sed -i "s/KEYCLOAK_CLIENT_SECRET:.*/KEYCLOAK_CLIENT_SECRET: $CLIENT_SECRET/" "$SECRET_FILE_PATH"
    k3s kubectl apply -f "$SECRET_FILE_PATH"
    log "Secret updated and applied."
}

# Show summary
show_summary() {
    highlight "===================================="
    highlight "         SETUP COMPLETE"
    highlight "===================================="
    highlight "Keycloak URL: $KEYCLOAK_URL"
    highlight "Admin: $ADMIN_USER / $ADMIN_PASS"
    highlight "Realm: $REALM_NAME"
    highlight "Test User: $TEST_USER / $TEST_USER_PASSWORD"
    highlight "Client ID: $CLIENT_ID"
    highlight "Client Secret: $CLIENT_SECRET"
    highlight "===================================="
}

# Main
main() {
    log "Starting Keycloak deployment and setup..."
    deploy_keycloak
    wait_for_deployment
    wait_for_keycloak
    get_admin_token
    create_realm
    create_test_user
    create_client
    update_secret_file
    show_summary
    log "Keycloak setup complete!"
}

main "$@"
