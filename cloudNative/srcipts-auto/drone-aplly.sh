#!/usr/bin/env bash
set -euo pipefail

BASE_PATH="/home/ubuntu/cloudNative/infra/gitops/drone"
NAMESPACE="drone"

echo "➡️ Applying Drone PVC..."
k3s kubectl apply -f "$BASE_PATH/drone-pvc.yaml"

echo "➡️ Applying Drone Secret Template..."
k3s kubectl apply -f "$BASE_PATH/secret.drone-template.yaml"

echo "➡️ Deploying Drone Server..."
k3s kubectl apply -f "$BASE_PATH/drone-deployment.yaml"

echo "➡️ Applying Drone Ingress..."
k3s kubectl apply -f "$BASE_PATH/drone-ingress.yaml"

echo "➡️ Deploying Drone Runner RBAC..."
k3s kubectl apply -f "$BASE_PATH/runner-rbac.yaml"

echo "➡️ Deploying Drone Runner..."
k3s kubectl apply -f "$BASE_PATH/runner-deployment.yaml"

echo "➡️ Waiting for Drone Server pods to be ready..."
k3s kubectl -n "$NAMESPACE" wait --for=condition=ready pod -l app=drone-server --timeout=180s

echo "➡️ Waiting for Drone Runner pods to be ready..."
k3s kubectl -n "$NAMESPACE" wait --for=condition=ready pod -l app=drone-runner --timeout=180s

echo "✅ Drone Deployment Complete!"
