param(
    [switch]$Down
)

$ErrorActionPreference = "Stop"
$distro = "Debian"
$labDir = "/opt/phishingclub"
$taskName = "PhishingClubLabKeepalive"

# Deriva la ruta del repo dentro de WSL desde la ubicación del script.
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$drive = $repoRoot.Substring(0, 1).ToLower()
$repo = "/mnt/$drive" + (($repoRoot.Substring(2)) -replace "\\", "/")

function Invoke-Lab([string]$command) {
    wsl -d $distro -u root -- bash -lc $command
}

# Sin un cliente WSL activo, la VM se apaga por inactividad (~60 s) y los
# contenedores se reinician. Una tarea programada mantiene el cliente vivo,
# incluso cuando esta consola termina.
function Ensure-Keepalive {
    $existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if (-not $existing) {
        $action = New-ScheduledTaskAction -Execute "C:\Windows\System32\wsl.exe" `
            -Argument "-d $distro -u root -- sleep infinity"
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
            -Description "Mantiene viva la VM WSL del laboratorio Phishing Club" -Force | Out-Null
    }
    Start-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
}

function Stop-Keepalive {
    Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
}

if ($Down) {
    Invoke-Lab "cd $labDir && docker compose -p phishingclub -f docker-compose.wsl.yml down"
    Stop-Keepalive
    return
}

Ensure-Keepalive
Invoke-Lab "systemctl start docker" | Out-Null

$certOut = Invoke-Lab "bash $repo/local/scripts/wsl-lab-cert.sh"
$domain = ($certOut | Select-String -Pattern "^DOMAIN=").Line -replace "^DOMAIN=", ""
if (-not $domain) { throw "No se pudo determinar el dominio del laboratorio" }

Invoke-Lab "cd $labDir && docker compose -p phishingclub -f docker-compose.wsl.yml up -d" | Out-Null

$ip = $domain -replace "^lab\.", "" -replace "\.nip\.io$", ""
Write-Output "Admin:   https://${ip}:8000"
Write-Output "Phish:   https://${domain}"
Write-Output "Mailpit: http://${ip}:8025"
Write-Output "Estado:  wsl -d $distro -u root -- docker ps"
Write-Output "Keepalive: tarea programada $taskName (activa al iniciar sesión)"
