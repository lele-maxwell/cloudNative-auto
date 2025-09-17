Perfect Maxwell ✅ I’ll give you a **full ArgoCD automation package** with:

1. **Image list** (with official sources + offline tagging instructions)
2. **Online installation script**
3. **Offline installation script** (patched for local registry)
4. **ArgoCD Application YAML** (to auto-sync your `gitops` repo after install)
5. **Documentation** (step-by-step for both online and offline cases)

---

# 📦 1. ArgoCD Required Images (v2.11.0)

From the official [ArgoCD install.yaml](https://raw.githubusercontent.com/argoproj/argo-cd/v2.11.0/manifests/install.yaml), these are the images you need:

| Component                                                                      | Official Image                                      | Offline Mirror Example                       |
| ------------------------------------------------------------------------------ | --------------------------------------------------- | -------------------------------------------- |
| ArgoCD core (server, repo-server, application-controller, apps, notifications) | `quay.io/argoproj/argocd:v2.11.0`                   | `10.223.54.231:5000/argoproj/argocd:v2.11.0` |
| Dex (OIDC provider)                                                            | `ghcr.io/dexidp/dex:v2.37.0`                        | `10.223.54.231:5000/dexidp/dex:v2.37.0`      |
| Redis (caching layer)                                                          | `public.ecr.aws/docker/library/redis:7.0.15-alpine` | `10.223.54.231:5000/redis:7.0.15-alpine`     |

---

### 🔄 Pre-pull & Push to Local Registry (for offline)

```bash
# ArgoCD
docker pull quay.io/argoproj/argocd:v2.11.0
docker tag quay.io/argoproj/argocd:v2.11.0 10.223.54.231:5000/argoproj/argocd:v2.11.0
docker push 10.223.54.231:5000/argoproj/argocd:v2.11.0

# Dex
docker pull ghcr.io/dexidp/dex:v2.37.0
docker tag ghcr.io/dexidp/dex:v2.37.0 10.223.54.231:5000/dexidp/dex:v2.37.0
docker push 10.223.54.231:5000/dexidp/dex:v2.37.0

# Redis
docker pull public.ecr.aws/docker/library/redis:7.0.15-alpine
docker tag public.ecr.aws/docker/library/redis:7.0.15-alpine 10.223.54.231:5000/redis:7.0.15-alpine
docker push 10.223.54.231:5000/redis:7.0.15-alpine
```

---

# 🟢 2. Online ArgoCD Install Script

```bash
#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="argocd"
ARGOCD_VERSION="v2.11.0"

log() { echo -e "\n==> $*"; }

# Namespace
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Install
kubectl apply -n "$NAMESPACE" -f https://raw.githubusercontent.com/argoproj/argo-cd/$ARGOCD_VERSION/manifests/install.yaml

# Wait for pods
kubectl wait --for=condition=Available deployment --all -n "$NAMESPACE" --timeout=600s

# Admin password
log "Admin password:"
kubectl -n "$NAMESPACE" get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo

# Expose
kubectl patch svc argocd-server -n "$NAMESPACE" -p '{"spec": {"type": "NodePort"}}'
```

---

# 🔴 3. Offline ArgoCD Install Script (with GitOps Application)

```bash
#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="argocd"
ARGOCD_VERSION="v2.11.0"
LOCAL_REGISTRY="10.223.54.231:5000"
MANIFESTS_DIR="./argocd-offline"

ARGOCD_IMAGE="$LOCAL_REGISTRY/argoproj/argocd:$ARGOCD_VERSION"
DEX_IMAGE="$LOCAL_REGISTRY/dexidp/dex:v2.37.0"
REDIS_IMAGE="$LOCAL_REGISTRY/redis:7.0.15-alpine"

GITOPS_REPO="http://gitea.my.local/gitops-repo.git"   # 🔄 change this
APP_NAMESPACE="myapp"

log() { echo -e "\n==> $*"; }

# Namespace
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Download manifests (once)
mkdir -p "$MANIFESTS_DIR"
if [ ! -f "$MANIFESTS_DIR/install.yaml" ]; then
  curl -sSL -o "$MANIFESTS_DIR/install.yaml" \
    https://raw.githubusercontent.com/argoproj/argo-cd/$ARGOCD_VERSION/manifests/install.yaml
fi

# Rewrite images
sed -i "s#quay.io/argoproj/argocd:.*#$ARGOCD_IMAGE#g" "$MANIFESTS_DIR/install.yaml"
sed -i "s#ghcr.io/dexidp/dex:.*#$DEX_IMAGE#g" "$MANIFESTS_DIR/install.yaml"
sed -i "s#public.ecr.aws/docker/library/redis:.*#$REDIS_IMAGE#g" "$MANIFESTS_DIR/install.yaml"

# Apply ArgoCD
kubectl apply -n "$NAMESPACE" -f "$MANIFESTS_DIR/install.yaml"

# Wait
kubectl wait --for=condition=Available deployment --all -n "$NAMESPACE" --timeout=600s

# Admin password
log "Admin password:"
kubectl -n "$NAMESPACE" get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo

# Expose
kubectl patch svc argocd-server -n "$NAMESPACE" -p '{"spec": {"type": "NodePort"}}'

# Apply GitOps Application
log "Creating GitOps Application..."
cat <<EOF | kubectl apply -n "$NAMESPACE" -f -
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: myapp-gitops
spec:
  project: default
  source:
    repoURL: "$GITOPS_REPO"
    targetRevision: HEAD
    path: manifests
  destination:
    server: https://kubernetes.default.svc
    namespace: $APP_NAMESPACE
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
EOF

log "✅ Offline ArgoCD installation complete with GitOps Application!"
```

---

# 📄 4. Example `Application` YAML (separate file if needed)

`myapp-gitops-application.yaml`

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: myapp-gitops
  namespace: argocd
spec:
  project: default
  source:
    repoURL: http://gitea.my.local/gitops-repo.git
    targetRevision: HEAD
    path: manifests
  destination:
    server: https://kubernetes.default.svc
    namespace: myapp
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
```

---

# 📑 5. Documentation Summary

### ✅ Online ArgoCD

* Runs official manifest directly from GitHub
* Uses public registries (`quay.io`, `ghcr.io`, `public.ecr.aws`)
* Script: `online-argocd-install.sh`

### ✅ Offline ArgoCD

1. Pre-pull & push required images into local registry
2. Download manifests once
3. Patch manifests to replace image sources with local registry
4. Apply them in cluster
5. Wait for pods, retrieve admin password
6. Create an **Application** pointing to your `gitops` repo for auto-sync

* Script: `offline-argocd-install.sh`
* Optional YAML: `myapp-gitops-application.yaml`

---

👉 Maxwell, do you also want me to **bundle these scripts + YAML into one structured repo layout** (like `scripts/`, `manifests/`), so you can just clone and run it in your automation pipeline?
