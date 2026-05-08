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
.\scripts\health-check.ps1 blue
```
*(This runs fully in PowerShell; no bash/WSL required.)*
**Expected Output:**
*(Lines show `deployment/...` targets so the chosen slot is checked even when Services route elsewhere.)*
```
=======================================
Running health checks for slot: blue
=======================================

Checking auth-service (forwarding localhost:9003 → deployment/auth-service:8003)...
  ✓ auth-service is healthy (HTTP 200)

Checking cart-service (forwarding localhost:9004 → deployment/cart-service:8004)...
  ✓ cart-service is healthy (HTTP 200)

Checking payment-service (forwarding localhost:9005 → deployment/payment-service:8005)...
  ✓ payment-service is healthy (HTTP 200)

Checking inventory-service (forwarding localhost:9002 → deployment/inventory-service:8002)...
  ✓ inventory-service is healthy (HTTP 200)

Checking gateway-service (forwarding localhost:9000 → deployment/api-gateway:8000)...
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


# Verification Commands for Phase 3 (Green Deployments and Local Scripts)

Phase 3 no longer uses a second GitHub Actions pipeline, tunnels (ngrok/cloudflared), or extra Kubernetes secrets for remote deploy. Pipeline 1 still builds and pushes images on every push to `main`. After those images exist on Docker Hub, you run **`scripts/deploy-standby.sh`** and **`scripts/switch-traffic.sh`** locally (Git Bash or WSL) where Minikube is running.

**How standby deploy picks the slot:** `kubectl get configmap active-slot` is the source of truth for which slot is **live**. `./scripts/deploy-standby.sh` deploys only to the **inactive** slot — it applies `k8s/*/deployment-green.yml` when the inactive slot is green, and `k8s/*/deployment.yml` when the inactive slot is blue — so you can alternate releases after each successful switch. `./scripts/switch-traffic.sh` updates Service selectors and the same ConfigMap when you cut traffic over.

### PowerShell-only option (no installs)
If you do not want to install Git Bash/WSL, you can run the exact same flow in PowerShell:
- **Deploy standby:** `.\scripts\deploy-standby.ps1`
- **Switch traffic:** `.\scripts\switch-traffic.ps1`
- **Health checks:** `.\scripts\health-check.ps1 <blue|green>`

## 1. Verify Green Deployment Files Exist
**Command:**
```powershell
Get-ChildItem -Path k8s -Filter deployment-green.yml -Recurse | Select-Object FullName
```
**Expected Output:**
You should see 6 files listed, one in each of the service folders (`gateway`, `auth`, `cart`, `payment`, `inventory`, `consumer`).

## 2. Verify No "slot: blue" in Green Files
**Command:**
```powershell
Select-String -Path k8s/*/deployment-green.yml -Pattern "slot: blue"
```
**Expected Output:**
*(No output. If it returns anything, a file still has the wrong label.)*

## 3. Verify Exactly 12 `slot: green` Lines (Two per Green Deployment)
In Git Bash or WSL from the project root:
**Command:**
```bash
grep -r "slot: green" k8s/
```
**Expected Output:**
Exactly 12 lines across the six `deployment-green.yml` files (selector + pod template labels in each file).

## 4. Verify Local Scripts Exist
**Command:**
```powershell
Test-Path scripts/deploy-standby.sh, scripts/switch-traffic.sh, scripts/deploy-standby.ps1, scripts/switch-traffic.ps1
```
**Expected Output:**
Both paths should resolve to `True`. On Linux/macOS or Git Bash, `ls -la scripts/deploy-standby.sh scripts/switch-traffic.sh` should show execute permission after `chmod +x scripts/deploy-standby.sh scripts/switch-traffic.sh`.

**Command (old script name should not exist):**
```powershell
Test-Path scripts/deploy-green.sh
```
**Expected Output:**
```
False
```

## 5. Verify rename and slot logic (correctness checks)

Use these to confirm the refactor and file rename are consistent **before** or **after** you run a full deploy on Minikube.

### 5.1 — `switch-traffic.sh` points at `deploy-standby.sh`
**Command:**
```powershell
Select-String -Path scripts/switch-traffic.sh -Pattern "deploy-standby"
Select-String -Path scripts/switch-traffic.sh -Pattern "deploy-green.sh"
```
**Expected Output:**
The first command prints one or more lines (help text references `deploy-standby.sh`). The second prints **nothing** (no leftover `deploy-green.sh` strings).

