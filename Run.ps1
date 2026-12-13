#requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateSet('Harbor','Summit')][string]$Site='Harbor',
    [ValidateRange(24,500)][int]$VMs=120,[int]$Seed=42,
    [string]$Output=(Join-Path $PSScriptRoot 'out'),
    [switch]$ShowAll
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/Health.ps1"
. "$PSScriptRoot/Render.ps1"
$policy=Get-Content "$PSScriptRoot/Policy.json" -Raw|ConvertFrom-Json
foreach($key in 'Store','Load','Ready','Disk','GiB'){
    $fail=$policy."${key}Fail"
    $warn=$policy."${key}Warn"
    if($fail -lt 0 -or $warn -lt 0 -or ($key -in 'Load','Ready' -and $fail -le $warn) -or
        ($key -notin 'Load','Ready' -and $fail -ge $warn)){throw "Invalid $key thresholds"}
}
$report=Invoke-Health $policy $Site $VMs $Seed
$dir=(New-Item -ItemType Directory -Force $Output).FullName
$report.checks|Export-Csv "$dir/Checklist.csv" -NoTypeInformation
$report.inventory|Export-Csv "$dir/Inventory.csv" -NoTypeInformation
$report.corrections -join [Environment]::NewLine|Set-Content "$dir/ExclusionReview.txt"
$all=foreach($r in $report.rows){
    $flat=[ordered]@{}
    foreach($name in 'Kind','Name','Detail','Status','Reason','Pool','Tools','Capacity','Free','Pct','vCPU','Samples','ReadySamples','Interval','Avg','P95','Max','Ready','MaxReady'){
        $flat[$name]=$r[$name]
    }
    [pscustomobject]$flat
}
$all|Export-Csv "$dir/Evidence.csv" -NoTypeInformation
$all|Where-Object Kind -eq CPU|Group-Object Name|ForEach-Object {
    $worst=$_.Group|Sort-Object P95 -Descending|Select-Object -First 1
    [pscustomobject]@{VM=$_.Name;Status=Get-Rollup $_.Group.Status;PeakWindow=$worst.Detail;P95=$worst.P95;PairedReady=$worst.Ready}
}|Export-Csv "$dir/ByVM.csv" -NoTypeInformation
Write-Report $report $dir 'VMware-Health'
"$Site · overall $($report.overall)"
$report.checks|Format-Table
foreach($kind in 'CPU','Datastore','Guest'){
    $warnings=0
    $all|Where-Object Kind -eq $kind|Where-Object {
        if($_.Status -eq 'Warning'){$warnings++}
        $ShowAll -or $_.Status -in 'Fail','Error' -or ($_.Status -eq 'Warning' -and (!$policy.ConsoleWarnings -or $warnings -le $policy.ConsoleWarnings))
    }|Format-Table Name,Detail,Status,P95,Ready,Free,Pct,Reason
}
if($report.corrections.Count){"Unmatched exclusions: $($report.corrections -join ', ')"}


