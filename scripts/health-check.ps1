param(
    [string]$Slot
)

if (-not $Slot) {
    Write-Host "ERROR: You must pass a slot argument: blue or green"
    Write-Host "Usage: .\scripts\health-check.ps1 blue"
    exit 1
}

if ($Slot -ne "blue" -and $Slot -ne "green") {
    Write-Host "ERROR: Slot must be blue or green (got: $Slot)"
    exit 1
}

function Get-DeploymentRef {
    param([string]$ServiceName, [string]$SlotName)
    $base = switch ($ServiceName) {
        "gateway-service" { "api-gateway" }
        default { $ServiceName }
    }
    if ($SlotName -eq "green") {
        return "deployment/$base-green"
    }
    return "deployment/$base"
}

$services = @(
    "auth-service:8003",
    "cart-service:8004",
    "payment-service:8005",
    "inventory-service:8002",
    "gateway-service:8000"
)

Write-Host "======================================="
Write-Host "Running health checks for slot: $Slot"
Write-Host "======================================="

$failed = 0

foreach ($service in $services) {
    $parts = $service -split ":"
    $name = $parts[0]
    $port = $parts[1]

    $portSuffix = $port.Substring($port.Length - 3)
    $localPort = "9$portSuffix"
    $target = Get-DeploymentRef -ServiceName $name -SlotName $Slot

    Write-Host "`nChecking $name (forwarding localhost:$localPort -> ${target}:$port)..."

    $process = Start-Process -FilePath "kubectl" -ArgumentList @(
        "port-forward", $target, "${localPort}:${port}", "--pod-running-timeout=30s"
    ) -PassThru -WindowStyle Hidden

    Start-Sleep -Seconds 3

    $response = "000"
    try {
        $result = curl.exe -s -o NUL -w "%{http_code}" --max-time 5 "http://localhost:$localPort/health"
        if ($result) {
            $response = $result.Trim()
        }
    } catch {
        $response = "000"
    }

    if ($null -ne $process) {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }

    if ($response -eq "200") {
        Write-Host "  v $name is healthy (HTTP 200)" -ForegroundColor Green
    } else {
        Write-Host "  x $name FAILED (HTTP $response)" -ForegroundColor Red
        $failed = 1
    }
}

Write-Host "`n======================================="
if ($failed -eq 1) {
    Write-Host "RESULT: Health checks FAILED" -ForegroundColor Red
    Write-Host "======================================="
    exit 1
} else {
    Write-Host "RESULT: All health checks passed" -ForegroundColor Green
    Write-Host "======================================="
    exit 0
}