### 5.2 — Standby script chooses the right manifest family
**Command:**
```powershell
Select-String -Path scripts/deploy-standby.sh -Pattern "deployment-green.yml"
Select-String -Path scripts/deploy-standby.sh -Pattern "deployment.yml"
```
**Expected Output:**
Both commands match lines inside `if [ "$INACTIVE" = "green" ]` / `else` branches (green path uses `deployment-green.yml`, blue path uses `deployment.yml`).

### 5.3 — Health checks target Deployments (not only Services)
**Command:**
```powershell
Select-String -Path scripts/health-check.sh -Pattern "deployment/"
Select-String -Path scripts/health-check.ps1 -Pattern "deployment/"
```
**Expected Output:**
Both scripts contain `deployment/` (port-forward goes to the workload for the requested slot).

### 5.4 — Shell syntax (Git Bash or WSL)
**Command:**
```bash
bash -n scripts/deploy-standby.sh && bash -n scripts/switch-traffic.sh && bash -n scripts/health-check.sh && echo "syntax OK"
```
**Expected Output:**
```
syntax OK
```
*(If `bash` is not on your PATH in PowerShell, run this block from Git Bash or WSL.)*

### 5.4b — PowerShell scripts parse check (no bash needed)
**Command:**
```powershell
$ErrorActionPreference = "Stop"
$null = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path scripts/deploy-standby.ps1), [ref]$null, [ref]$null)
$null = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path scripts/switch-traffic.ps1), [ref]$null, [ref]$null)
$null = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path scripts/health-check.ps1), [ref]$null, [ref]$null)
"parse OK"
```
**Expected Output:**
```
parse OK
```

### 5.5 — Cluster: inactive slot matches ConfigMap (after a successful `./scripts/deploy-standby.sh`)
**Command:**
```powershell
$active = kubectl get configmap active-slot -o jsonpath='{.data.slot}'
if ($active -eq "blue") { $inactive = "green" } elseif ($active -eq "green") { $inactive = "blue" } else { $inactive = "INVALID" }
Write-Host "active-slot=$active standby-slot=$inactive"
kubectl get deploy -l "slot=$inactive" --no-headers 2>$null | Measure-Object -Line
```
**Expected Output:**
- `active-slot` is `blue` or `green` (not `INVALID`).
- After standby deploy succeeded, **Lines** from `Measure-Object` should be **6** (six microservice deployments on the standby slot). If you have not run deploy yet, the count may be `0` — that is expected until you run `./scripts/deploy-standby.sh`.

### 5.6 — Health check on standby while Services still point at live slot (optional)
With Minikube running, **after** standby pods exist for the inactive slot but **before** switching traffic:
**Command:**
```powershell
$active = kubectl get configmap active-slot -o jsonpath='{.data.slot}'
if ($active -eq "blue") { $inactive = "green" } elseif ($active -eq "green") { $inactive = "blue" } else { throw "active-slot invalid: $active" }
Write-Host "active-slot=$active health-check slot=$inactive"
.\scripts\health-check.ps1 $inactive
```
**Expected Output:**
`RESULT: All health checks passed` when standby deployments for `$inactive` are healthy. This confirms `health-check.ps1` exercises the **Deployment** for that slot (via `kubectl port-forward deployment/...`), not only the pods behind the Service selector (which still points at `$active` until you run the switch script).

## 6. Prerequisites Before deploy-standby.sh
- Minikube is running (`minikube status` shows Running).
- ConfigMap `active-slot` exists and is `blue` or `green` (`kubectl get configmap active-slot -o jsonpath='{.data.slot}'`).
- The six microservice manifests exist for both slots: `k8s/*/deployment.yml` (blue) and `k8s/*/deployment-green.yml` (green).
- Pipeline 1 has finished for the commit you want to deploy, so images tagged with `git rev-parse HEAD` exist on Docker Hub.

## 7. Run deploy-standby (standby deploy)
**PowerShell (no installs):**
```powershell
.\scripts\deploy-standby.ps1
```

