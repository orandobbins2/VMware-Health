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


function New-SyntheticSnapshot($Policy,$Site,$Size,$Seed) {
    $rules=$Policy.Sites.$Site
    $random=[Random]::new($Seed)
    $stores=[Collections.Generic.List[object]]::new()
    $machines=[Collections.Generic.List[object]]::new()
    $disks=[Collections.Generic.List[object]]::new()
    $series=[ordered]@{}
    $storeCount=[math]::Max(8,[int][math]::Ceiling($Size/12))
    for($i=1;$i -le $storeCount;$i++){
        $name='pool-{0:D2}' -f $i
        $capacity=$random.Next(4,22)*1024
        $free=if($i -eq 1){420}elseif($i -eq 2){[int]($capacity*.18)}else{[int]($capacity*$random.Next(21,72)/100)}
        $state=if($i -eq 4){'Detached'}else{'Available'}

        $stores.Add([ordered]@{Name=$name;CapacityGB=$capacity;FreeSpaceGB=$free;State=$state})
    }
    for($i=1;$i -le $Size;$i++){
        $name=if($i%47 -eq 0){"vCLS-$i"}else{'vm-{0:D3}' -f $i}
        $vcpu=2 -shl ($i%4)
        $pool='pool-{0:D2}' -f (1+(($i-1)%$storeCount))

        $powered=($i%22 -ne 0)
        $tools=if($i%18 -eq 6){'Stopped'}else{'Running'}
        $machines.Add([ordered]@{Name=$name;NumCpu=$vcpu;Pool=$pool;PoweredOn=$powered;Tools=$tools})
        if(!$powered -or @($Policy.Skip|Where-Object {$name -like $_}).Count){continue}
        if($name -notin $rules.CPU){
            foreach($window in '24h','7d'){
                if($i%31 -eq 8 -and $window -eq '7d'){continue}
                if($i%83 -eq 0 -and $window -eq '24h'){
                    $series["$name/$window"]=@{error='Simulated batch read error'}
                }else{
                    $series["$name/$window"]=New-Telemetry $i $window $vcpu $random
                }
            }
        }
        if($name -in $rules.Guest -or $tools -eq 'Stopped'){continue}
        $paths=if($i%2){'/','/data'}else{'C:\','D:\'}
        if($i%9 -eq 1){$paths+='/demo/runtime/overlay/demo'}
        foreach($path in $paths){
            $capacity=if($path -eq '/data' -and $i%5 -eq 0){2048}else{128}
            $free=if($i%12 -eq 1){8}elseif($i%7 -eq 2){22}else{$random.Next(29,106)}

            $disks.Add([ordered]@{VM=$name;Path=$path;CapacityGB=$capacity;FreeSpaceGB=$free})
        }
    }
    [ordered]@{Datastores=$stores;Machines=$machines;Disks=$disks;Performance=$series}
}

function Read-Snapshot([string]$Folder) {
    $result=[ordered]@{}
    foreach($key in 'Datastores','Machines','Disks','Performance'){
        $file=Join-Path $Folder "$key.json"
        $result[$key]=Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable -NoEnumerate
    }
    $result
}
