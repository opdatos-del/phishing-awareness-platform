param(
    [Parameter(Mandatory = $true)][string]$CampaignId,
    [string]$BaseUrl = "https://localhost:8000",
    [Parameter(Mandatory = $true)][string]$Username,
    [Parameter(Mandatory = $true)][string]$Password,
    [string]$OutFile
)

$ErrorActionPreference = "Stop"
$utf8 = New-Object System.Text.UTF8Encoding($false)

if (-not $OutFile) {
    $OutFile = Join-Path (Get-Location) ("campaign-report-" + $CampaignId.Substring(0, 8) + ".csv")
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("pc-report-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
$jar = Join-Path $tmp "cookies.txt"

function Invoke-Api([string]$path) {
    $raw = & curl.exe -k -sS -b $jar "$BaseUrl$path"
    if (-not $raw) { throw "Respuesta vacía de $path" }
    $obj = $raw | ConvertFrom-Json
    if (-not $obj.success) { throw "API $path : $($obj.error)" }
    return $obj.data
}

function Get-Paged([string]$path) {
    $all = New-Object System.Collections.Generic.List[object]
    $offset = 0
    $limit = 200
    while ($true) {
        $sep = if ($path.Contains("?")) { "&" } else { "?" }
        $data = Invoke-Api "$path${sep}limit=$limit&offset=$offset"
        $rows = @($data.rows)
        if ($rows.Count -eq 0) { break }
        foreach ($row in $rows) { $all.Add($row) }
        if (-not $data.hasNextPage) { break }
        $offset += $rows.Count
    }
    return $all
}

try {
    $loginBody = @{ username = $Username; password = $Password } | ConvertTo-Json -Compress
    $loginFile = Join-Path $tmp "login.json"
    [IO.File]::WriteAllText($loginFile, $loginBody, $utf8)
    $login = & curl.exe -k -sS -c $jar -X POST "$BaseUrl/api/v1/user/login" -H "Content-Type: application/json" --data-binary "@$loginFile"
    if ($login -notmatch '"success":\s*true') { throw "Login fallido: $login" }

    $campaign = Invoke-Api "/api/v1/campaign/$CampaignId"
    $types = Invoke-Api "/api/v1/campaign/event-types"
    $typeNames = @{}
    foreach ($t in $types) { $typeNames[$t.id] = $t.name }

    Write-Host "Campaña: $($campaign.name)"
    $recipients = Get-Paged "/api/v1/campaign/$CampaignId/recipients"
    $events = Get-Paged "/api/v1/campaign/$CampaignId/events"
    Write-Host "Destinatarios: $($recipients.Count) · Eventos: $($events.Count)"

    $byRecipient = @{}
    foreach ($e in $events) {
        if (-not $e.recipientID) { continue }
        $rid = [string]$e.recipientID
        if (-not $byRecipient.ContainsKey($rid)) {
            $byRecipient[$rid] = [ordered]@{
                Sent = $false; SentAt = ""; Read = $false; Clicked = $false; ClickedAt = "";
                ClickIP = ""; ClickUA = ""; Submitted = $false; SubmittedAt = "";
                Reported = $false; Training = $false
            }
        }
        $acc = $byRecipient[$rid]
        $name = $typeNames[[string]$e.eventID]
        $at = [string]$e.createdAt
        switch ($name) {
            "campaign_recipient_message_sent" { $acc.Sent = $true; if (-not $acc.SentAt) { $acc.SentAt = $at } }
            "campaign_recipient_message_read" { $acc.Read = $true }
            "campaign_recipient_page_visited" {
                $acc.Clicked = $true
                $acc.ClickedAt = $at
                $acc.ClickIP = [string]$e.ip
                $acc.ClickUA = [string]$e.userAgent
            }
            "campaign_recipient_before_page_visited" { $acc.Clicked = $true; $acc.ClickedAt = $at; $acc.ClickIP = [string]$e.ip; $acc.ClickUA = [string]$e.userAgent }
            "campaign_recipient_after_page_visited" { $acc.Clicked = $true; $acc.ClickedAt = $at; $acc.ClickIP = [string]$e.ip; $acc.ClickUA = [string]$e.userAgent }
            "campaign_recipient_submitted_data" { $acc.Submitted = $true; if (-not $acc.SubmittedAt) { $acc.SubmittedAt = $at } }
            "campaign_recipient_reported" { $acc.Reported = $true }
            "campaign_recipient_training_started" { $acc.Training = $true }
            "campaign_recipient_training_completed" { $acc.Training = $true }
        }
    }

    $rows = foreach ($r in $recipients) {
        $rec = $r.recipient
        $acc = $byRecipient[[string]$r.recipientID]
        if (-not $acc) { $acc = [ordered]@{ Sent = $false; SentAt = ""; Read = $false; Clicked = $false; ClickedAt = ""; ClickIP = ""; ClickUA = ""; Submitted = $false; SubmittedAt = ""; Reported = $false; Training = $false } }
        [pscustomobject]@{
            Email         = $rec.email
            FirstName     = $rec.firstName
            LastName      = $rec.lastName
            Department    = $rec.department
            Sent          = $acc.Sent
            SentAt        = $acc.SentAt
            Read          = $acc.Read
            Clicked       = $acc.Clicked
            ClickedAt     = $acc.ClickedAt
            ClickIP       = $acc.ClickIP
            ClickUserAgent= $acc.ClickUA
            Submitted     = $acc.Submitted
            SubmittedAt   = $acc.SubmittedAt
            Reported      = $acc.Reported
            Trained       = $acc.Training
            NotableEvent  = $r.notableEventName
        }
    }

    $rows | Sort-Object Email | Export-Csv -Path $OutFile -NoTypeInformation -Encoding UTF8

    $total = @($rows).Count
    $clicked = @($rows | Where-Object Clicked).Count
    $submitted = @($rows | Where-Object Submitted).Count
    $reported = @($rows | Where-Object Reported).Count
    Write-Host ""
    Write-Host "Reporte: $OutFile"
    Write-Host ("Total: {0} · Clic: {1} ({2:N1}%) · Formulario: {3} ({4:N1}%) · Reportado: {5} ({6:N1}%)" -f `
        $total, $clicked, (100 * $clicked / [Math]::Max(1, $total)), `
        $submitted, (100 * $submitted / [Math]::Max(1, $total)), `
        $reported, (100 * $reported / [Math]::Max(1, $total)))
    Write-Host ""
    Write-Host "Caídos (enviaron formulario):"
    $rows | Where-Object Submitted | Sort-Object Email | ForEach-Object {
        Write-Host ("  {0} {1} <{2}>  {3}" -f $_.FirstName, $_.LastName, $_.Email, $_.SubmittedAt)
    }
}
finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
