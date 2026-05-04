#!/bin/bash
# switch-traffic.sh
# Switches live traffic from the active slot to the inactive slot
# Only run this after ./scripts/deploy-standby.sh has completed successfully
# Usage: ./scripts/switch-traffic.sh

set -euo pipefail

# Delete all six microservice deployments for a slot (metadata.name matches k8s YAMLs)
delete_micro_deployments_for_slot() {
  local slot=$1
  for BASE in api-gateway auth-service cart-service payment-service inventory-service inventory-consumer; do
    if [ "$slot" = "green" ]; then
      kubectl delete deployment "${BASE}-green" --ignore-not-found=true
    else
      kubectl delete deployment "$BASE" --ignore-not-found=true
    fi
  done
}

# Service metadata.name -> selector label "app" (gateway-service targets api-gateway deployments)
app_for_service() {
  case "$1" in
    gateway-service) echo "api-gateway" ;;
    *) echo "$1" ;;
  esac
}

echo "======================================="
echo " Switch Traffic — Blue-Green Deployment"
echo "======================================="
echo ""

# Step 1 — Read current slots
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

echo "Currently live: $ACTIVE"
echo "Switching to: $INACTIVE"
echo ""

# Step 2 — Verify inactive slot has enough pods running
echo "Verifying $INACTIVE slot is deployed and running..."
COUNT=$(kubectl get pods -l slot=$INACTIVE \
  --field-selector=status.phase=Running \
  --no-headers 2>/dev/null | wc -l)
COUNT=$(echo $COUNT | tr -d ' ')

echo "Found $COUNT running pods in $INACTIVE slot."

if [ "$COUNT" -lt 5 ]; then
  echo ""
  echo "ERROR: Not enough pods running in $INACTIVE slot (found $COUNT, need at least 5)."
  echo "Run ./scripts/deploy-standby.sh first (deploys to the inactive slot), then retry."
  exit 1
fi

echo "Pod count verified."
echo ""

# Step 3 — Pre-switch health check on inactive slot
echo "Running pre-switch health checks on $INACTIVE slot..."
echo ""
if ! ./scripts/health-check.sh $INACTIVE; then
  echo ""
  echo "ERROR: Pre-switch health checks failed on $INACTIVE."
  echo "Do not switch. Fix the issue and run ./scripts/deploy-standby.sh again."
  exit 1
fi

echo ""
echo "Health checks passed. Proceeding with traffic switch..."
echo ""

# Step 4 — Switch all Service selectors to inactive slot
SERVICES="gateway-service auth-service cart-service payment-service inventory-service"

echo "Patching service selectors..."
for SERVICE in $SERVICES; do
  APP_LABEL=$(app_for_service "$SERVICE")
  echo "  Patching $SERVICE → slot=$INACTIVE (app=$APP_LABEL)..."
  kubectl patch service $SERVICE \
    -p "{\"spec\":{\"selector\":{\"app\":\"${APP_LABEL}\",\"slot\":\"${INACTIVE}\"}}}"
done

echo ""

# Step 5 — Update active-slot ConfigMap
echo "Updating active-slot ConfigMap to $INACTIVE..."
kubectl patch configmap active-slot \
  -p "{\"data\":{\"slot\":\"${INACTIVE}\"}}"

echo ""
echo "Traffic switched to $INACTIVE. Waiting 30 seconds before post-switch check..."
sleep 30

# Step 6 — Post-switch health check
echo ""
echo "Running post-switch health checks on now-live $INACTIVE slot..."
echo ""

if ./scripts/health-check.sh $INACTIVE; then
  echo ""
  echo "======================================="
  echo " SWITCH SUCCESSFUL"
  echo " Live traffic is now on: $INACTIVE"
  echo " Previous slot ($ACTIVE) kept warm"
  echo " for instant rollback if needed"
  echo "======================================="
else
  echo ""
  echo "======================================="
  echo " POST-SWITCH HEALTH CHECK FAILED"
  echo " ROLLING BACK TO $ACTIVE..."
  echo "======================================="
  echo ""

  # Rollback — switch all selectors back to original active slot
  for SERVICE in $SERVICES; do
    APP_LABEL=$(app_for_service "$SERVICE")
    echo "  Rolling back $SERVICE → slot=$ACTIVE (app=$APP_LABEL)..."
    kubectl patch service $SERVICE \
      -p "{\"spec\":{\"selector\":{\"app\":\"${APP_LABEL}\",\"slot\":\"${ACTIVE}\"}}}"
  done

  # Revert ConfigMap
  kubectl patch configmap active-slot \
    -p "{\"data\":{\"slot\":\"${ACTIVE}\"}}"

  # Tear down broken inactive slot (deployment names differ: blue has no -blue suffix)
  echo ""
  echo "Tearing down broken $INACTIVE deployments..."
  delete_micro_deployments_for_slot "$INACTIVE"

  echo ""
  echo "======================================="
  echo " ROLLBACK COMPLETE"
  echo " Live traffic restored to: $ACTIVE"
  echo " Check kubectl logs for the failing service"
  echo "======================================="
  exit 1
fi
