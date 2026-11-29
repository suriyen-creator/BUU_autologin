# buu_autologin.ps1 - Standalone Burapha University captive portal auto-login (https://authen.buu.ac.th:1003/)
# Portable: copy this folder to any Windows PC and run 1_SETUP_autologin.cmd.
#   -Setup   : prompt once for BUU username/password (DPAPI encrypted in portal_cred.xml) + register background task
#   -Interactive : show console status when checking/logging in once
#   -Loop    : keep checking every 60s in this process
#   -Remove  : remove saved credentials and scheduled task
param([switch]$Setup, [switch]$Interactive, [switch]$Loop, [switch]$Remove)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$CredFile   = Join-Path $PSScriptRoot "portal_cred.xml"
$BadFlag    = Join-Path $PSScriptRoot "portal_bad_cred.flag"
$LogFile    = Join-Path $PSScriptRoot "portal_autologin.log"
$TaskName   = "BUU-Portal-AutoLogin"
$PortalBase = "https://authen.buu.ac.th:1003"

function Write-Ok([string]$m)    { Write-Host "  [OK]   $m" -ForegroundColor Green }
function Write-Warn2([string]$m) { Write-Host "  [WARN] $m" -ForegroundColor Yellow }
function Write-Bad([string]$m)   { Write-Host "  [FAIL] $m" -ForegroundColor Red }

function Write-PortalLog([string]$msg) {
    try {
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 131072) {
            Remove-Item $LogFile -Force -ErrorAction SilentlyContinue
        }
        "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg | Out-File -Append -Encoding utf8 $LogFile
    } catch { }
}

if ($Remove) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item $CredFile, $BadFlag -Force -ErrorAction SilentlyContinue
    Write-Ok "Removed saved credentials and scheduled task '$TaskName'."
    return
}

