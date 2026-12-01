param(
    [switch]$Fix
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$compose = Join-Path $repoRoot "docker-compose.lab.yml"
$domain = "lab.127.0.0.1.nip.io"
$certDir = Join-Path $repoRoot "data/certs/own-managed/$domain"
$failures = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

function Test-Url([string]$url, [int]$expected) {
    $code = (& curl.exe -k -sS -o NUL -w "%{http_code}" --max-time 10 $url 2>$null)
    if ($code -eq "$expected") {
        Write-Host "  ok   $url -> $code"
        return $true
    }
    Write-Host "  FAIL $url -> $code (esperado $expected)"
    return $false
}

function ConvertTo-WslPath([string]$windowsPath) {
    $drive = $windowsPath.Substring(0, 1).ToLower()
    $rest = $windowsPath.Substring(2) -replace "\\", "/"
    return "/mnt/$drive$rest"
}

Write-Host "== Servicios =="
$zebra = Get-Service "ppme-service" -ErrorAction SilentlyContinue
if ($zebra -and $zebra.Status -eq "Running") {
    Write-Host "  FAIL Zebra ppme-service está corriendo y ocupa el 443"
    $failures.Add("Zebra running")
} else {
    Write-Host "  ok   Zebra detenido (443 libre)"
}

$services = @("phishingclub", "lab-mailpit")
$needStart = $false
foreach ($name in $services) {
    $status = (& docker inspect --format "{{.State.Status}}" $name 2>$null)
    if ($status -eq "running") {
        Write-Host "  ok   $name running"
    } else {
        Write-Host "  FAIL ${name}: $status"
        $failures.Add("$name not running")
        $needStart = $true
    }
}

if ($needStart -and $Fix) {
    Write-Host "  fix  levantando compose..."
    & docker compose -p phishingclub -f $compose up -d | Out-Null
    Start-Sleep -Seconds 5
}

Write-Host "== HTTP =="
if (-not (Test-Url "https://localhost:8000/" 200)) { $failures.Add("admin http") }
if (-not (Test-Url "https://$domain/" 404)) { $failures.Add("phishing http") }
if (-not (Test-Url "http://localhost:8025/" 200)) { $failures.Add("mailpit http") }

Write-Host "== Certificado =="
$certPath = Join-Path $certDir "cert.pem"
$keyPath = Join-Path $certDir "cert.key"
if (-not (Test-Path $certPath) -or -not (Test-Path $keyPath)) {
    Write-Host "  FAIL falta cert.pem o cert.key en $certDir"
    $failures.Add("cert missing")
} else {
    $wslCert = ConvertTo-WslPath $certPath
    $notAfter = (& wsl -d Debian -u root -- openssl x509 -enddate -noout -in $wslCert 2>$null) -join ""
    & wsl -d Debian -u root -- openssl x509 -checkend 604800 -noout -in $wslCert 2>$null | Out-Null
    $validWeek = ($LASTEXITCODE -eq 0)
    if ($notAfter -match "notAfter=(.+)") {
        if ($validWeek) {
            Write-Host "  ok   certificado válido más de 7 días ($($Matches[1].Trim()))"
        } else {
            Write-Host "  WARN certificado expira en menos de 7 días ($($Matches[1].Trim()))"
            $warnings.Add("cert expires soon")
        }
    } else {
        $age = [int]((Get-Date) - (Get-Item $certPath).LastWriteTime).TotalDays
        Write-Host "  WARN no se pudo leer la expiración; generado hace $age días (vida 30)"
        $warnings.Add("cert expiry unknown")
    }
}

Write-Host "== Base de datos =="
$parent = Join-Path $env:TEMP ("pc-lab-db-" + [guid]::NewGuid().ToString("N"))
try {
    New-Item -ItemType Directory -Path $parent | Out-Null
    & docker cp phishingclub:/app/data $parent 2>$null | Out-Null
    $dbFile = Join-Path $parent "data/db.sqlite3"
    if (-not (Test-Path $dbFile)) { throw "no se pudo copiar la base del contenedor" }
    $py = @'
import sqlite3
import sys

db = sqlite3.connect(sys.argv[1])
for table in ("pages", "recipients", "campaign_templates", "campaigns"):
    print(f"{table}={db.execute(f'select count(*) from {table}').fetchone()[0]}")
'@
    $lines = $py | python - $dbFile
    foreach ($line in $lines) {
        $parts = $line -split "="
        Write-Host ("  {0,-20} {1}" -f $parts[0], $parts[1])
    }
} catch {
    Write-Host "  FAIL no se pudo leer la base: $($_.Exception.Message)"
    $failures.Add("db read")
} finally {
    Remove-Item $parent -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "== Resultado =="
if ($failures.Count -eq 0) {
    Write-Host "  OK laboratorio operativo"
} else {
    Write-Host ("  FALLOS: " + ($failures -join ", "))
}
foreach ($w in $warnings) { Write-Host "  aviso: $w" }

if ($failures.Count -gt 0) { exit 1 }
