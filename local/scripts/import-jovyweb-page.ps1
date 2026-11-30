param(
    [string]$BaseUrl = "https://localhost:8000",
    [Parameter(Mandatory = $true)][string]$Username,
    [Parameter(Mandatory = $true)][string]$Password,
    [string]$Name = "Jovyweb - Nueva contraseña",
    [string]$PageFile = "pages/jovyweb-nueva-contrasena.html"
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$pagePath = Join-Path $root $PageFile
if (-not (Test-Path $pagePath)) {
    throw "No existe la plantilla: $pagePath"
}

$utf8 = New-Object System.Text.UTF8Encoding($false)

# La plantilla referencia __ASSET_LOGIN_BACKGROUND__ y __ASSET_MASCOT__.
# Phishing Club sirve páginas como contenido HTML único, así que las imágenes
# se incrustan como data URI antes de crear la página.
$html = [IO.File]::ReadAllText($pagePath, [Text.Encoding]::UTF8)
$assets = @{
    "__ASSET_LOGIN_BACKGROUND__" = Join-Path $root "pages/assets/login-background.webp"
    "__ASSET_MASCOT__"           = Join-Path $root "pages/assets/nino-jovy.webp"
}
foreach ($key in $assets.Keys) {
    $assetPath = $assets[$key]
    if (-not (Test-Path $assetPath)) { throw "No existe el asset: $assetPath" }
    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($assetPath))
    $html = $html.Replace($key, "data:image/webp;base64,$b64")
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("phishingclub-import-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null

try {
    $cookieJar = Join-Path $tmp "cookies.txt"
    $loginFile = Join-Path $tmp "login.json"
    $pageFileJson = Join-Path $tmp "page.json"

    [IO.File]::WriteAllText(
        $loginFile,
        (@{ username = $Username; password = $Password } | ConvertTo-Json),
        $utf8
    )
    [IO.File]::WriteAllText(
        $pageFileJson,
        (@{ name = $Name; content = $html } | ConvertTo-Json -Depth 3),
        $utf8
    )

    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curl) { throw "curl.exe no está disponible" }

    $login = & curl.exe -k -sS -c $cookieJar -X POST "$BaseUrl/api/v1/user/login" `
        -H "Content-Type: application/json" --data-binary "@$loginFile"
    if ($login -notmatch '"success":\s*true') {
        throw "Login fallido: $login"
    }

    $created = & curl.exe -k -sS -b $cookieJar -X POST "$BaseUrl/api/v1/page" `
        -H "Content-Type: application/json" --data-binary "@$pageFileJson"
    if ($created -notmatch '"success":\s*true') {
        throw "No se pudo crear la página: $created"
    }

    Write-Output "Página creada: $Name"
    Write-Output $created
}
finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
