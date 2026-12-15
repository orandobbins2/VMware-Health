#requires -Version 7.2
function Get-Rollup($States) {
    if($States -contains 'Fail'){return 'Fail'}
    if($States -contains 'Error' -or $States -contains 'Unknown'){return 'Unknown'}
    if($States -contains 'Warning'){return 'Warning'}
    if($States -contains 'Pass'){return 'Pass'}
    'Unknown'
}

function Get-P95([double[]]$Values) {
    if(!$Values.Count){return $null}
    $copy=$Values.Clone()
    [array]::Sort($copy)
    $copy[[int][math]::Ceiling(0.95*$copy.Length)-1]
}

function Get-StorageState($Policy,$Kind,$Capacity,$Free,$State='Available') {
    if($Kind -eq 'Datastore' -and $State -ne 'Available'){return 'Warning'}
    if($null -eq $Free -or $Capacity -le 0){return 'No Data'}
    if($Free -lt 0 -or $Free -gt $Capacity){return 'Error'}
    $pct=100*$Free/$Capacity
    if($Kind -eq 'Datastore'){
        if($pct -lt $Policy.StoreFail){return 'Fail'}
        if($pct -lt $Policy.StoreWarn){return 'Warning'}
    }else{
        if($pct -lt $Policy.DiskFail -and $Free -lt $Policy.GiBFail){return 'Fail'}
        if($pct -lt $Policy.DiskWarn -and $Free -lt $Policy.GiBWarn){return 'Warning'}
    }
    'Pass'
}

function Get-ComputeState($Policy,$Load,$Ready) {
    if($null -eq $Load){return 'No Data'}
    if($Load -ge $Policy.LoadFail -and $null -ne $Ready -and $Ready -ge $Policy.ReadyFail){return 'Fail'}
    if($Load -ge $Policy.LoadWarn -or ($null -ne $Ready -and $Ready -ge $Policy.ReadyWarn)){return 'Warning'}
    'Pass'
}

function Measure-Window($Policy,$Window,[int]$Processors,$Series) {
    if($Processors -lt 1){throw 'Invalid vCPU count'}
    $times=[double[]]$Series.seconds
    if($times.Length -ne $Series.load.Count -or ($Series.ms.Count -and $times.Length -ne $Series.ms.Count)){throw 'Sample length mismatch'}
    $step=if($Window -eq '24h'){300}else{1800}
    if($times.Length -gt 1){
        $deltas=[double[]]::new($times.Length-1)
        for($j=1;$j -lt $times.Length;$j++){
            $gap=$times[$j]-$times[$j-1]
            if($gap -le 0){throw 'Timestamps must increase'}
            $deltas[$j-1]=$gap
        }
        [array]::Sort($deltas)
        $step=$deltas[[int][math]::Floor($deltas.Length/2)]
    }
    $load=[double[]]$Series.load
    $ready=[double[]]::new($Series.ms.Count)
    for($j=0;$j -lt $ready.Length;$j++){
        $ready[$j]=[math]::Round($Series.ms[$j]/($step*10.0*$Processors),4)
    }
    $usage=Get-P95 $load
    $delay=Get-P95 $ready
    $stats=$load|Measure-Object -Average -Maximum
    [ordered]@{
        Samples=$load.Length;ReadySamples=$ready.Length;Interval=$step;P95=$usage;Ready=$delay
        Avg=if($load.Length){[math]::Round($stats.Average,2)}
        Max=if($load.Length){$stats.Maximum}
        MaxReady=if($ready.Length){($ready|Measure-Object -Maximum).Maximum}
        Status=Get-ComputeState $Policy $usage $delay
    }
}

. "$PSScriptRoot/SyntheticVMware.ps1"

function Assert-StorageRecord($Record) {
    foreach($key in 'CapacityGB','FreeSpaceGB'){
        $value=$Record[$key]
        if($value -isnot [ValueType] -or $value -is [bool] -or ![double]::IsFinite($value)){
            throw "Invalid $key"
        }
    }
    if($Record.CapacityGB -le 0){throw 'Capacity must be positive'}
}

