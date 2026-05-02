#!/bin/bash
# health-check.sh
# Checks all 5 HTTP services are responding on their /health endpoint
# Usage: ./scripts/health-check.sh blue
# Returns exit code 0 if all pass, exit code 1 if any fail

SERVICES=(
  "auth-service:8003"
  "cart-service:8004"
  "payment-service:8005"
  "inventory-service:8002"
  "gateway-service:8000"
)

SLOT=$1
if [ -z "$SLOT" ]; then
  echo "ERROR: You must pass a slot argument: blue or green"
  echo "Usage: ./scripts/health-check.sh blue"
  exit 1
fi

echo "======================================="
echo "Running health checks for slot: $SLOT"
echo "======================================="

FAILED=0

for SERVICE in "${SERVICES[@]}"; do
  NAME="${SERVICE%%:*}"
  PORT="${SERVICE##*:}"
  LOCAL_PORT="9${PORT: -3}"

  echo ""
  echo "Checking $NAME (forwarding localhost:$LOCAL_PORT → $NAME:$PORT)..."

  kubectl port-forward "service/$NAME" "$LOCAL_PORT:$PORT" \
    --pod-running-timeout=30s > /dev/null 2>&1 &
  PF_PID=$!

  sleep 3

  RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" \
    --max-time 5 \
    "http://localhost:$LOCAL_PORT/health" 2>/dev/null || echo "000")

  kill $PF_PID 2>/dev/null
  wait $PF_PID 2>/dev/null

  if [ "$RESPONSE" = "200" ]; then
    echo "  ✓ $NAME is healthy (HTTP 200)"
  else
    echo "  ✗ $NAME FAILED (HTTP $RESPONSE)"
    FAILED=1
  fi
done

echo ""
echo "======================================="
if [ "$FAILED" = "1" ]; then
  echo "RESULT: Health checks FAILED"
  echo "======================================="
  exit 1
else
  echo "RESULT: All health checks passed"
  echo "======================================="
  exit 0
fi
