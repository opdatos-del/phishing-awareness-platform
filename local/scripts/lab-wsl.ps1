param(
    [switch]$Down
)

$ErrorActionPreference = "Stop"
$distro = "Debian"
$labDir = "/opt/phishingclub"

# Deriva la ruta del repo dentro de WSL desde la ubicación del script.
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$drive = $repoRoot.Substring(0, 1).ToLower()
$repo = "/mnt/$drive" + (($repoRoot.Substring(2)) -replace "\\", "/")

function Invoke-Lab([string]$command) {
    wsl -d $distro -u root -- bash -lc $command
}

if ($Down) {
    Invoke-Lab "cd $labDir && docker compose -p phishingclub -f docker-compose.wsl.yml down"
    return
}

Invoke-Lab "systemctl start docker" | Out-Null

$certOut = Invoke-Lab "bash $repo/local/scripts/wsl-lab-cert.sh"
$domain = ($certOut | Select-String -Pattern "^DOMAIN=").Line -replace "^DOMAIN=", ""
if (-not $domain) { throw "No se pudo determinar el dominio del laboratorio" }

Invoke-Lab "cd $labDir && docker compose -p phishingclub -f docker-compose.wsl.yml up -d" | Out-Null

$ip = $domain -replace "^lab\.", "" -replace "\.nip\.io$", ""
Write-Output "Admin:   https://${ip}:8000"
Write-Output "Phish:   https://${domain}"
Write-Output "Mailpit: http://${ip}:8025"