function Invoke-Health($Policy,$Site,$Size,$Seed,$Snapshot=$null) {
    if($null -eq $Snapshot){$Snapshot=New-SyntheticSnapshot $Policy $Site $Size $Seed}
    $rules=$Policy.Sites.$Site
    $pools=@{}
    $machines=@{}
    $mounts=@{}
    if(!$Snapshot.Machines.Count -or !$Snapshot.Datastores.Count){throw 'Empty inventory'}
    foreach($store in $Snapshot.Datastores){
        Assert-StorageRecord $store
        if(!$store.Name -or $pools.ContainsKey($store.Name)){throw 'Missing or duplicate pool'}
        $pools[$store.Name]=$true
    }
    foreach($vm in $Snapshot.Machines){
        if(!$vm.Name -or $machines.ContainsKey($vm.Name)){throw 'Missing or duplicate VM'}
        if(!$pools.ContainsKey($vm.Pool)){throw "Unknown pool for $($vm.Name)"}
        if($vm.PoweredOn -isnot [bool] -or $vm.NumCpu -lt 1 -or $vm.NumCpu -ne [int]$vm.NumCpu){throw 'Invalid VM configuration'}
        $machines[$vm.Name]=[Collections.Generic.List[object]]::new()
    }
    foreach($volume in $Snapshot.Disks){
        Assert-StorageRecord $volume
        $key="$($volume.VM)|$($volume.Path)"
        if(!$machines.ContainsKey($volume.VM) -or !$volume.Path -or $mounts.ContainsKey($key)){throw "Invalid mount $key"}
        $mounts[$key]=$true
        $machines[$volume.VM].Add($volume)
    }
    foreach($key in $Snapshot.Performance.Keys){
        if($key -notmatch '^(.+)/(24h|7d)$' -or !$machines.ContainsKey($Matches[1])){throw "Invalid sample key $key"}
    }
    $rows=[Collections.Generic.List[object]]::new()
    $series=[ordered]@{}
    $inventory=[Collections.Generic.List[object]]::new()
    $matched=@{}
    $corrections=[Collections.Generic.List[string]]::new()

    foreach($store in $Snapshot.Datastores){
        $name=$store.Name
        $capacity=$store.CapacityGB
        $free=$store.FreeSpaceGB
        $state=$store.State
        $status=Get-StorageState $Policy Datastore $capacity $free $state
        if($name -in $rules.Store){$status='Excluded';$matched["Store/$name"]=$true}
        $rows.Add([ordered]@{Kind='Datastore';Name=$name;Detail=$state;Capacity=$capacity;Used=$(if($free -ge 0 -and $free -le $capacity){$capacity-$free});Free=$free;Pct=[math]::Round(100*$free/$capacity,2);Status=$status})
    }

    foreach($vm in $Snapshot.Machines){
        $name=$vm.Name
        $vcpu=$vm.NumCpu
        $pool=$vm.Pool
        $state=if(!$vm.PoweredOn){'Powered off'}elseif(@($Policy.Skip|Where-Object {$name -like $_}).Count){'System VM'}else{'Audited'}
        $inventory.Add([ordered]@{Name=$name;vCPU=$vcpu;Pool=$pool;State=$state})
        if($state -ne 'Audited'){continue}
        foreach($window in '24h','7d'){
            $row=[ordered]@{Kind='CPU';Name=$name;Detail=$window;vCPU=$vcpu;Pool=$pool}
            if($name -in $rules.CPU){$row.Status='Excluded';$row.Reason='CPU exclusion';$matched["CPU/$name"]=$true}

            elseif(!$Snapshot.Performance.Contains("$name/$window")){$row.Status='No Data';$row.Reason='Usage unavailable'}
            elseif($Snapshot.Performance["$name/$window"].Contains('error')){
                $row.Status='Error'
                $row.Reason=$Snapshot.Performance["$name/$window"].error
            }else{
                $samples=$Snapshot.Performance["$name/$window"]
                $row+=Measure-Window $Policy $window $vcpu $samples
                if(!$row.ReadySamples){$row.Reason='Ready counter unavailable'}
                $series["$name/$window"]=$samples
            }
            $rows.Add($row)
        }

        $tools=$vm.Tools
        $disk=[ordered]@{Kind='Guest';Name=$name;Pool=$pool;Tools=$tools}
        if($name -in $rules.Guest){$matched["Guest/$name"]=$true;$rows.Add($disk+@{Detail='All mounts';Status='Excluded';Reason='Guest exclusion'});continue}
        if($tools -eq 'Stopped'){$rows.Add($disk+@{Detail='No inventory';Status='No Data';Reason='Tools stopped'});continue}

        if(!$machines[$name].Count){$rows.Add($disk+@{Detail='No inventory';Status='No Data';Reason='No mounts collected'});continue}
        foreach($volume in $machines[$name]){
            $path=$volume.Path
            $capacity=$volume.CapacityGB
            $free=$volume.FreeSpaceGB
            $status=Get-StorageState $Policy Guest $capacity $free
            $reason=''
            if("$name|$path" -in $rules.Mount){
                $status='Excluded';$reason='Configured mount';$matched["Mount/$name|$path"]=$true
            }elseif(@($Policy.Technical|Where-Object {$path -like $_}).Count){$status='Excluded';$reason='Overlay mount'}
            $rows.Add($disk+[ordered]@{Detail=$path;Capacity=$capacity;Used=$(if($free -ge 0 -and $free -le $capacity){$capacity-$free});Free=$free;Pct=[math]::Round(100*$free/$capacity,2);Status=$status;Reason=$reason})
        }
    }
    foreach($stage in 'CPU','Guest','Store','Mount'){
        foreach($rule in $rules.$stage){
            if(!$matched["$stage/$rule"]){$corrections.Add("$stage / $rule")}
        }
    }
    $checks=@(Get-HealthChecks $rows)
    [ordered]@{site=$Site;seed=$Seed;checks=$checks;overall=Get-Rollup $checks.Status;rows=$rows;inventory=$inventory
        corrections=$corrections;policy=$Policy;telemetry=$series}
}

function Get-HealthChecks($rows){
    foreach($kind in 'Datastore','CPU','Guest'){
        $subset=@($rows|Where-Object Kind -eq $kind)
        $values=@($subset|ForEach-Object {$_.Status})
        $issues=@($subset|Where-Object Status -in 'Fail','Warning'|ForEach-Object {$_.Name}|Sort-Object -Unique)
        [pscustomobject]@{Kind=$kind;Status=Get-Rollup $values;Findings=$issues.Count
            Fail=@($values -eq 'Fail').Count;Warning=@($values -eq 'Warning').Count
            Pass=@($values -eq 'Pass').Count;Missing=@($values -eq 'No Data').Count
            Errors=@($values -eq 'Error').Count;Excluded=@($values -eq 'Excluded').Count}
    }
}
