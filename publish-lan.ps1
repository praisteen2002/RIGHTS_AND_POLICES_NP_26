# Opens the Rights & Policies site (Kestrel, port 53208) to other computers on the LAN.
# Run once as Administrator, then start the app in Visual Studio 2026 with the "http (LAN)" profile
# (it listens on http://0.0.0.0:53208). Safe to re-run.
$port = 53208
$rule = "Rights & Policies (port $port)"

# 1. Kestrel needs no URL reservation (IIS Express did). Remove the one the old IIS Express version added, if any.
netsh http delete urlacl url=http://*:$port/ 2>$null | Out-Null

# 2. Allow inbound connections on the port, only from the local subnet (not the internet).
#    Also replaces the rule the old IIS Express version created.
Get-NetFirewallRule -DisplayName $rule, "Rights & Policies (IIS Express $port)" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName $rule -Direction Inbound -Action Allow -Protocol TCP -LocalPort $port -RemoteAddress LocalSubnet -Profile Any | Out-Null

"Done. Firewall rule for port $port is in place. Start the app with the 'http (LAN)' profile."
Start-Sleep 3