if ($Setup) {
    Write-Host ""
    Write-Host "=== BUU Portal Auto-Login Setup ($PortalBase) ===" -ForegroundColor Cyan
    Write-Host "  Password is encrypted with Windows DPAPI for '$env:USERNAME' on this PC only."
    $user = (Read-Host "  BUU Username").Trim()
    if (-not $user) { Write-Bad "Username cannot be empty."; return }
    $secPass = Read-Host "  BUU Password" -AsSecureString
    $cred = New-Object System.Management.Automation.PSCredential($user, $secPass)
    $cred | Export-Clixml -Path $CredFile
    Remove-Item $BadFlag -Force -ErrorAction SilentlyContinue
    Write-Ok "Saved encrypted credentials -> $CredFile"

    try {
        $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument ("-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"{0}`"" -f $PSCommandPath)
        $tLogon = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
        $tLoop  = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5)
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
        $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited

        $registeredWithNetEvent = $false
        try {
            $tClass = Get-CimClass -ClassName MSFT_TaskEventTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
            $tNet = New-CimInstance -CimClass $tClass -ClientOnly
            $tNet.Enabled = $true
            $tNet.Delay = "PT3S"
            $tNet.Subscription = '<QueryList><Query Id="0" Path="Microsoft-Windows-NetworkProfile/Operational"><Select Path="Microsoft-Windows-NetworkProfile/Operational">*[System[(EventID=10000)]]</Select></Query></QueryList>'
            Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($tLogon, $tLoop, $tNet) -Settings $settings -Principal $principal -Force | Out-Null
            $registeredWithNetEvent = $true
        } catch {
            Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($tLogon, $tLoop) -Settings $settings -Principal $principal -Force | Out-Null
        }

        if ($registeredWithNetEvent) {
            Write-Ok "Scheduled task '$TaskName' registered (runs silently at logon, on network connect, + every 5 min)"
        } else {
            Write-Ok "Scheduled task '$TaskName' registered (runs silently at logon + every 5 min; network-connect event trigger unavailable)"
        }
    } catch {
        Write-Warn2 "Could not register scheduled task: $($_.Exception.Message)"
        Write-Host "  You can still run 2_LOGIN_now.cmd anytime."
    }
    $Interactive = $true
}

if (-not (Test-Path $CredFile)) {
    if ($Interactive) { Write-Warn2 "No saved credentials found. Run 1_SETUP_autologin.cmd first." }
    return
}

function Test-InternetOnline {
    try {
        $req = [System.Net.HttpWebRequest]::Create("http://www.msftconnecttest.com/connecttest.txt")
        $req.Proxy = $null
        $req.Timeout = 5000
        $req.AllowAutoRedirect = $false
        $resp = $req.GetResponse()
        try {
            $body = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd().Trim()
            if ([int]$resp.StatusCode -eq 200 -and $body -eq "Microsoft Connect Test") {
                return @{ Online = $true; Redirect = "" }
            }
            $loc = $resp.Headers["Location"]
            if (-not $loc -and $body -match "https?://authen\.buu\.ac\.th[^\s'""<>]+") { $loc = $Matches[0] }
            return @{ Online = $false; Redirect = [string]$loc }
        } finally { $resp.Close() }
    } catch [System.Net.WebException] {
        $rp = $_.Exception.Response
        if ($rp) {
            try { return @{ Online = $false; Redirect = [string]$rp.Headers["Location"] } }
            finally { $rp.Close() }
        }
        return @{ Online = $false; Redirect = "" }
    } catch {
        return @{ Online = $false; Redirect = "" }
    }
}

function Get-HiddenInput([string]$doc, [string]$name) {
    $rx1 = 'name=[''"]' + [regex]::Escape($name) + '[''"][^>]*value=[''"]([^''"]*)[''"]'
    $rx2 = 'value=[''"]([^''"]*)[''"][^>]*name=[''"]' + [regex]::Escape($name) + '[''"]'
    if ($doc -match $rx1 -or $doc -match $rx2) { return $Matches[1] }
    return ""
}

function Invoke-PortalLoginOnce {
    if (Test-Path $BadFlag) {
        if ($Interactive) { Write-Bad "Auto-login paused after a rejected login ($BadFlag). Re-run 1_SETUP_autologin.cmd." }
        return $false
    }
    $probe = Test-InternetOnline
    if ($probe.Online) {
        if ($Interactive) { Write-Ok "Internet is already online (no portal login needed)." }
        return $true
    }

    $loginUrl = if ($probe.Redirect -and $probe.Redirect -match "^https?://authen\.buu\.ac\.th") { $probe.Redirect } else { "$PortalBase/login?" }
    Write-PortalLog "Captive check offline (redirect='$($probe.Redirect)') -> GET $loginUrl"

    try { $page = Invoke-WebRequest -Uri $loginUrl -UseBasicParsing -TimeoutSec 10 }
    catch {
        Write-PortalLog "Failed to load ${loginUrl}: $($_.Exception.Message)"
        if ($Interactive) { Write-Bad "Cannot reach $loginUrl : $($_.Exception.Message)" }
        return $false
    }

    $html = [string]$page.Content
    if ($html -match "Firewall authentication was successful") {
        Write-PortalLog "Portal already authenticated."
        if ($Interactive) { Write-Ok "Portal already authenticated." }
        return $true
    }

    $magic = Get-HiddenInput $html "magic"
    $redir = Get-HiddenInput $html "4Tredir"
    if (-not $redir) { $redir = "$PortalBase/portal?" }
    $action = "$PortalBase/"
    if ($html -match '<form[^>]*action=[''"]([^''"]+)[''"]') {
        $a = $Matches[1]
        if ($a -match "^https?://") { $action = $a }
        elseif ($a.StartsWith("/")) { $action = "$PortalBase$a" }
        else { $action = "$PortalBase/$a" }
    }
    if (-not $magic) {
        Write-PortalLog "No 'magic' token found on $loginUrl"
        if ($Interactive) { Write-Warn2 "Could not parse login token from $loginUrl." }
        return $false
    }

    $cred = Import-Clixml -Path $CredFile
    $plainUser = $cred.UserName
    $plainPass = $cred.GetNetworkCredential().Password
    $bodyPairs = @(
        "4Tredir=" + [uri]::EscapeDataString($redir),
        "magic=" + [uri]::EscapeDataString($magic),
        "username=" + [uri]::EscapeDataString($plainUser),
        "password=" + [uri]::EscapeDataString($plainPass),
        "submit=Log+In"
    ) -join "&"

    try {
        $post = Invoke-WebRequest -Uri $action -Method Post -ContentType "application/x-www-form-urlencoded" -Body $bodyPairs -UseBasicParsing -TimeoutSec 12
    } catch {
        Write-PortalLog "Login POST failed: $($_.Exception.Message)"
        if ($Interactive) { Write-Bad "Login POST failed: $($_.Exception.Message)" }
        return $false
    }

    $respHtml = [string]$post.Content
    $after = Test-InternetOnline
    if ($after.Online -or $respHtml -match "Firewall authentication was successful") {
        Write-PortalLog "Auto-login succeeded for '$plainUser'."
        if ($Interactive) { Write-Ok "BUU auto-login succeeded for '$plainUser'!" }
        return $true
    }
    if ($respHtml -match 'name=[''"]password[''"]' -or $respHtml -match "(?i)authentication failed|invalid|sorry") {
        New-Item -ItemType File -Force -Path $BadFlag | Out-Null
        Write-PortalLog "Login rejected for '$plainUser' - created $BadFlag to prevent account lockout."
        if ($Interactive) { Write-Bad "Login rejected (wrong username/password). Re-run 1_SETUP_autologin.cmd." }
        return $false
    }
    Write-PortalLog "Login submitted; internet probe Online=$($after.Online)."
    if ($Interactive) { Write-Warn2 "Login submitted; please verify internet connectivity." }
    return $after.Online
}

if ($Loop) {
    while ($true) {
        try { $null = Invoke-PortalLoginOnce } catch { }
        Start-Sleep -Seconds 60
    }
} else {
    $null = Invoke-PortalLoginOnce
}
