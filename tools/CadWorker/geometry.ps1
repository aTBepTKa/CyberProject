function ProjectFile($path){
    if($path -isnot [string] -or $path -notmatch '^[\p{L}\d_-][\p{L}\d _-]*(/[\p{L}\d_-][\p{L}\d _-]*)*\.dwg$'){throw 'Expected project-relative folder/name.dwg'}
    $full=Split-Path $PSScriptRoot
    foreach($part in $path.Split('/')){
        if($part -match '^(CadWorker|cad_probe_01|CON|NUL|PRN|AUX|COM\d|LPT\d)(\.|$)' -or $part.EndsWith(' ')){throw 'Reserved path'}
        $full=Join-Path $full $part
        if((Test-Path -LiteralPath $full) -and ((Get-Item -LiteralPath $full -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Link rejected'}
    }
    return $full
}
function Invoke-Geometry {
    $target=ProjectFile $t.output
    if(Test-Path -LiteralPath $target){throw 'Output already exists'}
    $src=$template
    if($null -ne $t.input){$src=ProjectFile $t.input}
    if($t.geometry -isnot [array] -or $t.geometry.Count -lt 1 -or $t.geometry.Count -gt 5000){throw 'Invalid geometry count'}
    $make=[Text.StringBuilder]::new()
    $check=[Text.StringBuilder]::new()
    foreach($row in $t.geometry){
        if($row -isnot [array] -or $row.Count -notin 3,4){throw 'Invalid primitive'}
        $v=foreach($n in $row){
            if($n -isnot [int] -and $n -isnot [long] -and $n -isnot [double]){throw 'Numeric values only'}
            if(!([math]::Abs([double]$n) -le 1e9)){throw 'Coordinate out of range'}
            ([double]$n).ToString('0.0#####',[cultureinfo]::InvariantCulture)
        }
        $a="($($v[0]) $($v[1]) 0.0)"
        if($v.Count -eq 3){
            if([double]$v[2] -le 0){throw 'Nonpositive radius'}
            $k='CIRCLE'; $code=40; $b=$v[2]
        }else{
            $k='LINE'; $code=11; $b="($($v[2]) $($v[3]) 0.0)"
            if($a -eq $b){throw 'Zero length'}
        }
        [void]$make.AppendLine("(entmake '((0 . `"$k`") (8 . `"CW_GEOMETRY`") (10 . $a) ($code . $b)))")
        [void]$check.AppendLine("(cwcheck `"$k`" '$a $code '$b)")
    }
    $sel='(setq ss (ssget "_X" (list (cons 8 "CW_GEOMETRY") (cons 410 "Model"))))'
    $create=@"
(setvar "TILEMODE" 1)
$sel
(if ss (progn (setq i (sslength ss)) (repeat i (entdel (ssname ss (setq i (1- i)))))))
(if (not (tblsearch "LAYER" "CW_GEOMETRY")) (entmake '((0 . "LAYER") (100 . "AcDbSymbolTableRecord") (100 . "AcDbLayerTableRecord") (2 . "CW_GEOMETRY") (70 . 0) (62 . 7) (6 . "Continuous"))))
$make
_.ZOOM
_E
_.QSAVE
(if (= 0 (getvar "DBMOD")) (princ (strcat "CW_SAVED" "_OK")))
_.QUIT
"@
    $verify=@"
$sel
(setq ok (and ss (= (sslength ss) $($t.geometry.Count))))
(defun cwcheck (k a code b / i e d hit) (if ok (progn (setq i (sslength ss)) (while (and (> i 0) (not hit)) (setq e (ssname ss (setq i (1- i))) d (entget e)) (if (and (= k (cdr (assoc 0 d))) (equal a (cdr (assoc 10 d)) 0.000001) (equal b (cdr (assoc code d)) 0.000001)) (setq hit e))) (if hit (ssdel hit ss) (setq ok nil)))) (princ))
$check
(if (and ok (= 0 (sslength ss))) (princ (strcat "CW_VERIFIED" "_OK")))
_.QUIT
"@
    $create=$create -replace '(\r?\n)+',"`r`n"
    $verify=$verify -replace '(\r?\n)+',"`r`n"
    $dwg="$dir\model.dwg"
    [IO.File]::Copy($src,$dwg)
    (Get-Item $dwg).IsReadOnly=$false
    Invoke-CadStep create $create 'CW_SAVED_OK'
    Invoke-CadStep verify $verify 'CW_VERIFIED_OK'
    [void][IO.Directory]::CreateDirectory((Split-Path $target))
    [IO.File]::Copy($dwg,$target)
    $r.message="Verified $($t.geometry.Count) objects: $target"
}