**Git Bash / WSL:**
```bash
./scripts/deploy-standby.sh
```
**Expected Output (summary):**
- Script prints the current **active** slot (from ConfigMap) and **inactive** slot (the other of `blue` / `green`).
- It applies `deployment-green.yml` for each service if deploying to green, or `deployment.yml` if deploying to blue; `kubectl wait` waits for pods with `slot=<inactive>`.
- `scripts/health-check.sh <inactive>` runs and ends with `RESULT: All health checks passed` (checks hit each **Deployment** for that slot, not only what Services route to).
- Final banner tells you to run `./scripts/switch-traffic.sh` when ready. **The ConfigMap value does not change** until you run the switch script.

## 8. Verify Both Blue and Green Pods After deploy-standby.sh
**Command:**
```powershell
kubectl get pods --show-labels | Select-String "slot="
```
**Expected Output:**
After a successful standby deploy you should see pods for **both** `slot=blue` and `slot=green` for the microservices (the live slot keeps existing pods; the inactive slot has the newly deployed set). Consumer follows the same slot labels.

## 9. Verify Active Slot Unchanged After deploy-standby.sh
**Command:**
```powershell
kubectl get configmap active-slot -o jsonpath='{.data.slot}'
```
**Expected Output:**
The same value as **before** you ran `./scripts/deploy-standby.sh` (e.g. `blue` on a first release cycle, or `green` if you had already switched earlier). Deploy does not move traffic.

## 10. Run switch-traffic (cutover)
**PowerShell (no installs):**
```powershell
.\scripts\switch-traffic.ps1
```

**Git Bash / WSL:**
```bash
./scripts/switch-traffic.sh
```
**Expected Output (summary):**
- At least 5 running pods in the inactive slot (this project has 6).
- Pre-switch health checks pass on the inactive slot.
- Services patched to that slot; ConfigMap `active-slot` updated to match the slot you switched **to**.
- Post-switch health checks pass; banner shows **SWITCH SUCCESSFUL**.

## 11. Verify Selector and Demo After Switch
**Command:**
```powershell
kubectl get configmap active-slot -o jsonpath='{.data.slot}'
kubectl describe service payment-service | Select-String -Pattern "Selector" -Context 0,5
```
**Expected Output:**
`active-slot` matches the slot that is now live. `payment-service` selector includes that `slot=` value (and `app=payment-service`). For `gateway-service`, the selector uses `app=api-gateway` (not the string `gateway-service`).

**Command:**
```powershell
minikube service gateway-service
```
**Expected Output:**
Browser opens; login, cart, and checkout work with traffic on the live slot.

## 12. Rollback / Refusal Test (Optional)
To prove the switch script refuses a broken standby: scale **the inactive slot’s** `inventory-service` deployment to zero replicas, run the switch script, and confirm it exits after pre-switch health checks **without** changing the ConfigMap. Examples:
- While live traffic is **blue** (standby is green): `kubectl scale deployment inventory-service-green --replicas=0` then restore with `kubectl scale deployment inventory-service-green --replicas=1`.
- While live traffic is **green** (standby is blue): `kubectl scale deployment inventory-service --replicas=0` then restore with `kubectl scale deployment inventory-service --replicas=1`.

To manually point traffic back at blue after a successful switch (e.g. for another test cycle), patch each service’s selector back to `slot=blue` and set the ConfigMap to `blue`. **Important:** for `gateway-service`, keep `app` as **`api-gateway`**:
```bash
kubectl patch service gateway-service -p '{"spec":{"selector":{"app":"api-gateway","slot":"blue"}}}'
kubectl patch service auth-service -p '{"spec":{"selector":{"app":"auth-service","slot":"blue"}}}'
kubectl patch service cart-service -p '{"spec":{"selector":{"app":"cart-service","slot":"blue"}}}'
kubectl patch service payment-service -p '{"spec":{"selector":{"app":"payment-service","slot":"blue"}}}'
kubectl patch service inventory-service -p '{"spec":{"selector":{"app":"inventory-service","slot":"blue"}}}'
kubectl patch configmap active-slot -p '{"data":{"slot":"blue"}}'
```

## 13. Verify Pipeline 1 Only (No Second Pipeline)
**Command:**
```powershell
Test-Path .github/workflows/deploy-green.yml
```
**Expected Output:**
```
False
```
*(That workflow is intentionally removed; deploy/switch are local scripts.)*

## 14. Verify Auto-Trigger Scope
Commit and push a harmless code change (for example a comment in a service).
**Expected Output:**
Pipeline 1 (Build and Push Microservices) runs and pushes images. There is no automated Pipeline 2; run `./scripts/deploy-standby.sh` yourself after the images you need are on Docker Hub.
