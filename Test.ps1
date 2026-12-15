#requires -Version 7.2
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. "$PSScriptRoot/Health.ps1"
$p=Get-Content "$PSScriptRoot/Policy.json" -Raw|ConvertFrom-Json
$script:n=0
function Assert-Case($actual,$expected,$why){
    if($actual -ne $expected){throw "$why expected $expected got $actual"}
    $script:n++
}
Assert-Case (Get-P95 (1..20)) 19 'Nearest rank'
Assert-Case (Get-P95 @(100,20,15)) 100 'Small sample'
Assert-Case (Get-P95 @()) $null 'Empty set'
Assert-Case (Get-ComputeState $p 90 10) Fail 'Joint threshold'
Assert-Case (Get-ComputeState $p 107 2) Warning 'Turbo frequency'
Assert-Case (Get-ComputeState $p 90 $null) Warning 'Missing ready'
Assert-Case (Get-ComputeState $p 20 5) Warning 'Ready boundary'
Assert-Case (Get-ComputeState $p 79 4.99) Pass 'Below thresholds'
Assert-Case (Get-ComputeState $p $null 15) 'No Data' 'Missing usage'
Assert-Case (Get-StorageState $p Datastore 100 15) Warning 'Exact fail boundary'
Assert-Case (Get-StorageState $p Datastore 100 20) Pass 'Exact warning boundary'
Assert-Case (Get-StorageState $p Datastore 100 1 Detached) Warning 'Unavailable precedence'
Assert-Case (Get-StorageState $p Datastore 0 0) 'No Data' 'Zero capacity'
Assert-Case (Get-StorageState $p Guest 2000 60) Pass 'Large volume'
Assert-Case (Get-StorageState $p Guest 100 9) Fail 'Joint disk failure'
Assert-Case (Get-StorageState $p Guest 500 20) Warning 'GiB boundary'
Assert-Case (Get-StorageState $p Guest 100 120) Error 'Inconsistent counters'
Assert-Case (Get-Rollup @('Fail','Error')) Fail 'Failure priority'
Assert-Case (Get-Rollup @('Warning','Error')) Unknown 'Collection gap'
Assert-Case (Get-Rollup @('Pass','No Data')) Pass 'Partial coverage'
Assert-Case (Get-Rollup @('Excluded','No Data')) Unknown 'No eligible rows'
Assert-Case (Get-Rollup @()) Unknown 'Empty check'
$x=Measure-Window $p '24h' 4 @{seconds=@(0,300,600,1200);load=@(80,90,82,93);ms=@(120000,120000,120000,120000)}
Assert-Case $x.Interval 300 'Median interval'
Assert-Case $x.Ready 10 'Ready normalized by vCPU'
Assert-Case $x.Status Fail 'Normalized decision'
$x=Measure-Window $p '7d' 2 @{seconds=@(0);load=@(20);ms=@(180000)}
Assert-Case $x.Ready 5 'Historical fallback'
$r=Invoke-Health $p Harbor 120 42
Assert-Case $r.checks.Count 3 'Checklist'
Assert-Case $r.corrections.Count 1 'Unmatched rule'
Assert-Case @($r.rows|Where-Object Name -eq 'vm-022').Count 0 'Powered off'
Assert-Case @($r.rows|Where-Object Name -like 'vCLS-*').Count 0 'Technical VM exclusions'
Assert-Case @($r.rows|Where-Object {$_.Name -eq 'vm-015' -and $_.Status -eq 'Excluded'}).Count 2 'Stage exclusion'
foreach($c in $r.checks){
    Assert-Case ($c.Pass+$c.Fail+$c.Warning+$c.Errors+$c.Excluded+$c.Missing) @($r.rows|Where-Object Kind -eq $c.Kind).Count "Reconcile $($c.Kind)"
}
# Round-trip a generated fixture so tests also work with a customized Data folder.
$raw=New-SyntheticSnapshot $p Harbor 120 42
$fixture=ConvertTo-Json -InputObject $raw -Depth 12 -Compress | ConvertFrom-Json -AsHashtable
$fixture.Datastores[0].FreeSpaceGB=5000
$changed=Invoke-Health $p Harbor 120 42 $fixture
Assert-Case $changed.rows[0].Status Pass 'Restored headroom'
Assert-Case $changed.checks[0].Findings 2 'Recomputed datastore findings'
Assert-Case $changed.checks[1].Fail $r.checks[1].Fail 'CPU unaffected'
$fixture.Machines[0].Pool='not-a-pool'
$rejected=$false
try { $null=Invoke-Health $p Harbor 120 42 $fixture }
catch { if($_.Exception.Message -notlike 'Unknown pool*'){throw}; $rejected=$true }
Assert-Case $rejected $true 'Orphaned VM rejected'
foreach($kind in 'Guest','Datastore'){
    $measured=@($r.rows | Where-Object { $_.Kind -eq $kind -and $_.Contains('Capacity') })
    Assert-Case ($measured.Count -gt 0) $true "$kind measurements"
    Assert-Case @($measured | Where-Object { $_.Used + $_.Free -ne $_.Capacity }).Count 0 "$kind storage balance"
}
. "$PSScriptRoot/Consolidate.ps1"
$config=Get-Content "$PSScriptRoot/Environments.json" -Raw|ConvertFrom-Json
$sources=foreach($entry in $config){
    $data=Read-Snapshot (Join-Path $PSScriptRoot $entry.Folder)
    [pscustomobject]@{Config=$entry;Report=Invoke-Health $p $entry.Site $data.Machines.Count $entry.Seed $data}
}
$fleet=Merge-HealthReports $sources $p
Assert-Case $fleet.environments.Count 8 'Sites'
Assert-Case $fleet.domains.Count 8 'Domains'
Assert-Case @($fleet.inventory.Name | Sort-Object -Unique).Count $fleet.inventory.Count 'Unique VM names'
foreach($entry in $config){
    Assert-Case $fleet.telemetry.Contains("$($entry.Site) · vm-025/24h") $true 'VM series isolated'
}
foreach($check in $fleet.checks){
    $sum=($fleet.environments.Checks | Where-Object Kind -eq $check.Kind | Measure-Object Findings -Sum).Sum
    Assert-Case $check.Findings $sum 'Site findings reconcile'
}
"Passed $script:n checks."
