#!/bin/bash
# deploy-standby.sh
# Deploys new images to the *inactive* slot (read from active-slot ConfigMap),
# waits for pods, runs health checks. Does not move traffic — run switch-traffic.sh after.
# Run after Pipeline 1 has pushed images for git rev-parse HEAD to Docker Hub.
# Usage: ./scripts/deploy-standby.sh

set -euo pipefail

echo "======================================="
echo " Deploy Standby — Blue-Green Deployment "
echo "======================================="
echo ""

# Step 1 — Active slot from cluster (source of truth)
ACTIVE=$(kubectl get configmap active-slot -o jsonpath='{.data.slot}')
if [ -z "$ACTIVE" ]; then
  echo "ERROR: Cannot read active-slot ConfigMap."
  echo "Is Minikube running? Run: minikube status"
  exit 1
fi

if [ "$ACTIVE" != "blue" ] && [ "$ACTIVE" != "green" ]; then
  echo "ERROR: active-slot ConfigMap must be blue or green (got: $ACTIVE)"
  exit 1
fi

if [ "$ACTIVE" = "blue" ]; then
  INACTIVE="green"
else
  INACTIVE="blue"
fi

echo "Current active slot (live traffic): $ACTIVE"
echo "Deploying to inactive slot: $INACTIVE"
echo ""

# Step 2 — Image tag from current git commit
IMAGE_TAG=$(git rev-parse HEAD)
echo "Image tag to deploy: $IMAGE_TAG"
echo ""

# Deployment resource names for microservices in a given slot (matches k8s YAML metadata.name)
deployment_name_for_slot() {
  local base=$1
  local slot=$2
  if [ "$slot" = "green" ]; then
    echo "${base}-green"
  else
    echo "$base"
  fi
}

MICRO_BASES=(api-gateway auth-service cart-service payment-service inventory-service inventory-consumer)

echo "Cleaning up previous $INACTIVE slot deployments..."
for BASE in "${MICRO_BASES[@]}"; do
  kubectl delete deployment "$(deployment_name_for_slot "$BASE" "$INACTIVE")" --ignore-not-found=true 2>/dev/null || true
done

sleep 5

echo "Deploying all services to $INACTIVE slot..."
echo ""

DEPLOY_FAILED=0
DIRS=(gateway auth cart payment inventory consumer)

for DIR in "${DIRS[@]}"; do
  if [ "$INACTIVE" = "green" ]; then
    MANIFEST="k8s/${DIR}/deployment-green.yml"
  else
    MANIFEST="k8s/${DIR}/deployment.yml"
  fi
  echo "  Applying $MANIFEST..."
  if sed "s/:latest/:$IMAGE_TAG/g" "$MANIFEST" | kubectl apply -f -; then
    echo "  ✓ $DIR → $INACTIVE applied"
  else
    echo "  ✗ $DIR → $INACTIVE FAILED to apply"
    DEPLOY_FAILED=1
  fi
done

if [ "$DEPLOY_FAILED" = "1" ]; then
  echo ""
  echo "ERROR: One or more deployments failed to apply."
  echo "Check the errors above and fix before retrying."
  exit 1
fi

echo ""
echo "Waiting for all $INACTIVE pods to reach Running state (timeout: 3 minutes)..."
if kubectl wait --for=condition=ready pod \
  -l "slot=$INACTIVE" \
  --timeout=180s; then
  echo "All $INACTIVE pods are ready."
else
  echo ""
  echo "ERROR: Pods did not become ready in time."
  echo "Check pod status: kubectl get pods -l slot=$INACTIVE"
  echo "Check pod logs: kubectl logs -l slot=$INACTIVE"
  echo "Tearing down $INACTIVE slot..."
  for BASE in "${MICRO_BASES[@]}"; do
    kubectl delete deployment "$(deployment_name_for_slot "$BASE" "$INACTIVE")" --ignore-not-found=true
  done
  exit 1
fi

echo ""
echo "Running health checks against $INACTIVE slot..."
echo ""

if ./scripts/health-check.sh "$INACTIVE"; then
  echo ""
  echo "======================================="
  echo " SUCCESS"
  echo " Slot '$INACTIVE' is healthy and waiting"
  echo " Live traffic is still on: $ACTIVE"
  echo ""
  echo " When you are ready to switch, run:"
  echo " ./scripts/switch-traffic.sh"
  echo "======================================="
else
  echo ""
  echo "======================================="
  echo " HEALTH CHECKS FAILED"
  echo " Tearing down $INACTIVE slot..."
  echo "======================================="
  for BASE in "${MICRO_BASES[@]}"; do
    kubectl delete deployment "$(deployment_name_for_slot "$BASE" "$INACTIVE")" --ignore-not-found=true
  done
  echo "$ACTIVE is still live. No user impact."
  exit 1
fi
