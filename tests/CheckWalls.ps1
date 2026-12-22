param([Parameter(Mandatory)] [string]$TaskFile)
$ErrorActionPreference='Stop'
$t=Get-Content -LiteralPath $TaskFile -Raw -Encoding UTF8|ConvertFrom-Json
if($t.action -ne 'geometry' -or $t.id -notmatch '^[a-zA-Z0-9_-]{1,64}$'){throw 'Invalid task'}
# Two-storey facade contract in mm, independent of generated geometry.
$issues=@()
foreach($x in 0,8000){
    $segments=foreach($g in $t.geometry){
        if($g.Count -eq 4 -and $g[0] -eq $x -and $g[2] -eq $x){
            [pscustomobject]@{lo=[math]::Min([double]$g[1],[double]$g[3]);hi=[math]::Max([double]$g[1],[double]$g[3])}
        }
    }
    $end=0
    foreach($s in ($segments|Sort-Object lo)){
        if($s.lo -gt $end){$issues+="X=$x gap $end..$($s.lo)"}
        if($s.lo -lt $end){$issues+="X=$x overlap $($s.lo)..$([math]::Min([double]$end,$s.hi))"}
        if($s.hi -gt $end){$end=$s.hi}
    }
    if($end -ne 6000){$issues+="X=$x top=$end expected 6000"}
}
if($issues.Count){throw ($issues -join ', ')}
'PASS walls X=0,8000 Y=0..6000'
