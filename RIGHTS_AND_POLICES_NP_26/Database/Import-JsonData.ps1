<#
.SYNOPSIS
    Copies the app's current data (App_Data\rights-policies.json) into the Rights & Policies SQL Server tables.

.DESCRIPTION
    Run 01_Schema.sql … 06_SeedPoliciesApprovers.sql on an empty database first; this script fills the rest:
    groups, corporates, hierarchies and their values, employees, hierarchy combinations, rights values,
    policies, policy assignments and approver set-ups.

    * Ids are kept as they are in the JSON file (group 3 stays group 3), so links and logs still match.
    * Everything is written in one transaction: either all of it is imported or nothing is.
    * The JSON file is only read, never changed.
    * Anything that breaks a rule of the new tables (e.g. a right that no longer exists) is skipped and listed at
      the end, so you can see exactly what was not carried over.
    * The activity log is not imported (it has no table).

.EXAMPLE
    .\Import-JsonData.ps1 -Server "(localdb)\MSSQLLocalDB" -Database RightsPolicies

.EXAMPLE
    .\Import-JsonData.ps1 -ConnectionString "Server=sql01;Database=RightsPolicies;Integrated Security=true" -JsonPath D:\backup\rights-policies.json
#>
[CmdletBinding(DefaultParameterSetName = 'Server')]
param(
    [Parameter(ParameterSetName = 'Server', Mandatory = $true)] [string] $Server,
    [Parameter(ParameterSetName = 'Server', Mandatory = $true)] [string] $Database,
    [Parameter(ParameterSetName = 'ConnectionString', Mandatory = $true)] [string] $ConnectionString,
    [string] $JsonPath = (Join-Path $PSScriptRoot '..\App_Data\rights-policies.json')
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web.Extensions
Add-Type -AssemblyName System.Data

if ($PSCmdlet.ParameterSetName -eq 'Server') {
    $ConnectionString = "Server=$Server;Database=$Database;Integrated Security=true;TrustServerCertificate=true"
}

# ------------------------------------------------------------------------------------------------ read the JSON
# Read with sharing, so the running app is not disturbed. Same serializer as the app (Dictionary / ArrayList).
$JsonPath = (Resolve-Path $JsonPath).Path
$fs = [IO.File]::Open($JsonPath, 'Open', 'Read', 'ReadWrite')
try { $text = (New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)).ReadToEnd() } finally { $fs.Dispose() }
$ser = New-Object Web.Script.Serialization.JavaScriptSerializer
$ser.MaxJsonLength = [int]::MaxValue
$ser.RecursionLimit = 200
$d = $ser.DeserializeObject($text)
Write-Host "Read $JsonPath (data version $($d['Version']))"

