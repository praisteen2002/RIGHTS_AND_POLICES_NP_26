# Hosts the published Rights & Policies site (publish\lan) on this PC's LAN address, port 53208.
# No Administrator rights needed: the firewall rule for port 53208 (local subnet only) already exists
# (created by publish-lan.ps1). Visual Studio can keep using http://localhost:53208 at the same time.
#
# Re-publish after changing the source:
#   dotnet publish RIGHTS_AND_POLICES_NP_26\RIGHTS_AND_POLICES_NP_26.csproj -c Release -o publish\lan
# then run this script again (it stops the previous copy first).
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$site = Join-Path $here 'publish\lan'
$port = 53208
$pidFile = Join-Path $site 'lan.pid'
# What happened at the last start (useful when the sign-in task runs it hidden).
Start-Transcript -Path (Join-Path $site 'lan-start.log') -Force | Out-Null

# The LAN address of this PC (first IPv4 address that is not loopback / link-local).
# At sign-in the network may not be up yet, so wait for it (up to 2 minutes).
$ip = $null
for ($i = 0; $i -lt 60 -and -not $ip; $i++) {
    $ip = (Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notmatch '^(127|169\.254)\.' } | Select-Object -First 1).IPAddress
    if (-not $ip) { Start-Sleep 2 }
}
if (-not $ip) { throw 'No LAN IPv4 address found.' }

# Stop the copy this script started last time, if it is still running.
if (Test-Path $pidFile) {
    $old = Get-Process -Id (Get-Content $pidFile) -ErrorAction SilentlyContinue
    if ($old -and $old.ProcessName -eq 'dotnet') { Stop-Process -Id $old.Id -Force; Start-Sleep 1 }
    Remove-Item $pidFile -Force
}

# The app has no database connection: all data goes through the CBT service (OTA.AppService). Which one (Local or Beta) is read
# from appsettings.Development.json (the same choice Visual Studio uses), or given as the first argument:  start-lan.ps1 Beta
# The addresses are in appsettings.json (AppSettings:CbtServices). Local needs the CBT service running on this PC (http://localhost:5494/).
$dev = Get-Content (Join-Path $here 'RIGHTS_AND_POLICES_NP_26\appsettings.Development.json') -Raw | ConvertFrom-Json
$cbt = if ($args.Count -gt 0 -and $args[0]) { [string]$args[0] } else { $dev.AppSettings.CbtService }
if ($cbt -notin @('Local', 'Beta')) { throw "CBT service must be Local or Beta (got '$cbt'): set AppSettings:CbtService in appsettings.Development.json." }
"CBT service: $cbt"

$psi = New-Object Diagnostics.ProcessStartInfo 'dotnet', "`"$site\RIGHTS_AND_POLICES_NP_26.dll`" --urls http://${ip}:$port"
$psi.WorkingDirectory = $site
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$psi.EnvironmentVariables['ASPNETCORE_ENVIRONMENT'] = 'Production'
$psi.EnvironmentVariables['AppSettings__CbtService'] = $cbt
$p = [Diagnostics.Process]::Start($psi)
Set-Content $pidFile $p.Id

$url = "http://${ip}:$port/"
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep 1
    try { $null = Invoke-WebRequest -UseBasicParsing $url -TimeoutSec 5; "Running: $url  (process $($p.Id))"; "Stop it with: Stop-Process -Id $($p.Id)"; return } catch {}
    if ($p.HasExited) { throw "The site stopped at start-up (exit code $($p.ExitCode))." }
}
throw "The site did not answer on $url within 30 seconds."
