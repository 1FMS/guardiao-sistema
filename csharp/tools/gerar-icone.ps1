# Gera src\Guardiao.App\guardiao.ico (escudo verde com visto) em 16/24/32/48/64/128/256 px.
param([string]$Saida = (Join-Path $PSScriptRoot '..\src\Guardiao.App\guardiao.ico'))
Add-Type -AssemblyName System.Drawing

function New-Escudo([int]$t) {
    $bmp = New-Object System.Drawing.Bitmap $t, $t
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $s = $t / 32.0
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddLine(16*$s, 1*$s, 29*$s, 5.5*$s)
    $p.AddLine(29*$s, 5.5*$s, 29*$s, 14*$s)
    $p.AddBezier(29*$s, 14*$s, 29*$s, 22*$s, 23*$s, 27.5*$s, 16*$s, 31*$s)
    $p.AddBezier(16*$s, 31*$s, 9*$s, 27.5*$s, 3*$s, 22*$s, 3*$s, 14*$s)
    $p.AddLine(3*$s, 14*$s, 3*$s, 5.5*$s)
    $p.CloseFigure()
    $g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(30,142,62))), $p)
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), (3.2*$s)
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'
    $pts = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF (9.5*$s),(16*$s)), (New-Object System.Drawing.PointF (14*$s),(20.5*$s)), (New-Object System.Drawing.PointF (22.5*$s),(11*$s)))
    $g.DrawLines($pen, $pts)
    $g.Dispose()
    return $bmp
}

$tamanhos = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($t in $tamanhos) { $b = New-Escudo $t; $ms = New-Object System.IO.MemoryStream; $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); ,$ms.ToArray() }

$out = New-Object System.IO.MemoryStream
$w = New-Object System.IO.BinaryWriter $out
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$tamanhos.Count)
$offset = 6 + 16 * $tamanhos.Count
for ($i = 0; $i -lt $tamanhos.Count; $i++) {
    $t = $tamanhos[$i]; $d = $pngs[$i]
    $w.Write([byte]($(if ($t -ge 256) { 0 } else { $t }))); $w.Write([byte]($(if ($t -ge 256) { 0 } else { $t })))
    $w.Write([byte]0); $w.Write([byte]0); $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$d.Length); $w.Write([uint32]$offset); $offset += $d.Length
}
foreach ($d in $pngs) { $w.Write($d) }
$w.Flush()
[System.IO.File]::WriteAllBytes((Resolve-Path (Split-Path $Saida)).Path + '\' + (Split-Path $Saida -Leaf), $out.ToArray())
"Icone gerado: $Saida"
