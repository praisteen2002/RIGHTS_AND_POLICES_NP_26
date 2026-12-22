# One-time setup: start the Rights & Policies LAN site (start-lan.ps1) automatically every time you sign in to Windows.
# Run it once in your own PowerShell window (no Administrator rights needed). Safe to re-run.
# To undo:  Unregister-ScheduledTask -TaskName 'Rights & Policies LAN site' -Confirm:$false
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$script = Join-Path $here 'start-lan.ps1'
$name = 'Rights & Policies LAN site'
$user = "$env:USERDOMAIN\$env:USERNAME"

$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`"" -WorkingDirectory $here
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$trigger.Delay = 'PT30S'   # give the network 30 seconds after sign-in
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $name -Description "Starts the Rights & Policies site on http://<LAN IP>:53208/ at sign-in ($script)." -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
"Scheduled task '$name' is set up. Starting the site now..."
Start-ScheduledTask -TaskName $name
Start-Sleep 15
$log = Join-Path $here 'publish\lan\lan-start.log'
if (Test-Path $log) { Get-Content $log | Select-String 'Running:|Stop it|Exception|throw|error' } else { "Check the site in a few seconds; no start log yet." }
