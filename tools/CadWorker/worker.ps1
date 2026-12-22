param([switch]$Once)
$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
$exe='C:\Program Files\Autodesk\AutoCAD 2023\accoreconsole.exe'
$template="$HOME\AppData\Local\Autodesk\AutoCAD 2023\R24.2\rus\Template\acadiso.dwt"
function Invoke-CadStep($step,$scriptText,$marker){
    $scr="$dir\$step.scr"
    $log="$dir\$step.log"
    [IO.File]::WriteAllText($scr,$scriptText.Trim()+"`r`n",[Text.Encoding]::ASCII)
    $proc=Start-Process -FilePath $exe -WorkingDirectory $dir -ArgumentList ('/i "'+$dwg+'" /s "'+$scr+'" /l ru-RU') -RedirectStandardOutput $log -RedirectStandardError "$log.err" -WindowStyle Hidden -PassThru
    $null=$proc.Handle
    if(!$proc.WaitForExit(120000)){ $proc.Kill(); throw "$step timeout" }
    $proc.WaitForExit()
    $output=[IO.File]::ReadAllText($log).Replace([string][char]0,'')
    if($output.Contains("Problem with setting up current profile")){throw "AutoCAD profile unavailable. See $step.log"}
    if($proc.ExitCode -ne 0 -or !$output.Contains($marker)){throw "$step failed (exit $($proc.ExitCode)). See $step.log"}
}
function Invoke-Drawing {
    $dwg="$dir\probe.dwg"
    [IO.File]::Copy($template,$dwg)
    Invoke-CadStep create @"
(setvar "TILEMODE" 1)
(setq a (entmake '((0 . "LINE") (10 0.0 0.0 0.0) (11 3000.0 4000.0 0.0))))
(setq b (entmake '((0 . "CIRCLE") (10 1000.0 1000.0 0.0) (40 . 250.0))))
_.ZOOM
_E
_.QSAVE
(if (and a b (= 0 (getvar "DBMOD"))) (princ (strcat "CAD_CREATED" "_OK")))
_.QUIT
"@ 'CAD_CREATED_OK'
    Invoke-CadStep verify @"
(defun one (kind / ss) (if (and (setq ss (ssget "_X" (list (cons 0 kind) '(410 . "Model")))) (= 1 (sslength ss))) (entget (ssname ss 0))))
(setq a (one "LINE") b (one "CIRCLE"))
(if (and a b (equal (cdr (assoc 10 a)) '(0.0 0.0 0.0) 0.000001) (equal (cdr (assoc 11 a)) '(3000.0 4000.0 0.0) 0.000001) (equal (cdr (assoc 10 b)) '(1000.0 1000.0 0.0) 0.000001) (equal (cdr (assoc 40 b)) 250.0 0.000001)) (princ (strcat "CAD_VERIFIED" "_OK")))
_.QUIT
"@ 'CAD_VERIFIED_OK'
}
. "$PSScriptRoot\geometry.ps1"
[void][IO.Directory]::CreateDirectory("$PSScriptRoot\Queue")
$lock=[IO.File]::Open("$PSScriptRoot\worker.lock",'OpenOrCreate','ReadWrite','None')
try {
    Write-Host "CAD worker v2 ready. Ctrl+C to stop."
    do {
        $file=Get-ChildItem -LiteralPath "$PSScriptRoot\Queue" -Filter *.json -File | Sort-Object Name | Select-Object -First 1
        if(!$file -and (Test-Path .\task.json)){$file=Get-Item .\task.json}
        if($file){
            $id=[guid]::NewGuid().ToString('N')
            $dir="$PSScriptRoot\runs\$id"
            [void][IO.Directory]::CreateDirectory($dir)
            [IO.File]::Move($file.FullName,"$dir\task.json")
            $r=[ordered]@{version='2.0.1';run=$id;id='';status='error';message=''}
            try {
                if((Get-Item "$dir\task.json").Length -gt 1048576){throw 'Task too large'}
                $t=Get-Content "$dir\task.json" -Raw -Encoding UTF8 | ConvertFrom-Json
                if($t.id -isnot [string] -or $t.id -notmatch '^[a-z0-9_-]{1,64}$' -or $t.action -isnot [string]){throw 'Invalid task'}
                $r.id=$t.id
                Write-Host "Running $($t.id)"
                switch -Exact ($t.action){
                    'geometry' {Invoke-Geometry}
                    'ping' {$r.message='pong'}
                    'cad_test' {Invoke-Drawing; $r.message='probe.dwg reopened and verified'}
                    default {throw 'Unknown action'}
                }
                $r.status='ok'
            } catch {$r.message=$_.Exception.Message}
            $json=$r | ConvertTo-Json
            $json | Set-Content "$dir\result.json" -Encoding UTF8
            $json | Set-Content "$dir\publish.tmp" -Encoding UTF8
            $dest="$PSScriptRoot\result.json"
            if([IO.File]::Exists($dest)){[IO.File]::Replace("$dir\publish.tmp",$dest,"$dir\previous.json")}else{[IO.File]::Move("$dir\publish.tmp",$dest)}
            Write-Host $json
        }
        if(!$Once){Start-Sleep -Seconds 1}
    } while(!$Once)
} finally {$lock.Dispose()}
