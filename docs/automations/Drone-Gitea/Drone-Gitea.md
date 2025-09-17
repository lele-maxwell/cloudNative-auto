

---
# Option 1 exec to create admin
# Automating Drone-Gitea Integration

This document explains how to automate the creation of a Gitea OAuth2 application for Drone CI and update the Kubernetes secret manifest and cluster secret automatically.

---

## 1. Overview

Drone CI requires an OAuth2 application in Gitea to authenticate with it. This script automates the following tasks:

1. Ensure a Gitea **admin user** exists.
2. Generate an **admin API token**.
3. Create an **OAuth2 application** in Gitea.
4. Update the **Drone secret manifest** (`drone-secret.yaml`) with:

   * `DRONE_GITEA_CLIENT_ID`
   * `DRONE_GITEA_CLIENT_SECRET`
   * `DRONE_RPC_SECRET` (randomly generated).
5. Apply the secret directly to the Kubernetes cluster.

---

## 2. Requirements

* Kubernetes cluster with Gitea deployed.
* `kubectl` CLI with access to the cluster.
* `jq` and `yq` installed for JSON/YAML parsing.
* `openssl` installed for generating random secrets.
* Drone namespace exists (`drone`).

---

## 3. File Structure

```
k8s/
├── app/
│   └── secret.yaml
└── drone-secret.yaml   # Drone secret manifest
```

* `drone-secret.yaml` format:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: drone-secret
  namespace: drone
type: Opaque
stringData:
  DRONE_GITEA_CLIENT_ID: ""
  DRONE_GITEA_CLIENT_SECRET: ""
  DRONE_RPC_SECRET: ""
```

---

## 4. Script: `setup_drone_gitea.sh`

### 4.1 Purpose

* Fully automate Drone-Gitea integration.
* Update both manifest and live Kubernetes secret.
* Generate a secure random `DRONE_RPC_SECRET`.

### 4.2 Steps Performed

1. **Resolve Gitea pod dynamically** using label selector.
2. **Bootstrap admin user** if it doesn’t exist.
3. **Generate admin token** automatically (idempotent).
4. **Create OAuth2 application** for Drone via Gitea API.
5. **Update manifest** (`drone-secret.yaml`) with `CLIENT_ID`, `CLIENT_SECRET`, and random `DRONE_RPC_SECRET`.
6. **Apply secret live** to Kubernetes.

---

### 4.3 Usage

```bash
chmod +x setup_drone_gitea.sh
./setup_drone_gitea.sh
```

* The script does **not require manual intervention**.
* The generated `DRONE_RPC_SECRET` changes on each run.

---

### 4.4 Output

* Updated `drone-secret.yaml`:

```yaml
stringData:
  DRONE_GITEA_CLIENT_ID: "<generated-client-id>"
  DRONE_GITEA_CLIENT_SECRET: "<generated-client-secret>"
  DRONE_RPC_SECRET: "<randomly-generated-secret>"
```

* Kubernetes secret applied in the `drone` namespace:

```bash
kubectl -n drone get secret drone-gitea-secret
```

---

## 5. Notes & Recommendations

* Ensure **Gitea ingress (`http://gitea.local`)** is resolvable from the machine running the script.
* The script is **idempotent**; it regenerates tokens and updates secrets safely.
* Later, you can run `kubectl apply -f k8s/drone-secret.yaml` to re-apply secrets from the manifest.
* This workflow allows offline/local registries and private clusters, as long as Gitea pod is reachable via Kubernetes networking.

---

## 6. Example Drone Secret Creation Command

The script internally runs:

```bash
kubectl -n drone create secret generic drone-gitea-secret \
  --from-literal=DRONE_GITEA_CLIENT_ID="$CLIENT_ID" \
  --from-literal=DRONE_GITEA_CLIENT_SECRET="$CLIENT_SECRET" \
  --from-literal=DRONE_RPC_SECRET="$DRONE_RPC_SECRET" \
  --dry-run=client -o yaml | kubectl apply -f -
```

This ensures the **live cluster secret** matches the manifest.

---

This documentation can be saved as `docs/DRONE_GITEA_AUTOMATION.md` in your repo.

---

If you want, I can also **include a full flow diagram in Mermaid** to visually show how Gitea → Drone → Kubernetes secret works.

Do you want me to do that?

# option 2 create user at startup 

yaml file
``` 
apiVersion: apps/v1
kind: Deployment
metadata:
  name: gitea
  namespace: gitops
spec:
  replicas: 1
  selector:
    matchLabels:
      app: gitea
  template:
    metadata:
      labels:
        app: gitea
    spec:
      containers:
      - name: gitea
        image: registry.local:5000/gitea:1.22.3
        ports:
        - containerPort: 3000
          name: http
        - containerPort: 22
          name: ssh
        env:
        - name: USER_UID
          value: "1000"
        - name: USER_GID
          value: "1000"
        - name: GITEA__SERVER__ROOT_URL
          value: "http://gitea.local"
        # Admin bootstrap
        - name: GITEA__SECURITY__INSTALL_LOCK
          value: "false"
        - name: GITEA__ADMIN__USER
          value: "admin"
        - name: GITEA__ADMIN__PASSWORD
          value: "adminpass"
        - name: GITEA__ADMIN__EMAIL
          value: "admin@gitea.local"
        # Database config (example, adjust as needed)
        - name: GITEA__DATABASE__DB_TYPE
          value: "postgres"
        - name: GITEA__DATABASE__HOST
          value: "gitea-db.gitops.svc.cluster.local:5432"
        - name: GITEA__DATABASE__NAME
          value: "gitea"
        - name: GITEA__DATABASE__USER
          value: "gitea"
        - name: GITEA__DATABASE__PASSWD
          value: "gitea-password"
        volumeMounts:
        - name: gitea-data
          mountPath: /data
      volumes:
      - name: gitea-data
        hostPath:
          path: /mnt/gitea-data
          type: DirectoryOrCreate
---
apiVersion: v1
kind: Service
metadata:
  name: gitea
  namespace: gitops
spec:
  selector:
    app: gitea
  ports:
  - port: 3000
    targetPort: 3000
    name: http
  - port: 22
    targetPort: 22
    name: ssh


```