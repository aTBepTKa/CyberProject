$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$demo=Join-Path "$root\runs" ("cw-"+[guid]::NewGuid().ToString("N"))
$w=Join-Path $demo 'CadWorker'
[void][IO.Directory]::CreateDirectory($w)
Copy-Item "$root\tools\CadWorker\*.ps1" $w
function CheckJob($body,$expected){
    $body | Set-Content "$w\task.json" -Encoding UTF8
    & "$w\worker.ps1" -Once; Set-Location $root
    $answer=Get-Content "$w\result.json" -Raw | ConvertFrom-Json
    if($answer.message -notmatch $expected -or $answer.version -ne '2.0.1'){throw 'unexpected response'}
}
CheckJob (Get-Content "$root\templates\ping.json" -Raw) '^pong$'
if(!(Test-Path "$w\Queue")){throw 'missing queue'}
CheckJob '{"id":"bad","action":"geometry","output":"../file.dwg","geometry":[[1,2,3]]}' 'project-relative'
CheckJob '{"id":"bad2","action":"geometry","output":"Demo/example.dwg","geometry":[[1,2,-1]]}' 'radius'
$f="$demo\walls.json"
'{"id":"walls","action":"geometry","geometry":[[0,0,0,6000],[8000,0,8000,3000],[8000,3000,8000,6000]]}' | Set-Content $f
& "$PSScriptRoot\CheckWalls.ps1" $f
(Get-Content $f -Raw).Replace('8000,0,8000,3000','8000,3600,8000,6000') | Set-Content $f
try{& "$PSScriptRoot\CheckWalls.ps1" $f; throw 'missed defect'}catch{if($_.Exception.Message -notmatch 'gap 0..3000.*overlap 3600..6000'){throw}}
'PASS smoke'

