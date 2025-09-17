Certainly! Here's a comprehensive guide detailing both methods for automating Keycloak realm and client creation, along with deployment configurations and important implementation notes.

---

## **Keycloak Automation Methods**

### **Method 1: REST API Automation**

**Overview:**
This method utilizes Keycloak's REST API to dynamically create realms, clients, and retrieve client secrets. It is ideal for scenarios where you prefer automation without predefined configurations.

**Deployment Configuration (`deployment-service.yaml`):**

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: keycloak
  namespace: myapp
spec:
  replicas: 1
  selector:
    matchLabels:
      app: keycloak
  template:
    metadata:
      labels:
        app: keycloak
    spec:
      containers:
      - name: keycloak
        image: registry.local:5000/keycloak/keycloak:24.0.5
        args: ["start-dev"]
        env:
        - name: KEYCLOAK_ADMIN
          value: admin
        - name: KEYCLOAK_ADMIN_PASSWORD
          value: admin123
        - name: KC_HOSTNAME
          value: keycloak.local
        - name: KC_HOSTNAME_STRICT
          value: "false"
        ports:
        - containerPort: 8080
        volumeMounts:
        - name: keycloak-data
          mountPath: /opt/keycloak/data
      volumes:
      - name: keycloak-data
        hostPath:
          path: /mnt/keycloak-data
          type: DirectoryOrCreate
---
apiVersion: v1
kind: Service
metadata:
  name: keycloak
  namespace: myapp
spec:
  selector:
    app: keycloak
  ports:
  - port: 80
    targetPort: 8080
```

**Automation Script (`scripts/setup_keycloak_rest.sh`):**

```bash

#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
KEYCLOAK_URL="http://keycloak.local"
ADMIN_USER="admin"
ADMIN_PASS="admin123"
REALM_NAME="myrealm"
CLIENT_ID="myclient"
APP_SECRET_FILE="k8s/app/secret.yaml"
NAMESPACE="myapp"
# Optional RPC secret if needed for app
DRONE_RPC_SECRET="super-rpc-secret"

# =========================
# 1️⃣ Get admin token
# =========================
echo "➡️ Getting Keycloak admin token..."
TOKEN=$(curl -s -X POST "$KEYCLOAK_URL/realms/master/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "username=$ADMIN_USER" \
  -d "password=$ADMIN_PASS" \
  -d 'grant_type=password' \
  -d 'client_id=admin-cli' | jq -r .access_token)

# =========================
# 2️⃣ Create realm (idempotent)
# =========================
echo "➡️ Creating realm '$REALM_NAME' (if not exists)..."
curl -s -X POST "$KEYCLOAK_URL/admin/realms" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d "{\"realm\": \"$REALM_NAME\", \"enabled\": true}" || true

# =========================
# 3️⃣ Create client (idempotent)
# =========================
echo "➡️ Creating client '$CLIENT_ID'..."
curl -s -X POST "$KEYCLOAK_URL/admin/realms/$REALM_NAME/clients" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d "{
        \"clientId\": \"$CLIENT_ID\",
        \"enabled\": true,
        \"publicClient\": false,
        \"directAccessGrantsEnabled\": true
      }" || true

# =========================
# 4️⃣ Get client secret
# =========================
echo "➡️ Retrieving client secret..."
CLIENT_UUID=$(curl -s -X GET "$KEYCLOAK_URL/admin/realms/$REALM_NAME/clients?clientId=$CLIENT_ID" \
  -H "Authorization: Bearer $TOKEN" | jq -r '.[0].id')

CLIENT_SECRET=$(curl -s -X GET "$KEYCLOAK_URL/admin/realms/$REALM_NAME/clients/$CLIENT_UUID/client-secret" \
  -H "Authorization: Bearer $TOKEN" | jq -r '.value')

# =========================
# 5️⃣ Update app secret YAML file
# =========================
echo "➡️ Updating app secret YAML: $APP_SECRET_FILE"
yq eval ".stringData.KEYCLOAK_URL = \"$KEYCLOAK_URL\" |
         .stringData.KEYCLOAK_REALM = \"$REALM_NAME\" |
         .stringData.KEYCLOAK_CLIENT_ID = \"$CLIENT_ID\" |
         .stringData.KEYCLOAK_CLIENT_SECRET = \"$CLIENT_SECRET\"" \
    -i "$APP_SECRET_FILE"

echo "✅ App secret YAML updated"

