param(
    [switch]$Down
)

$ErrorActionPreference = "Stop"
$distro = "Debian"
$domain = "lab.127.0.0.1.nip.io"
$service = "ppme-service"

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$drive = $repoRoot.Substring(0, 1).ToLower()
$repoWsl = "/mnt/$drive" + (($repoRoot.Substring(2)) -replace "\\", "/")
$certDir = Join-Path $repoRoot "data/certs/own-managed/$domain"

function Invoke-Wsl([string]$command) {
    wsl -d $distro -u root -- bash -lc $command
}

if ($Down) {
    docker compose -p phishingclub -f docker-compose.lab.yml down
    if ((Get-Service $service -ErrorAction SilentlyContinue).Status -ne "Running") {
        Start-Process powershell -Verb RunAs -ArgumentList `
            "-NoProfile", "-Command", "Start-Service $service" -Wait
    }
    return
}

# El puerto 443 lo ocupa Zebra Printer Profile Manager; se detiene mientras
# dure el laboratorio y se restaura con -Down.
if ((Get-Service $service).Status -eq "Running") {
    Start-Process powershell -Verb RunAs -ArgumentList `
        "-NoProfile", "-Command", "Stop-Service $service -Force" -Wait
    Start-Sleep -Seconds 2
}

$certGenerated = $false
if (-not (Test-Path (Join-Path $certDir "cert.pem"))) {
    $certDirWsl = $repoWsl + "/data/certs/own-managed/" + $domain
    Invoke-Wsl "bash $repoWsl/local/scripts/make-cert.sh $domain $certDirWsl" | Out-Null
    $certGenerated = $true
}

docker compose -p phishingclub -f docker-compose.lab.yml up -d | Out-Null
if ($certGenerated) {
    # la app cachea certificados al arrancar
    docker compose -p phishingclub -f docker-compose.lab.yml restart phishingclub | Out-Null
    Start-Sleep -Seconds 4
}

Write-Output "Admin:   https://localhost:8000"
Write-Output "Phish:   https://$domain"
Write-Output "Mailpit: http://localhost:8025"
Write-Output "Zebra:   $((Get-Service $service).Status)"
