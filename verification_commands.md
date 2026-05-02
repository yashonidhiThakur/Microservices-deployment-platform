# Verification Commands for Phase 1 (Blue-Green Deployment Setup)

This document contains the exact commands to run and their expected outputs to justify that the Phase 1 implementation (adding `slot: blue` labels) is working correctly.

## 0. Prerequisites (Docker & Minikube)
Before applying the configurations to Kubernetes, Minikube needs to be running. Since Minikube relies on Docker as its driver on most Windows setups, Docker must be running first.

### Step 0.1: Start Docker Desktop
You can start Docker Desktop by opening it from your Windows Start Menu, or you can run this command in PowerShell to launch it:
```powershell
Start-Process "C:\Program Files\Docker\Docker\Docker Desktop.exe"
```
*Note: Wait a minute for Docker Engine to fully start up. You should see the Docker icon in your system tray turn solid or show "Engine running".*

### Step 0.2: Start Minikube
Once Docker is running, you need to start your local Kubernetes cluster. As per your project's configuration, you should allocate enough memory and CPU:
```powershell
minikube start --memory=10240 --cpus=4
```

### Step 0.3: Verify Minikube Status
Check that your cluster is up and running successfully:
```powershell
minikube status
```
**Expected Output:**
```
minikube
type: Control Plane
host: Running
kubelet: Running
apiserver: Running
kubeconfig: Configured
```

---


## 1. Sanity Check - Verify Files Modified
**Command:**
```powershell
Get-ChildItem -Path k8s -Recurse -File | Select-String -Pattern "slot: blue" | Select-Object Path, Line
```
**Expected Output:**
You should see exactly these files listed (each deployment file appears twice, service files and the configmap once):
- k8s\active-slot-configmap.yml
- k8s\auth\deployment.yml (2 times)
- k8s\auth\service.yml
- k8s\cart\deployment.yml (2 times)
- k8s\cart\service.yml
- k8s\consumer\deployment.yml (2 times)
- k8s\gateway\deployment.yml (2 times)
- k8s\gateway\service.yml
- k8s\inventory\deployment.yml (2 times)
- k8s\inventory\service.yml
- k8s\payment\deployment.yml (2 times)
- k8s\payment\service.yml

---

## 2. Apply ConfigMap
**Command:**
```powershell
kubectl apply -f k8s/active-slot-configmap.yml
```
**Expected Output:**
```
configmap/active-slot created
```
*(If already created before, it will say `configured` or `unchanged`)*

---

## 3. Apply Service and Deployment Changes
**Command:**
```powershell
kubectl replace --force -f k8s/gateway/deployment.yml -f k8s/gateway/service.yml
kubectl replace --force -f k8s/auth/deployment.yml -f k8s/auth/service.yml
kubectl replace --force -f k8s/cart/deployment.yml -f k8s/cart/service.yml
kubectl replace --force -f k8s/payment/deployment.yml -f k8s/payment/service.yml
kubectl replace --force -f k8s/inventory/deployment.yml -f k8s/inventory/service.yml
kubectl replace --force -f k8s/consumer/deployment.yml
```
**Expected Output (for each command):**
```
deployment.apps/... deleted
service/... deleted
deployment.apps/... replaced
service/... replaced
```
*(Because deployment selectors are immutable in Kubernetes, `replace --force` tears down the old deployment and builds the new one with the `slot: blue` label, which is required to avoid the "field is immutable" error).*

---

## 4. Verify Pods Restarted Successfully
**Command:**
```powershell
kubectl get pods
```
**Expected Output:**
All pods should return to `Running` status. None should be stuck in `CrashLoopBackOff` or `Error`.
```
NAME                                  READY   STATUS    RESTARTS   AGE
api-gateway-xxxxx                     1/1     Running   0          ...
auth-service-xxxxx                    1/1     Running   0          ...
cart-service-xxxxx                    1/1     Running   0          ...
payment-service-xxxxx                 1/1     Running   0          ...
inventory-service-xxxxx               1/1     Running   0          ...
inventory-consumer-xxxxx              1/1     Running   0          ...
rabbitmq-xxxxx                        1/1     Running   0          ...
redis-xxxxx                           1/1     Running   0          ...
```