# =========================
# 6️⃣ Apply the secret dynamically in Kubernetes
# =========================
echo "➡️ Applying secret dynamically in Kubernetes..."
kubectl -n "$NAMESPACE" create secret generic myapp-keycloak-secret \
  --from-literal=KEYCLOAK_URL="$KEYCLOAK_URL" \
  --from-literal=KEYCLOAK_REALM="$REALM_NAME" \
  --from-literal=KEYCLOAK_CLIENT_ID="$CLIENT_ID" \
  --from-literal=KEYCLOAK_CLIENT_SECRET="$CLIENT_SECRET" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "✅ Keycloak secret applied dynamically to Kubernetes"
echo "✅ Keycloak REST API automation complete!"


```

**Implementation Notes:**

* Ensure that `jq` and `yq` are installed on the system where the script is executed.
* The script assumes that Keycloak is accessible at `http://keycloak.local`. Adjust the URL if your setup differs.
* The script retrieves an admin token using the provided credentials. Ensure that the admin credentials are correct and have sufficient permissions.
* The script creates a realm and a client with the specified names. If these already exist, the creation steps will be skipped.
* The client secret is retrieved and updated in the specified secret file, which is then applied to the Kubernetes cluster.

---

### **Method 2: YAML / Realm Import (Offline)**

**Overview:**
This method involves predefining the realm and client configurations in a JSON file and instructing Keycloak to import this file during startup. It is suitable for scenarios where you prefer a predefined configuration without dynamic creation.

**Realm Configuration (`myrealm.json`):**

```json
{
  "realm": "myrealm",
  "enabled": true,
  "clients": [
    {
      "clientId": "myclient",
      "enabled": true,
      "publicClient": false,
      "secret": "pre-generated-secret",
      "directAccessGrantsEnabled": true,
      "redirectUris": ["http://myapp.local/*"]
    }
  ],
  "users": [
    {
      "username": "admin",
      "email": "admin@gitea.local",
      "enabled": true,
      "credentials": [
        {
          "type": "password",
          "value": "admin123"
        }
      ],
      "realmRoles": ["admin"]
    }
  ]
}
```

**Deployment Configuration (`deployment-service.yaml`):**

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: keycloak
  namespace: myapp
spec:
  replicas: 1
  selector:
    matchLabels:
      app: keycloak
  template:
    metadata:
      labels:
        app: keycloak
    spec:
      containers:
      - name: keycloak
        image: registry.local:5000/keycloak/keycloak:24.0.5
        args: ["start-dev", "--import-realm", "/opt/keycloak/data/import/myrealm.json"]
        ports:
        - containerPort: 8080
        volumeMounts:
        - name: keycloak-data
          mountPath: /opt/keycloak/data
        - name: keycloak-import
          mountPath: /opt/keycloak/data/import
      volumes:
      - name: keycloak-data
        hostPath:
          path: /mnt/keycloak-data
          type: DirectoryOrCreate
      - name: keycloak-import
        hostPath:
          path: /mnt/keycloak-import
          type: DirectoryOrCreate
---
apiVersion: v1
kind: Service
metadata:
  name: keycloak
  namespace: myapp
spec:
  selector:
    app: keycloak
  ports:
  - port: 80
    targetPort: 8080
```

**App Secret Configuration (`k8s/app/secret.yaml`):**

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: myapp-secret
  namespace: myapp
type: Opaque
stringData:
  KEYCLOAK_URL: "http://keycloak.local"
  KEYCLOAK_REALM: "myrealm"
  KEYCLOAK_CLIENT_ID: "myclient"
  KEYCLOAK_CLIENT_SECRET: "pre-generated-secret"
```

**Implementation Notes:**

* Ensure that the `myrealm.json` file is placed at `/mnt/keycloak-import/myrealm.json` on the node where the Keycloak pod will run.
* Keycloak will import the realm configuration during pod startup. If the realm already exists, the import operation will be skipped to avoid overwriting existing configurations.
* The client secret is predefined in the JSON file. If you need to update the secret, modify the `myrealm.json` file and redeploy the Keycloak pod.
* This method is fully offline and does not require network access to Keycloak's REST API.

---

## **Comparison Table**

| Method              | Pros                                   | Cons                                |
| ------------------- | -------------------------------------- | ----------------------------------- |
| REST API Automation | Dynamic, idempotent, no pod exec       | Requires Keycloak to be running     |
| YAML / Realm Import | Fully offline, predictable, no scripts | Client secret must be pre-generated |

---

## **Documentation Links**

* [Keycloak Importing and Exporting Realms](https://www.keycloak.org/server/importExport)
* [Keycloak Operator Realm Import](https://www.keycloak.org/operator/realm-import)
* [Automating a realm import](https://www.keycloak.org/operator/realm-import)
* [Keycloak in Docker — automated configuration with JSON](https://medium.com/@devripper133127/keycloak-in-docker-automated-configuration-with-json-config-216f86bb4ad7)

---

If you need further assistance with integrating these methods into your CI/CD pipeline or have questions about specific configurations, feel free to ask!
