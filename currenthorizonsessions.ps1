# show current sessions in horizon using REST API instead of old hv.helper
# generated mostly by Copilot, tweaked by robryan
# (c)2026, GPL3 licensed, no guarantees whatsoever, run at your own risk
# USAGE: run the script. prompts for the things, still need to modify to have everything passed from command-line and it will error if no sessions are active.


# Prompt for Horizon Connection Server
$server = Read-Host "Enter Horizon Connection Server (e.g., horizon.company.com)"
$baseUrl = "https://$server/rest"

# Prompt for credentials
$domain = Read-Host "Enter domain (e.g., COMPANY)"
$username = Read-Host "Enter Horizon admin username"
$password = Read-Host "Enter password" -AsSecureString
$plainPassword = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
)

# Prompt for output directory (defaults to current directory if blank)
$outputDir = Read-Host "Enter output directory (press Enter for current directory)"
if ([string]::IsNullOrWhiteSpace($outputDir)) {
    $outputDir = (Get-Location).Path
}

# Prepare login payload
$loginPayload = @{
    username = $username
    password = $plainPassword
    domain   = $domain
} | ConvertTo-Json

# Authenticate
Write-Host "Authenticating with Horizon REST API..."
$loginResponse = Invoke-RestMethod -Method Post -Uri "$baseUrl/login" -Body $loginPayload -ContentType "application/json"
$accessToken = $loginResponse.access_token

# Query inventory sessions
$headers = @{ Authorization = "Bearer $accessToken" }
Write-Host "Querying inventory sessions..."
$sessions = Invoke-RestMethod -Method Get -Uri "$baseUrl/inventory/v7/sessions" -Headers $headers

# Debugging: dump raw response and member list
$timestamp   = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$rawPath     = Join-Path $outputDir "HorizonRaw_$timestamp.json"
$membersPath = Join-Path $outputDir "HorizonMembers_$timestamp.txt"

$sessions | ConvertTo-Json -Depth 5 | Out-File $rawPath
$sessions | Get-Member | Out-File $membersPath

Write-Host "Raw JSON saved to: $rawPath"
Write-Host "Member list saved to: $membersPath"

# Parse and output to proper CSV with local time conversion + verified duration columns
$logPath = Join-Path $outputDir "HorizonSessions_$timestamp.csv"

$sessions | ForEach-Object {
    # Convert epoch ms to local DateTime safely
    $startLocal      = if ($_.start_time) { (Get-Date 1970-01-01).AddMilliseconds([double]$_.start_time).ToLocalTime() } else { $null }
    $disconnectLocal = if ($_.disconnected_time) { (Get-Date 1970-01-01).AddMilliseconds([double]$_.disconnected_time).ToLocalTime() } else { $null }

    # Duration conversions
    $lastMs      = if ($_.last_session_duration_ms) { [long]$_.last_session_duration_ms } else { $null }
    $lastSpan    = if ($lastMs -ne $null) { [TimeSpan]::FromMilliseconds($lastMs) } else { $null }
    $lastMinutes = if ($lastSpan) { [math]::Round($lastSpan.TotalMinutes, 2) } else { $null }
    $lastHms     = if ($lastSpan) { "{0:hh\:mm\:ss}" -f $lastSpan } else { $null }

    [PSCustomObject]@{
        Username              = $_.user_name
        PoolName              = $_.desktop_pool_or_farm_name
        MachineName           = $_.machine_or_rds_server_dns
        ClientName            = $_.client_data.name
        ClientType            = $_.client_data.type
        ClientVersion         = $_.client_data.version
        ClientIP              = $_.client_data.address
        SessionType           = $_.session_type
        SessionProtocol       = $_.session_protocol
        SessionState          = $_.session_state
        Location              = $_.security_gateway_data.location
        IdleDuration          = $_.idle_duration

        StartTimeLocal        = $startLocal
        DisconnectedTimeLocal = $disconnectLocal

        LastDurationMs        = $lastMs
        LastDurationHMS       = $lastHms
        LastDurationMinutes   = $lastMinutes

        AgentVersion          = $_.agent_version
    }
} | Export-Csv -Path $logPath -NoTypeInformation -Encoding UTF8

Write-Host "`nParsed session data saved to: $logPath"
