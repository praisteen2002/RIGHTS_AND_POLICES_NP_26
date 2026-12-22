# Starts the LAN site (start-lan.ps1) when you sign in, from your Windows Startup folder.
# (Used instead of a scheduled task: on this PC a task made by a user disappears and never runs the script.)
# Run it once from your own PowerShell window; running it again just rewrites the file.
# To stop starting the site at sign-in, delete "Rights and Policies LAN site.cmd" from the Startup folder.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$script = Join-Path $root 'start-lan.ps1'
$startup = [Environment]::GetFolderPath('Startup')
$cmd = Join-Path $startup 'Rights and Policies LAN site.cmd'
$lines = @(
    '@echo off',
    'rem Starts the Rights and Policies LAN site (http://<LAN IP>:53208/) at sign-in.',
    'rem Wait about 30 seconds for the network (ping works even without a console, unlike timeout).',
    'ping -n 31 127.0.0.1 >nul',
    'rem A minimized window, not a hidden one: this PC blocks PowerShell started hidden. It closes once the site is up.',
    "start `"Rights and Policies LAN site`" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`""
)
Set-Content -Path $cmd -Value $lines -Encoding ASCII
"Added: $cmd"
Get-Content $cmd
