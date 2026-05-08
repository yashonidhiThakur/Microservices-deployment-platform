param()

$ErrorActionPreference = 'Stop'

Write-Host '======================================='
Write-Host ' Switch Traffic — Blue-Green Deployment'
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

function Get-AppLabelForService([string]$serviceName) {
    if ($serviceName -eq 'gateway-service') { return 'api-gateway' }
    return $serviceName
}

function Get-DeploymentNameForSlot([string]$base, [string]$slot) {
    if ($slot -eq 'green') { return ($base + '-green') }
    return $base
}

function Delete-MicroDeploymentsForSlot([string]$slot) {
    $bases = @('api-gateway', 'auth-service', 'cart-service', 'payment-service', 'inventory-service', 'inventory-consumer')
    foreach ($base in $bases) {
        $name = Get-DeploymentNameForSlot $base $slot
        & kubectl delete deployment $name --ignore-not-found=true | Out-Null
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

Write-Host ('Currently live: ' + $active)
Write-Host ('Switching to: ' + $inactive)
Write-Host ''

Write-Host ('Verifying ' + $inactive + ' slot is deployed and running...')
$count = 0
try {
    $count = (& kubectl get pods -l ('slot=' + $inactive) --field-selector=status.phase=Running --no-headers 2>$null | Measure-Object -Line).Lines
} catch {
    $count = 0
}

Write-Host ('Found ' + $count + ' running pods in ' + $inactive + ' slot.')
if ($count -lt 5) {
    Write-Host ''
    Write-Host ('ERROR: Not enough pods running in ' + $inactive + ' slot (found ' + $count + ', need at least 5).')
    Write-Host 'Run .\scripts\deploy-standby.ps1 first (deploys to the inactive slot), then retry.'
    exit 1
}

Write-Host 'Pod count verified.'
Write-Host ''

Write-Host ('Running pre-switch health checks on ' + $inactive + ' slot...')
Write-Host ''
& powershell -ExecutionPolicy Bypass -File '.\scripts\health-check.ps1' $inactive
if ($LASTEXITCODE -ne 0) {
    Write-Host ''
    Write-Host ('ERROR: Pre-switch health checks failed on ' + $inactive + '.')
    Write-Host 'Do not switch. Fix the issue and run .\scripts\deploy-standby.ps1 again.'
    exit 1
}

Write-Host ''
Write-Host 'Health checks passed. Proceeding with traffic switch...'
Write-Host ''

$services = @('gateway-service', 'auth-service', 'cart-service', 'payment-service', 'inventory-service')

Write-Host 'Patching service selectors...'
foreach ($svc in $services) {
    $appLabel = Get-AppLabelForService $svc
    Write-Host ('  Patching ' + $svc + ' -> slot=' + $inactive + ' (app=' + $appLabel + ')...')
    $patch = (@{ spec = @{ selector = @{ app = $appLabel; slot = $inactive } } } | ConvertTo-Json -Compress)
    & kubectl patch service $svc -p $patch | Out-Null
}

Write-Host ''
Write-Host ('Updating active-slot ConfigMap to ' + $inactive + '...')
$cmPatch = (@{ data = @{ slot = $inactive } } | ConvertTo-Json -Compress)
& kubectl patch configmap active-slot -p $cmPatch | Out-Null

Write-Host ''
Write-Host ('Traffic switched to ' + $inactive + '. Waiting 30 seconds before post-switch check...')
Start-Sleep -Seconds 30

Write-Host ''
Write-Host ('Running post-switch health checks on now-live ' + $inactive + ' slot...')
Write-Host ''
& powershell -ExecutionPolicy Bypass -File '.\scripts\health-check.ps1' $inactive

if ($LASTEXITCODE -eq 0) {
    Write-Host ''
    Write-Host '======================================='
    Write-Host ' SWITCH SUCCESSFUL'
    Write-Host (' Live traffic is now on: ' + $inactive)
    Write-Host (' Previous slot (' + $active + ') kept warm')
    Write-Host ' for instant rollback if needed'
    Write-Host '======================================='
    exit 0
}

Write-Host ''
Write-Host '======================================='
Write-Host ' POST-SWITCH HEALTH CHECK FAILED'
Write-Host (' ROLLING BACK TO ' + $active + '...')
Write-Host '======================================='
Write-Host ''

foreach ($svc in $services) {
    $appLabel = Get-AppLabelForService $svc
    Write-Host ('  Rolling back ' + $svc + ' -> slot=' + $active + ' (app=' + $appLabel + ')...')
    $patch = (@{ spec = @{ selector = @{ app = $appLabel; slot = $active } } } | ConvertTo-Json -Compress)
    & kubectl patch service $svc -p $patch | Out-Null
}

$cmPatch = (@{ data = @{ slot = $active } } | ConvertTo-Json -Compress)
& kubectl patch configmap active-slot -p $cmPatch | Out-Null

Write-Host ''
Write-Host ('Tearing down broken ' + $inactive + ' deployments...')
Delete-MicroDeploymentsForSlot $inactive

Write-Host ''
Write-Host '======================================='
Write-Host ' ROLLBACK COMPLETE'
Write-Host (' Live traffic restored to: ' + $active)
Write-Host ' Check kubectl logs for the failing service'
Write-Host '======================================='
exit 1

