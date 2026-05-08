param()

$ErrorActionPreference = 'Stop'

Write-Host '======================================='
Write-Host ' Deploy Standby — Blue-Green Deployment '
Write-Host '======================================='
Write-Host ''

function Get-ActiveSlot {
    $slot = (& kubectl get configmap active-slot -o 'jsonpath={.data.slot}') 2>$null
    return ($slot | Out-String).Trim()
}

function Get-InactiveSlot([string]$active) {
    if ($active -eq 'blue') { return 'green' }
    if ($active -eq 'green') { return 'blue' }
    return ''
}

function Get-DeploymentNameForSlot([string]$base, [string]$slot) {
    if ($slot -eq 'green') { return ($base + '-green') }
    return $base
}

function Apply-ManifestWithTag([string]$manifestPath, [string]$tag) {
    if (-not (Test-Path $manifestPath)) {
        throw ('Manifest not found: ' + $manifestPath)
    }

    $raw = Get-Content -Path $manifestPath -Raw
    $patched = $raw -replace ':latest', (':' + $tag)
    $patched | & kubectl apply -f -

    if ($LASTEXITCODE -ne 0) {
        throw ('kubectl apply failed for ' + $manifestPath)
    }
}

$active = Get-ActiveSlot
if (-not $active) {
    Write-Host 'ERROR: Cannot read active-slot ConfigMap.'
    Write-Host 'Is Minikube running? Run: minikube status'
    exit 1
}

$inactive = Get-InactiveSlot $active
if (-not $inactive) {
    Write-Host ('ERROR: active-slot ConfigMap must be blue or green (got: ' + $active + ')')
    exit 1
}

Write-Host ('Current active slot (live traffic): ' + $active)
Write-Host ('Deploying to inactive slot: ' + $inactive)
Write-Host ''

$imageTag = (& git rev-parse HEAD) 2>$null
$imageTag = ($imageTag | Out-String).Trim()
if (-not $imageTag) {
    Write-Host 'ERROR: Cannot read git commit SHA (git rev-parse HEAD failed).'
    exit 1
}

Write-Host ('Image tag to deploy: ' + $imageTag)
Write-Host ''

$microBases = @('api-gateway', 'auth-service', 'cart-service', 'payment-service', 'inventory-service', 'inventory-consumer')
$dirs = @('gateway', 'auth', 'cart', 'payment', 'inventory', 'consumer')

Write-Host ('Cleaning up previous ' + $inactive + ' slot deployments...')
foreach ($base in $microBases) {
    $name = Get-DeploymentNameForSlot $base $inactive
    & kubectl delete deployment $name --ignore-not-found=true 2>$null | Out-Null
}

Start-Sleep -Seconds 5

Write-Host ('Deploying all services to ' + $inactive + ' slot...')
Write-Host ''

$deployFailed = $false
foreach ($dir in $dirs) {
    if ($inactive -eq 'green') {
        $manifest = ('k8s/' + $dir + '/deployment-green.yml')
    } else {
        $manifest = ('k8s/' + $dir + '/deployment.yml')
    }

    Write-Host ('  Applying ' + $manifest + '...')

    try {
        Apply-ManifestWithTag -manifestPath $manifest -tag $imageTag
        Write-Host ('  OK   ' + $dir + ' -> ' + $inactive + ' applied')
    }
    catch {
        Write-Host ('  FAIL ' + $dir + ' -> ' + $inactive + ' FAILED to apply')
        Write-Host ('    ' + $_.Exception.Message)
        $deployFailed = $true
    }
}

if ($deployFailed) {
    Write-Host ''
    Write-Host 'ERROR: One or more deployments failed to apply.'
    Write-Host 'Check the errors above and fix before retrying.'
    exit 1
}

Write-Host ''
Write-Host ('Waiting for all ' + $inactive + ' pods to reach Running state (timeout: 3 minutes)...')
& kubectl wait --for=condition=ready pod -l ('slot=' + $inactive) --timeout=180s | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host ''
    Write-Host 'ERROR: Pods did not become ready in time.'
    Write-Host ('Check pod status: kubectl get pods -l slot=' + $inactive)
    Write-Host ('Check pod logs: kubectl logs -l slot=' + $inactive)
    Write-Host ('Tearing down ' + $inactive + ' slot...')
    foreach ($base in $microBases) {
        $name = Get-DeploymentNameForSlot $base $inactive
        & kubectl delete deployment $name --ignore-not-found=true | Out-Null
    }
    exit 1
}

Write-Host ('All ' + $inactive + ' pods are ready.')
Write-Host ''

Write-Host ('Running health checks against ' + $inactive + ' slot...')
Write-Host ''