function L($v) { if ($null -eq $v) { @() } else { @($v) } }          # list or empty
function V($v) { if ($null -eq $v -or ($v -is [string] -and $v -eq '')) { [DBNull]::Value } else { $v } }
function Json($v) { if ($null -eq $v) { [DBNull]::Value } else { $ser.Serialize($v) } }
function Utc($s) {
    if ([string]::IsNullOrEmpty($s)) { return [DateTime]::UtcNow }
    [DateTime]::Parse($s, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
}

$skipped = New-Object Collections.Generic.List[string]
function Skip([string]$what) { $skipped.Add($what) }

# ------------------------------------------------------------------------------------------------ connect
$cn = New-Object Data.SqlClient.SqlConnection $ConnectionString
$cn.Open()
function Query([string]$sql) {
    $cmd = $cn.CreateCommand(); $cmd.CommandText = $sql
    $t = New-Object Data.DataTable; $t.Load($cmd.ExecuteReader()); , $t
}

$notEmpty = (Query "SELECT (SELECT COUNT(*) FROM rp.[Group]) + (SELECT COUNT(*) FROM rp.Corporate) + (SELECT COUNT(*) FROM rp.Employee)
                         + (SELECT COUNT(*) FROM rp.Policy) + (SELECT COUNT(*) FROM rp.ConfigScope) AS n").Rows[0].n
if ($notEmpty -gt 0) { throw "The database already has data (groups, corporates, employees, policies or scopes). Import into an empty database." }
if ((Query "SELECT COUNT(*) AS n FROM rp.[Right]").Rows[0].n -eq 0) { throw "The catalogue is empty. Run 03_SeedCatalog.sql and 06_SeedPoliciesApprovers.sql first." }

# Catalogue lookups
$rights = @{};   foreach ($r in (Query "SELECT RightId, RightCode, ModuleId, HasSettings, AllowsExceptions, DefaultOn FROM rp.[Right] WHERE IsActive = 1").Rows) { $rights[$r.RightCode] = $r }
$modules = @{};  foreach ($r in (Query "SELECT ModuleId, ModuleCode FROM rp.Module").Rows) { $modules[$r.ModuleCode] = $r.ModuleId }
$ruleDefs = @{}; foreach ($r in (Query "SELECT RuleId, RuleCode, HasAction, AllModules FROM rp.PolicyRuleDef WHERE IsActive = 1").Rows) { $ruleDefs[$r.RuleCode] = $r }
$ruleMods = @{}; foreach ($r in (Query "SELECT RuleId, ModuleId FROM rp.PolicyRuleDefModule").Rows) { $ruleMods["$($r.RuleId)|$($r.ModuleId)"] = 1 }
$actions = @{};  foreach ($r in (Query "SELECT ActionId, ActionName FROM rp.PolicyAction").Rows) { $actions[$r.ActionName] = $r.ActionId }
$flows = @{};    foreach ($r in (Query "SELECT FlowId, FlowName FROM rp.ApprovalFlow").Rows) { $flows[$r.FlowName] = $r.FlowId }
$apProducts = @{}; foreach ($r in (Query "SELECT ProductCode FROM rp.ApproverProduct").Rows) { $apProducts[$r.ProductCode] = 1 }
$apPolicies = @{}; foreach ($r in (Query "SELECT PolicyCode FROM rp.ApproverPolicyCode").Rows) { $apPolicies[$r.PolicyCode] = 1 }
$bookTypes = @{};  foreach ($r in (Query "SELECT BookTypeCode FROM rp.BookType").Rows) { $bookTypes[$r.BookTypeCode] = 1 }

# ------------------------------------------------------------------------------------------------ tables to fill
function New-Table([string]$name, [string[]]$cols) {
    $t = New-Object Data.DataTable $name
    foreach ($c in $cols) { $p = $c.Split(':'); [void]$t.Columns.Add($p[0], [Type]('System.' + $p[1])) }
    , $t
}
$T = [ordered]@{
    'rp.[Group]'                 = New-Table G   'GroupId:Int32','GroupCode:String','GroupName:String','Region:String'
    'rp.Corporate'               = New-Table C   'CorporateId:Int32','GroupId:Int32','CorporateCode:String','CorporateName:String','City:String'
    'rp.Hierarchy'               = New-Table H   'HierarchyId:Int32','CorporateId:Int32','HierarchyCode:String','HierarchyName:String','SortOrder:Int16'
    'rp.HierarchyValue'          = New-Table HV  'ValueId:Int32','HierarchyId:Int32','ValueName:String','SortOrder:Int16'
    'rp.Employee'                = New-Table E   'EmployeeId:Int32','CorporateId:Int32','EmployeeCode:String','EmployeeName:String','Email:String','Designation:String','IsActive:Boolean'
    'rp.EmployeeHierarchyValue'  = New-Table EHV 'EmployeeId:Int32','HierarchyId:Int32','ValueId:Int32'
    'rp.HierarchyCombo'          = New-Table X   'ComboId:Int32','CorporateId:Int32','ValueKey:String','ValueCount:Byte'
    'rp.HierarchyComboValue'     = New-Table XV  'ComboId:Int32','HierarchyId:Int32','ValueId:Int32'
    'rp.ConfigScope'             = New-Table S   'ScopeId:Int32','ScopeTypeId:Byte','GroupId:Int32','CorporateId:Int32','ComboId:Int32','EmployeeId:Int32'
    'rp.RightValue'              = New-Table RV  'ScopeId:Int32','RightId:Int32','ModuleId:Byte','IsEnabled:Boolean','SettingsJson:String','UpdatedOn:DateTime'
    'rp.Policy'                  = New-Table P   'PolicyId:Int32','PolicyName:String','Description:String','Color:String','Status:String','CreatedOn:DateTime','UpdatedOn:DateTime'
    'rp.PolicyModule'            = New-Table PM  'PolicyId:Int32','ModuleId:Byte'
    'rp.PolicyRule'              = New-Table PR  'PolicyId:Int32','RuleId:Int32','ModuleId:Byte','ActionId:Byte','ParamsJson:String'
    'rp.PolicyAssignment'        = New-Table PA  'ScopeId:Int32','PolicyId:Int32','AssignedOn:DateTime'
    'rp.ApproverSetup'           = New-Table AS_ 'SetupId:Int32','ScopeId:Int32','FlowId:Byte','ProductWise:Boolean','LegacyJson:String','UpdatedOn:DateTime'
    'rp.ApprovalGroup'           = New-Table AG  'ApprovalGroupId:Int32','SetupId:Int32','GroupNo:Byte','BookTypeCode:String'
    'rp.ApprovalGroupProduct'    = New-Table AGP 'SetupId:Int32','ProductCode:String','ApprovalGroupId:Int32'
    'rp.ApproverLine'            = New-Table AL  'ApprovalGroupId:Int32','ApproverNo:Byte','EmployeeId:Int32','IsSerial:Boolean','BehalfOfEmployeeId:Int32','LineType:String'
    'rp.ApproverLinePolicy'      = New-Table ALP 'ApprovalGroupId:Int32','ApproverNo:Byte','PolicyCode:String'
}
# Tables whose ids are taken from the JSON (or numbered here) rather than by SQL Server.
$keepIdentity = 'rp.[Group]','rp.Corporate','rp.Hierarchy','rp.HierarchyValue','rp.Employee','rp.HierarchyCombo','rp.ConfigScope','rp.Policy','rp.ApproverSetup','rp.ApprovalGroup'
function Add([string]$table, [object[]]$values) {
    $cols = $T[$table].Columns
    $row = New-Object 'object[]' $values.Count
    for ($i = 0; $i -lt $values.Count; $i++) {
        $val = $values[$i]
        $row[$i] = if ($null -eq $val) { [DBNull]::Value }
                   else { [Management.Automation.LanguagePrimitives]::ConvertTo($val, $cols[$i].DataType) }
    }
    [void]$T[$table].Rows.Add($row)
}

# ------------------------------------------------------------------------------------------------ organisation
$groupIds = @{}; $corpIds = @{}; $empCorp = @{}; $valueInfo = @{}   # valueId -> @(hierarchyId, corporateId)
foreach ($g in L $d['Groups']) { $groupIds[[int]$g['Id']] = 1; Add 'rp.[Group]' @($g['Id'], $g['Code'], $g['Name'], (V $g['Region'])) }
foreach ($c in L $d['Corporates']) {
    if (-not $groupIds[[int]$c['GroupId']]) { Skip "Corporate $($c['Id']) '$($c['Name'])': its group $($c['GroupId']) does not exist (and everything under it)"; continue }
    $corpIds[[int]$c['Id']] = 1
    Add 'rp.Corporate' @($c['Id'], $c['GroupId'], $c['Code'], $c['Name'], (V $c['City']))
    $hi = 0
    foreach ($h in L $c['Departments']) {
        $hi++
        Add 'rp.Hierarchy' @($h['Id'], $c['Id'], $h['Code'], $h['Name'], $hi)
        foreach ($lv in L $h['Levels']) {
            $valueInfo[[int]$lv['Id']] = @([int]$h['Id'], [int]$c['Id'])
            Add 'rp.HierarchyValue' @($lv['Id'], $h['Id'], $lv['Name'], $lv['Rank'])
        }
    }
}
foreach ($e in L $d['Employees']) {
    if (-not $corpIds[[int]$e['CorporateId']]) { Skip "Employee $($e['Id']): corporate $($e['CorporateId']) does not exist"; continue }
    $empCorp[[int]$e['Id']] = [int]$e['CorporateId']
    Add 'rp.Employee' @($e['Id'], $e['CorporateId'], $e['Code'], $e['Name'], (V $e['Email']), (V $e['Designation']), $true)
    $seenH = @{}
    foreach ($v in L $e['Values']) {
        $vi = $valueInfo[[int]$v]
        if ($null -eq $vi -or $vi[1] -ne [int]$e['CorporateId']) { Skip "Employee $($e['Id']): hierarchy value $v is not in their corporate"; continue }
        if ($seenH[$vi[0]]) { Skip "Employee $($e['Id']): two values in one hierarchy ($v dropped)"; continue }
        $seenH[$vi[0]] = 1
        Add 'rp.EmployeeHierarchyValue' @($e['Id'], $vi[0], $v)
    }
}
$comboIds = @{}
foreach ($x in L $d['Combos']) {
    $vals = @(L $x['Values'] | % { [int]$_ } | Sort-Object -Unique)
    $ok = $vals.Count -gt 0 -and $corpIds[[int]$x['CorporateId']]
    $hs = @{}
    foreach ($v in $vals) { $vi = $valueInfo[$v]; if ($null -eq $vi -or $vi[1] -ne [int]$x['CorporateId'] -or $hs[$vi[0]]) { $ok = $false } else { $hs[$vi[0]] = $v } }
    if (-not $ok) { Skip "Hierarchy combination $($x['Id']): its values don't fit its corporate (and what was set for it)"; continue }
    $comboIds[[int]$x['Id']] = 1
    Add 'rp.HierarchyCombo' @($x['Id'], $x['CorporateId'], ($vals -join ','), $vals.Count)
    foreach ($cv in $vals) { Add 'rp.HierarchyComboValue' @($x['Id'], $valueInfo[[int]$cv][0], [int]$cv) }
}

# ------------------------------------------------------------------------------------------------ scopes
$scopeIds = @{}; $nextScope = 0
$typeOf = @{ 'G' = 1; 'C' = 2; 'X' = 3; 'E' = 4; 'Group' = 1; 'Corporate' = 2; 'Combo' = 3; 'Employee' = 4 }
function Scope([string]$kind, [int]$id) {
    $type = $typeOf[$kind]
    if ($null -eq $type) { return $null }
    $exists = switch ($type) { 1 { $groupIds[$id] } 2 { $corpIds[$id] } 3 { $comboIds[$id] } 4 { $empCorp.ContainsKey($id) } }
    if (-not $exists) { return $null }
    $key = "$type|$id"
    if (-not $scopeIds.ContainsKey($key)) {
        $script:nextScope++
        $scopeIds[$key] = $script:nextScope
        Add 'rp.ConfigScope' @($script:nextScope, $type, $(if ($type -eq 1) { $id }), $(if ($type -eq 2) { $id }), $(if ($type -eq 3) { $id }), $(if ($type -eq 4) { $id }))
    }
    $scopeIds[$key]
}
$scopeNames = @{ 1 = 'Group'; 2 = 'Corporate'; 3 = 'Hierarchy'; 4 = 'Employee' }

# ------------------------------------------------------------------------------------------------ rights
$now = [DateTime]::UtcNow
$settingsAll = if ($d['RightSettings']) { $d['RightSettings'] } else { @{} }
$rightsAll = if ($d['Rights']) { $d['Rights'] } else { @{} }
foreach ($scopeKey in @($rightsAll.Keys) + @($settingsAll.Keys | ? { -not $rightsAll.ContainsKey($_) }) | Select-Object -Unique) {
    $p = $scopeKey.Split(':')
    $type = $typeOf[$p[0]]
    $sid = Scope $p[0] ([int]$p[1])
    if ($null -eq $sid) { Skip "Rights of '$scopeKey': that scope can't be stored (old department/level scope, or its target no longer exists)"; continue }
    $vals = if ($rightsAll.ContainsKey($scopeKey)) { $rightsAll[$scopeKey] } else { @{} }
    $sets = if ($settingsAll.ContainsKey($scopeKey)) { $settingsAll[$scopeKey] } else { @{} }
    foreach ($rk in @($vals.Keys) + @($sets.Keys | ? { -not $vals.ContainsKey($_) }) | Select-Object -Unique) {
        $r = $rights[$rk]
        if ($null -eq $r) { Skip "Right '$rk' at $scopeKey`: not in the catalogue"; continue }
        if ($type -ge 3 -and -not $r.AllowsExceptions) { Skip "Right '$rk' at $scopeKey`: can only be set for a group or corporate"; continue }
        if ($vals.ContainsKey($rk)) { $on = [bool]$vals[$rk] }
        elseif ($type -eq 1) { $on = [bool]$r.DefaultOn }   # group settings without a stored switch: the switch is the default
        else { Skip "Settings of '$rk' at $scopeKey`: no ON/OFF value stored with them"; continue }
        $json = $null
        if ($sets.ContainsKey($rk)) {
            if ($r.HasSettings) { $json = $ser.Serialize($sets[$rk]) } else { Skip "Settings of '$rk' at $scopeKey`: the right has no settings (value kept, settings dropped)" }
        }
        Add 'rp.RightValue' @($sid, $r.RightId, $r.ModuleId, $on, $json, $now)
    }
}

# ------------------------------------------------------------------------------------------------ policies
$policyIds = @{}
foreach ($p in L $d['Policies']) {
    $status = if ($p['Status'] -in 'Active', 'Draft') { $p['Status'] } else { 'Draft' }
    $policyIds[[int]$p['Id']] = 1
    Add 'rp.Policy' @($p['Id'], $p['Name'], (V $p['Description']), (V $p['Color']), $status, (Utc $p['CreatedOn']), (Utc $p['UpdatedOn']))
    foreach ($m in L $p['Products'] | Select-Object -Unique) {
        if ($modules.ContainsKey($m)) { Add 'rp.PolicyModule' @($p['Id'], $modules[$m]) } else { Skip "Policy '$($p['Name'])': unknown product '$m'" }
    }
    $seen = @{}
    foreach ($rule in L $p['Rules']) {
        $def = $ruleDefs[$rule['Key']]
        if ($null -eq $def) { Skip "Policy '$($p['Name'])': rule '$($rule['Key'])' is not in the catalogue"; continue }
        $prod = if ([string]::IsNullOrEmpty($rule['Product']) -or $rule['Product'] -eq 'All') { $null } else { $rule['Product'] }
        $mid = $null
        if ($prod) {
            $mid = $modules[$prod]
            if ($null -eq $mid -or (-not $def.AllModules -and -not $ruleMods["$($def.RuleId)|$mid"])) { Skip "Policy '$($p['Name'])': rule '$($rule['Key'])' does not apply to '$prod'"; continue }
        }
        $k = "$($def.RuleId)|$mid"
        if ($seen[$k]) { Skip "Policy '$($p['Name'])': rule '$($rule['Key'])' listed twice for the same product"; continue }
        $seen[$k] = 1
        $aid = $null
        if (-not [string]::IsNullOrEmpty($rule['Action'])) {
            $aid = $actions[$rule['Action']]
            if ($null -eq $aid) { Skip "Policy '$($p['Name'])': rule '$($rule['Key'])' has unknown action '$($rule['Action'])' (imported without an action)" }
        } elseif ($def.HasAction) { Skip "Policy '$($p['Name'])': rule '$($rule['Key'])' has no action chosen (imported as it is)" }
        Add 'rp.PolicyRule' @($p['Id'], $def.RuleId, $mid, $aid, (Json $rule['Params']))
    }
}
foreach ($a in L $d['Assignments']) {
    if (-not $policyIds[[int]$a['PolicyId']]) { Skip "Assignment $($a['Scope']) $($a['TargetId']): policy $($a['PolicyId']) does not exist"; continue }
    $sid = Scope $a['Scope'] ([int]$a['TargetId'])
    if ($null -eq $sid) { Skip "Assignment of policy $($a['PolicyId']) to $($a['Scope']) $($a['TargetId']): scope can't be stored or target no longer exists"; continue }
    Add 'rp.PolicyAssignment' @($sid, $a['PolicyId'], $now)
}

# ------------------------------------------------------------------------------------------------ approvers
$setupId = 0; $groupId = 0; $setupScopes = @{}
foreach ($s in L $d['Approvers']) {
    $where = "Approvers of $($s['Scope']) $($s['TargetId'])"
    if (($s['Scope'] -notin 'Combo', 'Employee')) { Skip "$where`: approvers are now set for a hierarchy or employee only"; continue }
    if ($s['Product'] -and $s['Product'] -ne 'All') { Skip "$where, product $($s['Product'])`: per-product set-ups are replaced by product groups"; continue }
    $sid = Scope $s['Scope'] ([int]$s['TargetId'])
    if ($null -eq $sid) { Skip "$where`: target no longer exists"; continue }
    if ($setupScopes[$sid]) { Skip "$where`: more than one set-up for the same target"; continue }
    $groups = @(L $s['Groups'])
    $flow = $s['Flow']
    if ($groups.Count -gt 0) { $flow = if (@($groups | % { L $_['Approvers'] } | ? { $_['Serial'] -and $_['Type'] -ne 'Intimation' }).Count -gt 0) { 'Serial approval' } else { 'Normal approver' } }
    if (-not $flows.ContainsKey($flow)) { Skip "$where`: unknown flow '$flow'"; continue }
    $legacy = $null
    if ($groups.Count -eq 0) {
        $legacy = $ser.Serialize([ordered]@{
            Level1 = $s['Level1']; Level2 = $s['Level2']; BehalfOf = $s['BehalfOf']; BehalfMultiple = $s['BehalfMultiple']
            EscalateHours = $s['EscalateHours']; EscalateTo = $s['EscalateTo']; ApproveAndBook = $s['ApproveAndBook']
            BypassHours = $s['BypassHours']; PreApprovalHours = $s['PreApprovalHours']; HidePnr = $s['HidePnr']; RerouteOnCostCenter = $s['RerouteOnCostCenter'] })
    }
    $productWise = [bool]$s['ProductWise']
    if (-not $productWise -and $groups.Count -gt 1) { $groups = @($groups[0]) }

    # Check the whole set-up before adding any of it.
    $problem = $null; $owner = @{}; $gn = 0
    foreach ($g in $groups) {
        $gn++
        $lines = @(L $g['Approvers'])
        if ($lines.Count -eq 0) { $problem = "group $gn has no approvers"; break }
        if ($lines.Count -gt 6) { $problem = "group $gn has more than 6 approvers"; break }
        if ($productWise) {
            if (-not $bookTypes[$g['BookType']]) { $problem = "group $gn has no valid book type"; break }
            foreach ($pc in L $g['Products']) {
                if (-not $apProducts[$pc]) { $problem = "unknown product '$pc'"; break }
                if ($owner[$pc]) { $problem = "product '$pc' is in two groups"; break }
                $owner[$pc] = 1
            }
            if ($problem) { break }
        }
        $people = @{}
        foreach ($l in $lines) {
            $eid = [int]$l['EmployeeId']
            if (-not $empCorp.ContainsKey($eid)) { $problem = "approver $eid does not exist"; break }
            if ($people[$eid]) { $problem = "approver $eid listed twice in group $gn"; break }
            $people[$eid] = 1
            if ($l['BehalfOf'] -and ([int]$l['BehalfOf'] -eq $eid -or -not $empCorp.ContainsKey([int]$l['BehalfOf']))) { $problem = "approver $eid has an invalid behalf-of person"; break }
            if ($l['Type'] -notin 'Approval', 'Intimation') { $problem = "approver $eid has no type"; break }
            if (@(L $l['Policies'] | ? { $apPolicies[$_] }).Count -eq 0) { $problem = "approver $eid has no valid policy code"; break }
        }
        if ($problem) { break }
    }
    if ($problem) { Skip "$where`: $problem"; continue }

    $setupId++; $setupScopes[$sid] = 1
    Add 'rp.ApproverSetup' @($setupId, $sid, $flows[$flow], ($productWise -and $groups.Count -gt 0), $legacy, (Utc $s['UpdatedOn']))
    $gn = 0
    foreach ($g in $groups) {
        $gn++; $groupId++
        Add 'rp.ApprovalGroup' @($groupId, $setupId, $gn, $(if ($productWise) { $g['BookType'] }))
        if ($productWise) { foreach ($pc in L $g['Products'] | Select-Object -Unique) { Add 'rp.ApprovalGroupProduct' @($setupId, $pc, $groupId) } }
        $no = 0
        foreach ($l in L $g['Approvers']) {
            $no++
            $intimation = $l['Type'] -eq 'Intimation'
            Add 'rp.ApproverLine' @($groupId, $no, $l['EmployeeId'], ([bool]$l['Serial'] -and -not $intimation), $(if ($l['BehalfOf']) { $l['BehalfOf'] }), $l['Type'])
            foreach ($pc in L $l['Policies'] | ? { $apPolicies[$_] } | Select-Object -Unique) { Add 'rp.ApproverLinePolicy' @($groupId, $no, $pc) }
        }
    }
}

# ------------------------------------------------------------------------------------------------ write
$tx = $cn.BeginTransaction()
try {
    foreach ($name in $T.Keys) {
        $table = $T[$name]
        if ($table.Rows.Count -eq 0) { continue }
        $opts = [Data.SqlClient.SqlBulkCopyOptions]::CheckConstraints -bor [Data.SqlClient.SqlBulkCopyOptions]::KeepNulls
        if ($keepIdentity -contains $name) { $opts = $opts -bor [Data.SqlClient.SqlBulkCopyOptions]::KeepIdentity }
        $bc = New-Object Data.SqlClient.SqlBulkCopy($cn, $opts, $tx)
        $bc.DestinationTableName = $name
        $bc.BulkCopyTimeout = 600
        foreach ($col in $table.Columns) { [void]$bc.ColumnMappings.Add($col.ColumnName, $col.ColumnName) }
        $bc.WriteToServer($table)
        Write-Host ("  {0,-28} {1,6} rows" -f $name, $table.Rows.Count)
    }
    $tx.Commit()
    Write-Host "Imported." -ForegroundColor Green
}
catch {
    $tx.Rollback()
    Write-Host "Nothing was imported: $($_.Exception.Message)" -ForegroundColor Red
    throw
}
finally { $cn.Close() }

if ($skipped.Count -gt 0) {
    Write-Host "`nNot carried over ($($skipped.Count)):" -ForegroundColor Yellow
    $skipped | % { Write-Host "  - $_" }
} else { Write-Host "Everything was carried over." }
