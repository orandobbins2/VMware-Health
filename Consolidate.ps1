# Evaluate each source with its own exclusions before merging resource keys.
function Merge-HealthReports($Sources,$Policy) {
    $rows=[Collections.Generic.List[object]]::new()
    $inventory=[Collections.Generic.List[object]]::new()
    $series=[ordered]@{}
    $seen=@{}
    $centers=@{}
    $sites=foreach($source in $Sources){
        $envInfo=$source.Config
        $site=$envInfo.Site
        $report=$source.Report
        if(!$site -or !$envInfo.Domain -or !$envInfo.VCenter -or $seen[$site] -or $centers[$envInfo.VCenter] -or $report.site -ne $site){
            throw 'Each source requires a distinct site and vCenter with a matching report'
        }
        $seen[$site]=$true
        $centers[$envInfo.VCenter]=$true
        $prefix="$site · "
        $origin=[ordered]@{Environment=$site;Domain=$envInfo.Domain;VCenter=$envInfo.VCenter}
        foreach($item in $report.inventory){
            $vm=$origin+$item
            $vm.Name=$prefix+$item.Name
            $vm.Pool=$prefix+$item.Pool
            $inventory.Add($vm)
        }
        foreach($item in $report.rows){
            $row=$origin+$item
            $row.Name=$prefix+$item.Name
            if($item.Contains('Pool')){$row.Pool=$prefix+$item.Pool}
            $rows.Add($row)
        }
        foreach($key in $report.telemetry.Keys){$series[$prefix+$key]=$report.telemetry[$key]}
        $origin+[ordered]@{VMs=$report.inventory.Count;Stores=@($report.rows|Where-Object Kind -eq Datastore).Count
            Overall=$report.overall;Checks=$report.checks;Seed=$report.seed
            Corrections=@($report.corrections|ForEach-Object {"$prefix$_"})}
    }
    if(!$seen.Count){throw 'No environments selected'}
    $checks=@(Get-HealthChecks $rows)
    $domains=foreach($domain in @($sites | ForEach-Object {$_.Domain} | Sort-Object -Unique)){
        $subset=@($rows|Where-Object Domain -eq $domain)
        $summary=@(Get-HealthChecks $subset)
        [ordered]@{Domain=$domain;Checks=$summary;Overall=Get-Rollup $summary.Status}
    }
    [ordered]@{site=if($seen.Count -gt 1){'All environments'}else{$sites.Environment}
        domains=@($domains);environments=@($sites);checks=$checks;overall=Get-Rollup $checks.Status
        rows=$rows;inventory=$inventory;policy=$Policy;telemetry=$series
        corrections=@(foreach($s in $sites){foreach($c in $s.Corrections){$c}})}
}