& powershell -ExecutionPolicy Bypass -File '.\scripts\health-check.ps1' $inactive
if ($LASTEXITCODE -eq 0) {
    Write-Host ''
    Write-Host '======================================='
    Write-Host ' SUCCESS'
    Write-Host (' Slot ''' + $inactive + ''' is healthy and waiting')
    Write-Host (' Live traffic is still on: ' + $active)
    Write-Host ''
    Write-Host ' When you are ready to switch, run:'
    Write-Host ' .\scripts\switch-traffic.ps1'
    Write-Host '======================================='
    exit 0
}

Write-Host ''
Write-Host '======================================='
Write-Host ' HEALTH CHECKS FAILED'
Write-Host (' Tearing down ' + $inactive + ' slot...')
Write-Host '======================================='
foreach ($base in $microBases) {
    $name = Get-DeploymentNameForSlot $base $inactive
    & kubectl delete deployment $name --ignore-not-found=true | Out-Null
}
Write-Host ($active + ' is still live. No user impact.')
exit 1

function Get-InactiveSlot([string]$active) {
    if ($active -eq "blue") { return "green" }
    if ($active -eq "green") { return "blue" }
    return ""
}

function Get-DeploymentNameForSlot([string]$base, [string]$slot) {
    if ($slot -eq "green") { return "$base-green" }
    return $base
}

function Apply-ManifestWithTag([string]$manifestPath, [string]$tag) {
    if (-not (Test-Path $manifestPath)) {
        throw "Manifest not found: $manifestPath"
    }
    $raw = Get-Content -Path $manifestPath -Raw
    $patched = $raw -replace ":latest", (":$tag")
    $patched | & kubectl apply -f -
    if ($LASTEXITCODE -ne 0) {
        throw "kubectl apply failed for $manifestPath"
    }
}

$active = Get-ActiveSlot
if (-not $active) {
    Write-Host "ERROR: Cannot read active-slot ConfigMap."
    Write-Host "Is Minikube running? Run: minikube status"
    exit 1
}

$inactive = Get-InactiveSlot $active
if (-not $inactive) {
    Write-Host "ERROR: active-slot ConfigMap must be blue or green (got: $active)"
    exit 1
}

Write-Host "Current active slot (live traffic): $active"
Write-Host "Deploying to inactive slot: $inactive"
Write-Host ""

$imageTag = (& git rev-parse HEAD) 2>$null
$imageTag = ($imageTag | Out-String).Trim()
if (-not $imageTag) {
    Write-Host "ERROR: Cannot read git commit SHA (git rev-parse HEAD failed)."
    exit 1
}

Write-Host "Image tag to deploy: $imageTag"
Write-Host ""

$microBases = @("api-gateway", "auth-service", "cart-service", "payment-service", "inventory-service", "inventory-consumer")
$dirs = @("gateway", "auth", "cart", "payment", "inventory", "consumer")

Write-Host "Cleaning up previous $inactive slot deployments..."
foreach ($base in $microBases) {
    $name = Get-DeploymentNameForSlot $base $inactive
    & kubectl delete deployment $name --ignore-not-found=true 2>$null | Out-Null
}

Start-Sleep -Seconds 5

Write-Host "Deploying all services to $inactive slot..."
Write-Host ""

$deployFailed = $false
foreach ($dir in $dirs) {
    if ($inactive -eq "green") {
        $manifest = "k8s/$dir/deployment-green.yml"
    } else {
        $manifest = "k8s/$dir/deployment.yml"
    }

    Write-Host "  Applying $manifest..."

    try {
        Apply-ManifestWithTag -manifestPath $manifest -tag $imageTag
        Write-Host "  OK  $dir -> $inactive applied"
    }
    catch {
        Write-Host "  FAIL $dir -> $inactive FAILED to apply"
        Write-Host ("    " + $_.Exception.Message)
        $deployFailed = $true
    }
}

if ($deployFailed) {
    Write-Host ""
    Write-Host "ERROR: One or more deployments failed to apply."
    Write-Host "Check the errors above and fix before retrying."
    exit 1
}

Write-Host ""
Write-Host "Waiting for all $inactive pods to reach Running state (timeout: 3 minutes)..."
& kubectl wait --for=condition=ready pod -l "slot=$inactive" --timeout=180s | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "ERROR: Pods did not become ready in time."
    Write-Host "Check pod status: kubectl get pods -l slot=$inactive"
    Write-Host "Check pod logs: kubectl logs -l slot=$inactive"
    Write-Host "Tearing down $inactive slot..."
    foreach ($base in $microBases) {
        $name = Get-DeploymentNameForSlot $base $inactive
        & kubectl delete deployment $name --ignore-not-found=true | Out-Null
    }
    exit 1
}

Write-Host "All $inactive pods are ready."
Write-Host ""

Write-Host "Running health checks against $inactive slot..."
Write-Host ""

& powershell -ExecutionPolicy Bypass -File '.\scripts\health-check.ps1' $inactive
if ($LASTEXITCODE -eq 0) {
    Write-Host ''
    Write-Host '======================================='
    Write-Host ' SUCCESS'
    Write-Host (" Slot '" + $inactive + "' is healthy and waiting")
    Write-Host (" Live traffic is still on: " + $active)
    Write-Host ''
    Write-Host ' When you are ready to switch, run:'
    Write-Host ' .\scripts\switch-traffic.ps1'
    Write-Host '======================================='
    exit 0
}

Write-Host ''
Write-Host '======================================='
Write-Host ' HEALTH CHECKS FAILED'
Write-Host (" Tearing down " + $inactive + " slot...")
Write-Host '======================================='
foreach ($base in $microBases) {
    $name = Get-DeploymentNameForSlot $base $inactive
    & kubectl delete deployment $name --ignore-not-found=true | Out-Null
}
Write-Host ($active + ' is still live. No user impact.')
exit 1

