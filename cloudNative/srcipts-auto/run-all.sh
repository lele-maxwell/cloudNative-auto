#!/usr/bin/env bash
set -euo pipefail

SCRIPTS_DIR="/home/maxwell/projects/crash_k8s/cloudNative-auto/cloudNative/srcipts-auto"

# List scripts in the correct order
SCRIPTS=(
  "creatNamespace.sh"
  "gitea-setup.sh"
  "drone-gitea.sh"
  "drone-aplly.sh"
  "keycloak.sh"
  "cnpg.sh"
  "argocd-setup.sh"
  "linkerd-setup.sh"
  "todoapp-deploy.sh"
)

for script in "${SCRIPTS[@]}"; do
  SCRIPT_PATH="$SCRIPTS_DIR/$script"

  # Check if script exists
  if [[ ! -f "$SCRIPT_PATH" ]]; then
    echo "❌ Script not found: $SCRIPT_PATH"
    exit 1
  fi

  # Ensure it's executable
  if [[ ! -x "$SCRIPT_PATH" ]]; then
    echo "⚠️  Script not executable, fixing permissions: $SCRIPT_PATH"
    chmod +x "$SCRIPT_PATH"
  fi

  echo "▶️ Running $script..."
  "$SCRIPT_PATH"
  
  # Success message
  echo "✅ Successfully completed: $script"
done

echo "🎉 All scripts executed successfully!"