---

## 5. Verification 1 — ConfigMap Value
**Command:**
```powershell
kubectl get configmap active-slot -o jsonpath='{.data.slot}'
```
**Expected Output:**
```
blue
```

---

## 6. Verification 2 — Pod Labels
**Command:**
```powershell
kubectl get pods --show-labels
```
**Expected Output:**
Every pod row (for gateway, auth, cart, payment, inventory, consumer) should have `slot=blue` visible in the `LABELS` column.

---

## 7. Verification 3 — Service Selectors
**Command:**
```powershell
kubectl describe service payment-service | Select-String -Pattern "Selector" -Context 0,5
```
**Expected Output:**
```
Selector:  app=payment-service,slot=blue
```
*(You can repeat this command for `auth-service`, `cart-service`, `inventory-service`, and `gateway-service` to see `slot=blue` in their selectors)*

---

## 8. Verification 4 — End-to-End Demo
**Command:**
```powershell
minikube service gateway-service
```
**Expected Output:**
The browser will open. You should be able to log in, add an item to the cart, complete a checkout, and see the inventory decrement correctly. This confirms that adding the new routing labels did not break internal networking between microservices.


# Verification Commands for Phase 2 (Health Checks)

## 1. Verify Health Endpoints Exist
**Command:**
```powershell
Select-String -Path "api_gateway\main.py", "auth_service\main.py", "cart_service\main.py", "payment_service\main.py", "inventory_service\main.py" -Pattern "def health"
```
**Expected Output:**
```
api_gateway\main.py:165:def health():
auth_service\main.py:77:def health():
cart_service\main.py:104:def health():
payment_service\main.py:154:def health():
inventory_service\main.py:30:def health():
```

## 2. Commit and Push Health Endpoints
Push these changes to GitHub so the pipeline builds the new Docker images.
**Command:**
```powershell
git add api_gateway/main.py auth_service/main.py cart_service/main.py payment_service/main.py inventory_service/main.py
git commit -m "add /health endpoint to all services"
git push origin main
```
*Wait for GitHub Actions Pipeline 1 to fully complete before proceeding to the next step.*

## 3. Restart Deployments to Pull New Images
**Command:**
```powershell
kubectl rollout restart deployment/api-gateway
kubectl rollout restart deployment/auth-service
kubectl rollout restart deployment/cart-service
kubectl rollout restart deployment/payment-service
kubectl rollout restart deployment/inventory-service
```
**Expected Output:**
```
deployment.apps/api-gateway restarted
...
```

## 4. Run the Health Check Script
**Command:**
```powershell
bash scripts/health-check.sh blue
```
*(If you do not have bash in PowerShell, you can run this command in Git Bash or WSL)*
**Expected Output:**
```
=======================================
Running health checks for slot: blue
=======================================

Checking auth-service (forwarding localhost:9003 → auth-service:8003)...
  ✓ auth-service is healthy (HTTP 200)

Checking cart-service (forwarding localhost:9004 → cart-service:8004)...
  ✓ cart-service is healthy (HTTP 200)

Checking payment-service (forwarding localhost:9005 → payment-service:8005)...
  ✓ payment-service is healthy (HTTP 200)

Checking inventory-service (forwarding localhost:9002 → inventory-service:8002)...
  ✓ inventory-service is healthy (HTTP 200)

Checking gateway-service (forwarding localhost:9000 → gateway-service:8000)...
  ✓ gateway-service is healthy (HTTP 200)

=======================================
RESULT: All health checks passed
=======================================
```

## 5. Verify Script Exit Code
**Command:**
```powershell
echo $?
```
**Expected Output:**
```
True
```
*(In PowerShell, $? returns True for success. In bash, echo $? will return 0)*

## 6. Commit the Script
**Command:**
```powershell
git add scripts/health-check.sh
git commit -m "add health check script for blue-green deployment"
git push origin main
```
