function Write-Report($Data,$Folder,$Name){
    $json=ConvertTo-Json -InputObject $Data -Depth 15 -Compress
    $layout=Get-Content "$PSScriptRoot/Layout.html" -Raw
    $app=(Get-Content "$PSScriptRoot/UI.js" -Raw)+[Environment]::NewLine+(Get-Content "$PSScriptRoot/App.js" -Raw)
    $layout.Replace('/*APP*/',$app).Replace('__DATA__',$json.Replace('<','\u003c'))|Set-Content "$Folder/$Name.html" -Encoding utf8
}

