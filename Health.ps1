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

function New-Telemetry($Index,$Window,$Processors,$Random) {
    $daily=$Window -eq '24h'
    $step=if($daily){300}else{1800}
    $n=if($daily){288}else{336}
    $times=[int[]]::new($n)
    $load=[double[]]::new($n)
    $ms=[int[]]::new($n)
    $hot=$Index%23 -eq 1 -or ($daily -and $Index%17 -eq 3)
    $busy=$Index%11 -eq 2
    $base=if($hot){83}elseif($busy){76}else{$Random.Next(8,59)}
    for($i=0;$i -lt $n;$i++){
        $times[$i]=($i-$n+1)*$step
        $wave=[math]::Sin($times[$i]/86400*2*[math]::PI)
        $load[$i]=[math]::Round([math]::Max(0,$base+9*$wave+$Random.Next(-4,9)),1)
        $r=if($hot){10+$wave*2+$Random.NextDouble()*3}elseif($Index%13 -eq 9){6+$Random.NextDouble()*2}else{$Random.NextDouble()*4}
        $ms[$i]=[int]($r*10*$Processors*$step)
    }
    if($Index%19 -eq 5){$ms=[int[]]@()}
    [ordered]@{seconds=$times;load=$load;ms=$ms}
}

function Invoke-Health($Policy,$Site,$Size,$Seed) {
    $rules=$Policy.Sites.$Site
    $random=[Random]::new($Seed)
    $rows=[Collections.Generic.List[object]]::new()
    $series=@{}
    $inventory=[Collections.Generic.List[object]]::new()
    $matched=@{}
    $corrections=[Collections.Generic.List[string]]::new()
    $storeCount=[math]::Max(8,[int][math]::Ceiling($Size/12))
    for($i=1;$i -le $storeCount;$i++){
        $name='pool-{0:D2}' -f $i
        $capacity=$random.Next(4,22)*1024
        $free=if($i -eq 1){420}elseif($i -eq 2){[int]($capacity*.18)}else{[int]($capacity*$random.Next(21,72)/100)}
        $state=if($i -eq 4){'Detached'}else{'Available'}
        $status=Get-StorageState $Policy Datastore $capacity $free $state
        if($name -in $rules.Store){$status='Excluded';$matched["Store/$name"]=$true}
        $rows.Add([ordered]@{Kind='Datastore';Name=$name;Detail=$state;Capacity=$capacity;Free=$free;Pct=[math]::Round(100*$free/$capacity,2);Status=$status})
    }
    for($i=1;$i -le $Size;$i++){
        $name=if($i%47 -eq 0){"vCLS-$i"}else{'vm-{0:D3}' -f $i}
        $vcpu=2 -shl ($i%4)
        $pool='pool-{0:D2}' -f (1+(($i-1)%$storeCount))
        $state=if($i%22 -eq 0){'Powered off'}elseif(@($Policy.Skip|Where-Object {$name -like $_}).Count){'System VM'}else{'Audited'}
        $inventory.Add([ordered]@{Name=$name;vCPU=$vcpu;Pool=$pool;State=$state})
        if($state -ne 'Audited'){continue}
        foreach($window in '24h','7d'){
            $row=[ordered]@{Kind='CPU';Name=$name;Detail=$window;vCPU=$vcpu;Pool=$pool}
            if($name -in $rules.CPU){$row.Status='Excluded';$row.Reason='CPU exclusion';$matched["CPU/$name"]=$true}
            elseif($i%31 -eq 8 -and $window -eq '7d'){$row.Status='No Data';$row.Reason='Usage unavailable'}
            elseif($i%83 -eq 0 -and $window -eq '24h'){$row.Status='Error';$row.Reason='Simulated batch read error'}
            else{
                $samples=New-Telemetry $i $window $vcpu $random
                $row+=Measure-Window $Policy $window $vcpu $samples
                if(!$row.ReadySamples){$row.Reason='Ready counter unavailable'}
                $series["$name/$window"]=$samples
            }
            $rows.Add($row)
        }
        $tools=if($i%18 -eq 6){'Stopped'}else{'Running'}
        $disk=[ordered]@{Kind='Guest';Name=$name;Pool=$pool;Tools=$tools}
        if($name -in $rules.Guest){$matched["Guest/$name"]=$true;$rows.Add($disk+@{Detail='All mounts';Status='Excluded';Reason='Guest exclusion'});continue}
        if($tools -eq 'Stopped'){$rows.Add($disk+@{Detail='No inventory';Status='No Data';Reason='Tools stopped'});continue}
        $paths=if($i%2){'/','/data'}else{'C:\','D:\'}
        if($i%9 -eq 1){$paths+='/demo/runtime/overlay/demo'}
        foreach($path in $paths){
            $capacity=if($path -eq '/data' -and $i%5 -eq 0){2048}else{128}
            $free=if($i%12 -eq 1){8}elseif($i%7 -eq 2){22}else{$random.Next(29,106)}
            $status=Get-StorageState $Policy Guest $capacity $free
            $reason=''
            if("$name|$path" -in $rules.Mount){
                $status='Excluded';$reason='Configured mount';$matched["Mount/$name|$path"]=$true
            }elseif(@($Policy.Technical|Where-Object {$path -like $_}).Count){$status='Excluded';$reason='Overlay mount'}
            $rows.Add($disk+[ordered]@{Detail=$path;Capacity=$capacity;Free=$free;Pct=[math]::Round(100*$free/$capacity,2);Status=$status;Reason=$reason})
        }
    }
    foreach($stage in 'CPU','Guest','Store','Mount'){
        foreach($rule in $rules.$stage){
            if(!$matched["$stage/$rule"]){$corrections.Add("$stage / $rule")}
        }
    }
    $checks=foreach($kind in 'Datastore','CPU','Guest'){
        $subset=@($rows|Where-Object Kind -eq $kind)
        $values=@($subset|ForEach-Object {$_.Status})
        $issues=@($subset|Where-Object Status -in 'Fail','Warning'|ForEach-Object {$_.Name}|Sort-Object -Unique)
        [pscustomobject]@{Kind=$kind;Status=Get-Rollup $values;Findings=$issues.Count
            Fail=@($values -eq 'Fail').Count;Warning=@($values -eq 'Warning').Count
            Pass=@($values -eq 'Pass').Count;Missing=@($values -eq 'No Data').Count
            Errors=@($values -eq 'Error').Count;Excluded=@($values -eq 'Excluded').Count}
    }
    [ordered]@{site=$Site;seed=$Seed;checks=$checks;overall=Get-Rollup $checks.Status;rows=$rows;inventory=$inventory
        corrections=$corrections;policy=$Policy;telemetry=$series}
}
