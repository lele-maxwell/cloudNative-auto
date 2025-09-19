#!/usr/bin/env bash
set -euo pipefail

# =========================
# CONFIGURATION
# =========================
LINKERD_BIN="$HOME/.linkerd2/bin"
LINKERD_NS="linkerd"
VIZ_NS="linkerd-viz"
MYAPP_NS="myapp"
KUBECTL="k3s kubectl"
LINKERD_INGRESS_MANIFEST="/home/ubuntu/cloudNative/infra/gitops/linkerd/linkerd-ingress.yaml"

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
linkerd install --crds | $KUBECTL apply -f -

# =========================
# 4) Install Linkerd control plane
# =========================
log "Installing Linkerd control plane..."
linkerd install | $KUBECTL apply -f -

# =========================
# 5) Install Linkerd Viz extension
# =========================
log "Installing Linkerd Viz extension..."
linkerd viz install | $KUBECTL apply -f -

# =========================
# 6) Verify installation
# =========================
log "Verifying Linkerd installation..."
linkerd check

# =========================
# 7) Inject Linkerd proxies into myapp namespace
# =========================
log "Injecting Linkerd proxies into deployments in namespace '$MYAPP_NS'..."
$KUBECTL get deploy -n "$MYAPP_NS" -o name | while read deploy; do
    $KUBECTL get "$deploy" -n "$MYAPP_NS" -o yaml | linkerd inject - | $KUBECTL apply -f -
done

# =========================
# 8) Patch Linkerd Viz web deployment to allow host DNS access
# =========================
log "Patching Linkerd Viz web deployment to append linkerd.local..."

CURRENT_ARGS=$($KUBECTL -n "$VIZ_NS" get deploy web -o jsonpath='{.spec.template.spec.containers[0].args}')
CLEAN_ARGS=$(echo "$CURRENT_ARGS" | sed -e 's/^\[//' -e 's/\]$//' -e 's/"//g')

if [[ "$CLEAN_ARGS" != *"linkerd.local"* ]]; then
  NEW_ARGS="$CLEAN_ARGS,--enforced-host=linkerd.local"
else
  NEW_ARGS="$CLEAN_ARGS"
fi

ARGS_JSON=$(echo "$NEW_ARGS" | tr ',' '\n' | jq -R . | jq -s .)

$KUBECTL -n "$VIZ_NS" patch deploy web --type=json -p="[
  {
    \"op\": \"replace\",
    \"path\": \"/spec/template/spec/containers/0/args\",
    \"value\": $ARGS_JSON
  }
]"

log "✅ Linkerd Viz patched to allow linkerd.local"

# =========================
# 9) Apply Linkerd ingress
# =========================
log "Applying Linkerd ingress..."
$KUBECTL apply -f "$LINKERD_INGRESS_MANIFEST"

log "✅ Linkerd ingress applied"

log "🎉 Linkerd setup complete (online). Only deployments in '$MYAPP_NS' have been injected."
