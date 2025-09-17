Got it ✅ — we’ll keep it **online for now**, much simpler since we don’t need to worry about image prefixing or preloading.

Here’s the **online Linkerd + Viz install script** (it uses the public registry directly, no local registry needed). It will:

1. Install Linkerd CLI
2. Run pre-checks
3. Install CRDs + control plane
4. Install Viz extension
5. Verify installation
6. Open dashboard
7. Inject Linkerd into all deployments in the `myapp` namespace only

---

```bash
#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
LINKERD_BIN="$HOME/.linkerd2/bin"
NAMESPACE="myapp"

# =========================
# FUNCTIONS
# =========================
log() { echo -e "\n==> $*"; }

# =========================
# 1) Install Linkerd CLI
# =========================
log "Installing Linkerd CLI..."
curl --proto '=https' --tlsv1.2 -sSfL https://run.linkerd.io/install | sh
export PATH="$LINKERD_BIN:$PATH"
linkerd version

# =========================
# 2) Pre-installation checks
# =========================
log "Running pre-installation checks..."
linkerd check --pre

# =========================
# 3) Install CRDs
# =========================
log "Installing Linkerd CRDs..."
linkerd install --crds | kubectl apply -f -

# =========================
# 4) Install Linkerd control plane
# =========================
log "Installing Linkerd control plane..."
linkerd install | kubectl apply -f -

# =========================
# 5) Install Linkerd Viz extension
# =========================
log "Installing Linkerd Viz extension..."
linkerd viz install | kubectl apply -f -

# =========================
# 6) Verify installation
# =========================
log "Verifying Linkerd installation..."
linkerd check

# =========================
# 7) Open Linkerd dashboard
# =========================
log "Opening Linkerd Viz dashboard..."
linkerd viz dashboard &

# =========================
# 8) Inject Linkerd into myapp namespace
# =========================
log "Injecting Linkerd proxies into deployments in namespace '$NAMESPACE'..."
kubectl get deploy -n "$NAMESPACE" -o name | while read deploy; do
    kubectl get "$deploy" -n "$NAMESPACE" -o yaml | linkerd inject - | kubectl apply -f -
done

log "✅ Linkerd setup complete (online). Only deployments in '$NAMESPACE' have been injected."
```

---

### ✅ Usage

```bash
chmod +x install-linkerd.sh
./install-linkerd.sh
```

This will automatically install **Linkerd + Viz** and inject proxies into your `myapp` namespace.

---

Maxwell, do you want me to also **add automatic namespace creation (`linkerd`, `linkerd-viz`, `myapp`)** at the beginning of the script so you don’t need to create them manually?
