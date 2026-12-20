#requires -Version 5.1
<#
  Guardião de Arquivos — interface: ícone perto do relógio e uma janela simples, pensada para quem tem pouca
  prática com computador: início, procurar (por nome ou por palavras do texto), versões, arquivos apagados,
  configurações, tutorial e assistente de backup. O backup em si roda no serviço (servico.ps1).
#>
param(
    [string]$Dados = (Join-Path (Split-Path $PSScriptRoot) 'dados'),
    [switch]$Bandeja,
    [string]$Captura = ''      # uso interno/testes: salva imagens das telas nesta pasta e sai
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Import-Module (Join-Path $PSScriptRoot 'Guardiao.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'Busca.psm1') -Force -DisableNameChecking

$Dados = $Dados.TrimEnd('\')
$Programa = $PSScriptRoot
$ArqConfig = "$Dados\config.json"
$Logs = "$Dados\logs"
[IO.Directory]::CreateDirectory($Logs) | Out-Null

trap {
    try { [IO.File]::AppendAllText("$Logs\interface-falhas.log", "$(Get-Date -f s)  $($_.Exception)`r`n$($_.ScriptStackTrace)`r`n`r`n") } catch { }
    if (-not $Captura) { [Windows.Forms.MessageBox]::Show("O Guardião encontrou um erro e precisa fechar:`n`n$($_.Exception.Message)", 'Guardião de Arquivos', 'OK', 'Error') | Out-Null }
    exit 1
}

# ───────── instância única ─────────
$mutex = New-Object Threading.Mutex($false, (Get-GNomeMutex 'GuardiaoInterface' $Dados))
$evMostrar = New-Object Threading.EventWaitHandle($false, 'AutoReset', (Get-GNomeMutex 'GuardiaoMostrar' $Dados))
$evSair = New-Object Threading.EventWaitHandle($false, 'AutoReset', (Get-GNomeMutex 'GuardiaoSairInterface' $Dados))
if (-not $Captura) {
    $dono = $false
    try { $dono = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $dono = $true }
    if (-not $dono) { if (-not $Bandeja) { [void]$evMostrar.Set() }; exit 0 }
}

# Aparecer como "Guardião de Arquivos", com o escudo, e não como Windows PowerShell (antes de abrir qualquer janela).
if (-not $Captura) { [void](Set-GIdentidadeApp 'Guardiao.Arquivos' (Join-Path $PSScriptRoot 'guardiao.ico')) }
[Windows.Forms.Application]::EnableVisualStyles()
# Erro inesperado dentro de um clique ou desenho: registra e segue, sem a janela técnica do Windows.
[Windows.Forms.Application]::SetUnhandledExceptionMode('CatchException')
[Windows.Forms.Application]::add_ThreadException({
    try { [IO.File]::AppendAllText("$Logs\interface-falhas.log", "$(Get-Date -f s)  $($args[1].Exception)`r`n`r`n") } catch { }
})

# ═════════════════════════ visual ═════════════════════════
function New-Cor([int]$r, [int]$g, [int]$b) { [Drawing.Color]::FromArgb($r, $g, $b) }
$Cor = @{
    Fundo = New-Cor 244 245 247; Branco = [Drawing.Color]::White; Texto = New-Cor 26 26 26; Suave = New-Cor 60 64 67
    Azul = New-Cor 21 88 192; AzulEscuro = New-Cor 16 66 145; AzulClaro = New-Cor 232 240 254
    Verde = New-Cor 30 123 52; Laranja = New-Cor 154 74 0; LaranjaClaro = New-Cor 255 244 229
    Vermelho = New-Cor 179 38 30; VermelhoClaro = New-Cor 252 236 235
    Borda = New-Cor 138 143 150; BordaSuave = New-Cor 196 199 204; Linha = New-Cor 218 220 224; Grifo = New-Cor 255 229 138; Hover = New-Cor 241 243 244
}
$DiasSemana = 'Domingo', 'Segunda-feira', 'Terça-feira', 'Quarta-feira', 'Quinta-feira', 'Sexta-feira', 'Sábado'
$Pt = [Globalization.CultureInfo]::GetCultureInfo('pt-BR')

$script:Config = Read-GConfig $ArqConfig
$EscalaPorTamanho = @{ Normal = 1.0; Grande = 1.15; MuitoGrande = 1.3 }
$NomeTamanho = @{ Normal = 'Normal'; Grande = 'Grande'; MuitoGrande = 'Muito grande' }
$script:Escala = $EscalaPorTamanho[$script:Config.TamanhoLetra]
$script:Fontes = @{}
function Get-Fonte([double]$tamanho, [switch]$Negrito, [switch]$Sublinhado) {
    $k = "$tamanho|$Negrito|$Sublinhado|$script:Escala"
    if (-not $script:Fontes[$k]) {
        $estilo = if ($Sublinhado) { [Drawing.FontStyle]::Underline } else { [Drawing.FontStyle]::Regular }
        $script:Fontes[$k] = New-Object Drawing.Font($(if ($Negrito) { 'Segoe UI Semibold' } else { 'Segoe UI' }), [single]($tamanho * $script:Escala), $estilo)
    }
    $script:Fontes[$k]
}
function Get-Px([double]$px) { [int][math]::Round($px * $script:Escala) }
function New-Margem([int]$e, [int]$c, [int]$d, [int]$b) { New-Object Windows.Forms.Padding (Get-Px $e), (Get-Px $c), (Get-Px $d), (Get-Px $b) }

$TextoEstado = @{ EmDia = 'Protegido'; Copiando = 'Copiando'; DiscoAusente = 'Esperando o disco'; OrigemAusente = 'Pasta não encontrada'
                  Pausado = 'Pausado'; Erro = 'Precisa de atenção'; Parado = 'Desativado'; SemServico = 'Parado' }
function Get-CorEstado([string]$e) {
    switch ($e) { 'EmDia' { $Cor.Verde } 'Copiando' { $Cor.Azul } { $_ -in 'DiscoAusente', 'OrigemAusente', 'Pausado' } { $Cor.Laranja }
                  { $_ -in 'Erro', 'SemServico' } { $Cor.Vermelho } default { $Cor.Suave } }
}
function Get-FundoEstado([string]$e) {
    switch ($e) { { $_ -in 'DiscoAusente', 'OrigemAusente', 'Pausado' } { $Cor.LaranjaClaro } { $_ -in 'Erro', 'SemServico' } { $Cor.VermelhoClaro } default { $Cor.Branco } }
}

function New-Escudo([int]$t, [string]$estado) {
    $bmp = New-Object Drawing.Bitmap $t, $t
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $s = $t / 32.0
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $p.AddLine(16 * $s, 1 * $s, 29 * $s, 5.5 * $s); $p.AddLine(29 * $s, 5.5 * $s, 29 * $s, 14 * $s)
    $p.AddBezier(29 * $s, 14 * $s, 29 * $s, 22 * $s, 23 * $s, 27.5 * $s, 16 * $s, 31 * $s)
    $p.AddBezier(16 * $s, 31 * $s, 9 * $s, 27.5 * $s, 3 * $s, 22 * $s, 3 * $s, 14 * $s)
    $p.AddLine(3 * $s, 14 * $s, 3 * $s, 5.5 * $s); $p.CloseFigure()
    $b = New-Object Drawing.SolidBrush (Get-CorEstado $estado); $g.FillPath($b, $p); $b.Dispose()
    $c = New-Object Drawing.Pen ([Drawing.Color]::White), ([single](3.2 * $s))
    $c.StartCap = 'Round'; $c.EndCap = 'Round'; $c.LineJoin = 'Round'
    switch ($estado) {
        { $_ -in 'EmDia', 'Parado' } { $g.DrawLines($c, [Drawing.PointF[]]@((New-Object Drawing.PointF ([single](9.5 * $s)), ([single](16 * $s))), (New-Object Drawing.PointF ([single](14 * $s)), ([single](20.5 * $s))), (New-Object Drawing.PointF ([single](22.5 * $s)), ([single](11 * $s))))) }
        'Copiando' {
            $g.DrawArc($c, [single](9 * $s), [single](8.5 * $s), [single](14 * $s), [single](14 * $s), 200, 250)
            $g.DrawLines($c, [Drawing.PointF[]]@((New-Object Drawing.PointF ([single](9 * $s)), ([single](9.5 * $s))), (New-Object Drawing.PointF ([single](9.5 * $s)), ([single](14 * $s))), (New-Object Drawing.PointF ([single](14 * $s)), ([single](13 * $s)))))
        }
        'Pausado' { $g.DrawLine($c, [single](12.5 * $s), [single](10 * $s), [single](12.5 * $s), [single](21 * $s)); $g.DrawLine($c, [single](19.5 * $s), [single](10 * $s), [single](19.5 * $s), [single](21 * $s)) }
        default {
            $g.DrawLine($c, [single](16 * $s), [single](8.5 * $s), [single](16 * $s), [single](17.5 * $s))
            $g.FillEllipse([Drawing.Brushes]::White, [single](14.2 * $s), [single](20.5 * $s), [single](3.6 * $s), [single](3.6 * $s))
        }
    }
    $c.Dispose(); $p.Dispose(); $g.Dispose()
    $bmp
}
$script:CacheImagens = @{}
function Get-Escudo([int]$t, [string]$estado) { $k = "e|$t|$estado"; if (-not $script:CacheImagens[$k]) { $script:CacheImagens[$k] = New-Escudo $t $estado }; $script:CacheImagens[$k] }
$Icones = @{}
function Get-IconeJanela([string]$estado) {
    if (-not $Icones[$estado]) { $Icones[$estado] = [Drawing.Icon]::FromHandle((New-Escudo 32 $estado).GetHicon()) }
    $Icones[$estado]
}

# Ícones de traço (desenhados numa grade 24×24), para não depender de arquivos de imagem.
function Get-Icone([string]$tipo, [int]$tam, [Drawing.Color]$corTraco) {
    $k = "i|$tipo|$tam|$($corTraco.ToArgb())"
    if ($script:CacheImagens[$k]) { return $script:CacheImagens[$k] }
    $bmp = New-Object Drawing.Bitmap $tam, $tam
    $g = [Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = 'AntiAlias'
    $s = $tam / 24.0
    $pen = New-Object Drawing.Pen $corTraco, ([single]([math]::Max(1.5, 2 * $s))); $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'
    $linhas = {   # x1,y1,x2,y2,... formando uma polilinha
        param([double[]]$xy)
        $pts = for ($i = 0; $i -lt $xy.Length; $i += 2) { New-Object Drawing.PointF ([single]($xy[$i] * $s)), ([single]($xy[$i + 1] * $s)) }
        $g.DrawLines($pen, [Drawing.PointF[]]$pts)
    }
    $circulo = { param($cx, $cy, $r) $g.DrawEllipse($pen, [single](($cx - $r) * $s), [single](($cy - $r) * $s), [single](2 * $r * $s), [single](2 * $r * $s)) }
    $ponto = { param($cx, $cy) $b = New-Object Drawing.SolidBrush $corTraco; $g.FillEllipse($b, [single](($cx - 1.3) * $s), [single](($cy - 1.3) * $s), [single](2.6 * $s), [single](2.6 * $s)); $b.Dispose() }
    switch ($tipo) {
        'busca' { & $circulo 10.5 10.5 6.5; & $linhas @(15.5, 15.5, 21, 21) }
        'lixeira' { & $linhas @(4, 7, 20, 7); & $linhas @(9, 7, 9, 4, 15, 4, 15, 7); & $linhas @(6, 7, 7, 20, 17, 20, 18, 7); & $linhas @(10, 11, 10, 16); & $linhas @(14, 11, 14, 16) }
        'ajuda' { & $circulo 12 12 9; $g.DrawArc($pen, [single](9.5 * $s), [single](6.5 * $s), [single](5 * $s), [single](5 * $s), 180, 250); & $linhas @(12, 11.6, 12, 13.5); & $ponto 12 17 }
        'engrenagem' { & $circulo 12 12 3; foreach ($a in 0, 45, 90, 135, 180, 225, 270, 315) { $r = $a * [math]::PI / 180; & $linhas @((12 + 6 * [math]::Cos($r)), (12 + 6 * [math]::Sin($r)), (12 + 9.5 * [math]::Cos($r)), (12 + 9.5 * [math]::Sin($r))) } }
        'pasta' { & $linhas @(3, 6, 10, 6, 12, 8, 21, 8, 21, 19, 3, 19, 3, 6) }
        'documento' { & $linhas @(6, 2, 14, 2, 19, 7, 19, 22, 6, 22, 6, 2); & $linhas @(14, 2, 14, 7, 19, 7); & $linhas @(9, 13, 16, 13); & $linhas @(9, 17, 16, 17) }
        'imagem' { & $linhas @(3, 5, 21, 5, 21, 19, 3, 19, 3, 5); & $circulo 9 10 1.8; & $linhas @(21, 16, 16, 11, 8, 19) }
        'voltar' { & $linhas @(15, 5, 8, 12, 15, 19) }
        'subir' { & $linhas @(5, 13, 12, 6, 19, 13); & $linhas @(12, 6, 12, 20) }
        'certo' { & $linhas @(5, 12.5, 10, 17, 19, 7) }
        'alerta' { & $circulo 12 12 9; & $linhas @(12, 7.5, 12, 13); & $ponto 12 16.5 }
        'mais' { & $linhas @(12, 5, 12, 19); & $linhas @(5, 12, 19, 12) }
        'pausa' { & $linhas @(9, 6, 9, 18); & $linhas @(15, 6, 15, 18) }
        'conferir' { $g.DrawArc($pen, [single](5 * $s), [single](5 * $s), [single](14 * $s), [single](14 * $s), 200, 250); & $linhas @(5, 6, 5.5, 10.5, 10, 9.5) }
    }
    $pen.Dispose(); $g.Dispose()
    $script:CacheImagens[$k] = $bmp
    $bmp
}
function Get-IconeArquivo([string]$nome) {
    if ([IO.Path]::GetExtension($nome).ToLowerInvariant() -in '.jpg', '.jpeg', '.png', '.gif', '.bmp', '.tif', '.tiff', '.heic', '.webp') { 'imagem' } else { 'documento' }
}

function New-Retangulo([Drawing.Rectangle]$r, [int]$raio) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $d = [math]::Max(1, $raio * 2)
    $p.AddArc($r.X, $r.Y, $d, $d, 180, 90); $p.AddArc($r.Right - $d, $r.Y, $d, $d, 270, 90)
    $p.AddArc($r.Right - $d, $r.Bottom - $d, $d, $d, 0, 90); $p.AddArc($r.X, $r.Bottom - $d, $d, $d, 90, 90); $p.CloseFigure()
    $p
}
$FmtLinha = [Windows.Forms.TextFormatFlags]'Left, VerticalCenter, SingleLine, EndEllipsis, NoPrefix, NoPadding'
$FmtTexto = [Windows.Forms.TextFormatFlags]'Left, Top, WordBreak, NoPrefix'

# ───────── controles com o visual do Guardião ─────────
function New-Rotulo([string]$texto, [double]$tamanho = 12, $corTexto = $Cor.Texto, [switch]$Negrito, [int]$largura = 0) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $texto; $l.Font = Get-Fonte $tamanho -Negrito:$Negrito; $l.ForeColor = $corTexto; $l.AutoSize = $true; $l.UseMnemonic = $false
    $l.Margin = New-Margem 0 4 0 4
    if ($largura) { $l.MaximumSize = New-Object Drawing.Size (Get-Px $largura), 0 }
    $l
}

# $tipo: Principal (azul cheio) | Perigo (vermelho cheio: não tem volta) | Contorno (borda azul) | Normal (borda cinza) | Link (só texto sublinhado)
function New-Botao([string]$texto, [string]$tipo = 'Normal', [string]$icone = '') {
    $b = New-Object Windows.Forms.Button
    $b.Text = $texto; $b.UseMnemonic = $false; $b.AutoSize = $true; $b.AutoSizeMode = 'GrowAndShrink'
    $b.Font = if ($tipo -eq 'Link') { Get-Fonte 12 -Sublinhado } else { Get-Fonte 13 -Negrito:($tipo -in 'Principal', 'Perigo', 'Contorno') }
    $b.MinimumSize = New-Object Drawing.Size (Get-Px 48), (Get-Px $(if ($tipo -eq 'Link') { 40 } else { 48 }))
    $b.Padding = New-Margem 12 0 12 0; $b.Margin = New-Margem 0 4 10 4
    $b.FlatStyle = 'Flat'; $b.Cursor = [Windows.Forms.Cursors]::Hand; $b.TextAlign = 'MiddleCenter'
    $b.FlatAppearance.BorderSize = 2
    switch ($tipo) {
        'Principal' { $b.BackColor = $Cor.Azul; $b.ForeColor = $Cor.Branco; $b.FlatAppearance.BorderColor = $Cor.Azul; $b.FlatAppearance.MouseOverBackColor = $Cor.AzulEscuro }
        'Perigo' { $b.BackColor = $Cor.Vermelho; $b.ForeColor = $Cor.Branco; $b.FlatAppearance.BorderColor = $Cor.Vermelho; $b.FlatAppearance.MouseOverBackColor = New-Cor 140 29 23 }
        'Contorno' { $b.BackColor = $Cor.Branco; $b.ForeColor = $Cor.Azul; $b.FlatAppearance.BorderColor = $Cor.Azul; $b.FlatAppearance.MouseOverBackColor = $Cor.AzulClaro }
        'Link' { $b.BackColor = $Cor.Fundo; $b.ForeColor = $Cor.Azul; $b.FlatAppearance.BorderSize = 0; $b.FlatAppearance.MouseOverBackColor = $Cor.Hover; $b.Padding = New-Margem 4 0 4 0 }
        default { $b.BackColor = $Cor.Branco; $b.ForeColor = $Cor.Texto; $b.FlatAppearance.BorderColor = $Cor.Borda; $b.FlatAppearance.MouseOverBackColor = $Cor.Hover }
    }
    if ($icone) { $b.Image = Get-Icone $icone (Get-Px 22) $b.ForeColor; $b.ImageAlign = 'MiddleLeft'; $b.TextImageRelation = 'ImageBeforeText' }
    $b
}

function New-Fila([string]$direcao = 'LeftToRight') {
    $f = New-Object Windows.Forms.FlowLayoutPanel
    $f.FlowDirection = $direcao; $f.WrapContents = ($direcao -eq 'LeftToRight'); $f.AutoSize = $true; $f.AutoSizeMode = 'GrowAndShrink'
    $f.Margin = New-Object Windows.Forms.Padding 0; $f.BackColor = [Drawing.Color]::Transparent
    $f
}

# Tabela: $colunas = lista de 'Auto' | 'P<percentual>' | 'A<pixels>'.
function New-Grade([string[]]$colunas = @('P100')) {
    $t = New-Object Windows.Forms.TableLayoutPanel
    $t.ColumnCount = $colunas.Count; $t.RowCount = 0; $t.Margin = New-Object Windows.Forms.Padding 0; $t.BackColor = [Drawing.Color]::Transparent
    foreach ($c in $colunas) {
        $cs = if ($c -eq 'Auto') { New-Object Windows.Forms.ColumnStyle 'AutoSize' }
              elseif ($c.StartsWith('P')) { New-Object Windows.Forms.ColumnStyle 'Percent', ([single]$c.Substring(1)) }
              else { New-Object Windows.Forms.ColumnStyle 'Absolute', ([single](Get-Px ([int]$c.Substring(1)))) }
        [void]$t.ColumnStyles.Add($cs)
    }
    $t
}
# Acrescenta uma linha a uma tabela de 1 coluna. $altura: 'Auto' | 'P<percentual>' | 'A<pixels>'
function Add-Linha($grade, $controle, [string]$altura = 'Auto') {
    $rs = if ($altura -eq 'Auto') { New-Object Windows.Forms.RowStyle 'AutoSize' }
          elseif ($altura.StartsWith('P')) { New-Object Windows.Forms.RowStyle 'Percent', ([single]$altura.Substring(1)) }
          else { New-Object Windows.Forms.RowStyle 'Absolute', ([single](Get-Px ([int]$altura.Substring(1)))) }
    [void]$grade.RowStyles.Add($rs)
    $grade.RowCount = $grade.RowStyles.Count
    $grade.Controls.Add($controle, 0, $grade.RowCount - 1)
}

# Cartão com borda desenhada (cor em .Tag.Borda; espessura em .Tag.Espessura).
function New-Cartao($fundo = $Cor.Branco, $borda = $Cor.BordaSuave, [int]$espessura = 1, [string[]]$colunas = @('P100')) {
    $c = New-Grade $colunas
    $c.BackColor = $fundo; $c.Padding = New-Margem 20 16 20 16; $c.Dock = 'Fill'; $c.AutoSize = $true; $c.AutoSizeMode = 'GrowAndShrink'
    $c.Tag = @{ Borda = $borda; Espessura = $espessura }
    $c.Add_Paint({
        $t = $this.Tag; $w = [math]::Max(1, $t.Espessura)
        $p = New-Object Drawing.Pen $t.Borda, ([single]$w)
        $_.Graphics.DrawRectangle($p, [int]($w / 2), [int]($w / 2), $this.Width - $w, $this.Height - $w); $p.Dispose()
    })
    $c
}

function Format-Numero([int64]$n) { $n.ToString('N0', $Pt) }
function Format-Quando($d) {
    if (-not $d) { return 'ainda não' }
    $d = [datetime]$d; $s = ((Get-Date) - $d).TotalSeconds
    if ($s -lt 60) { 'agora há pouco' } elseif ($s -lt 3600) { "há $([int][math]::Floor($s / 60)) min" }
    elseif ($d.Date -eq (Get-Date).Date) { 'hoje às ' + $d.ToString('HH:mm') }
    elseif ($d.Date -eq (Get-Date).Date.AddDays(-1)) { 'ontem às ' + $d.ToString('HH:mm') }
    else { 'em ' + $d.ToString('dd/MM/yyyy') + ' às ' + $d.ToString('HH:mm') }
}
# "Hoje, às 10:12" · "Ontem, às 16:40" · "Segunda-feira, 15/12, às 09:05" · "02/12/2026, às 18:30"
function Format-DataFalada([datetime]$d) {
    $hoje = (Get-Date).Date; $h = $d.ToString('HH:mm')
    if ($d.Date -eq $hoje) { "Hoje, às $h" }
    elseif ($d.Date -eq $hoje.AddDays(-1)) { "Ontem, às $h" }
    elseif ($d.Date -gt $hoje.AddDays(-7)) { "$($DiasSemana[[int]$d.DayOfWeek]), $($d.ToString('dd/MM')), às $h" }
    else { "$($d.ToString('dd/MM/yyyy')), às $h" }
}
function Format-Ha([datetime]$d) {
    $dias = [int][math]::Floor(((Get-Date).Date - $d.Date).TotalDays)
    if ($dias -le 0) { $h = [int][math]::Floor(((Get-Date) - $d).TotalHours); if ($h -lt 1) { 'Há poucos minutos' } elseif ($h -eq 1) { 'Há 1 hora' } else { "Há $h horas" } }
    elseif ($dias -eq 1) { 'Há 1 dia' } elseif ($dias -lt 60) { "Há $dias dias" }
    elseif ($dias -lt 730) { "Há $([int][math]::Floor($dias / 30)) meses" } else { "Há $([int][math]::Floor($dias / 365)) anos" }
}
function Format-DiaApagado($dia) {
    if (-not $dia) { return '' }
    $dia = ([datetime]$dia).Date
    if ($dia -eq (Get-Date).Date) { 'hoje' } elseif ($dia -eq (Get-Date).Date.AddDays(-1)) { 'ontem' } else { 'em ' + $dia.ToString('dd/MM/yyyy') }
}
function Format-Onde([string]$backup, [string]$rel) {
    $pasta = [IO.Path]::GetDirectoryName($rel)
    if ($pasta) { "$backup › " + ($pasta -replace '\\', ' › ') } else { $backup }
}

# Janela de mensagem com letra grande. Devolve o texto do botão clicado ($null se fechou no X).
# -Perigo: o primeiro botão faz algo sem volta; ele fica vermelho e o Enter escolhe o último (o seguro).
function Show-Dialogo([string]$titulo, [string]$texto, [string[]]$botoes = @('OK'), [string]$tipo = 'Info', [switch]$Perigo) {
    $dono = [Windows.Forms.Form]::ActiveForm
    if (-not $dono -and $Janela -and $Janela.Visible) { $dono = $Janela }
    $f = New-Object Windows.Forms.Form
    $f.Text = 'Guardião de Arquivos'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.BackColor = $Cor.Branco; $f.AutoSize = $true; $f.AutoSizeMode = 'GrowAndShrink'; $f.Icon = Get-IconeJanela 'EmDia'
    $f.StartPosition = if ($dono) { 'CenterParent' } else { 'CenterScreen' }
    $g = New-Grade @('Auto', 'Auto'); $g.AutoSize = $true; $g.Padding = New-Margem 28 24 28 20
    $ic = switch ($tipo) { 'Alerta' { Get-Icone 'alerta' (Get-Px 40) $Cor.Laranja } 'Ok' { Get-Icone 'certo' (Get-Px 40) $Cor.Verde } default { Get-Icone 'ajuda' (Get-Px 40) $Cor.Azul } }
    $pic = New-Object Windows.Forms.PictureBox; $pic.Image = $ic; $pic.Size = New-Object Drawing.Size (Get-Px 40), (Get-Px 40); $pic.Margin = New-Margem 0 4 18 0
    $txt = New-Fila 'TopDown'
    if ($titulo) { $txt.Controls.Add((New-Rotulo $titulo 16 $Cor.Texto -Negrito -largura 540)) }
    if ($texto) { $txt.Controls.Add((New-Rotulo $texto 13 $Cor.Texto -largura 540)) }
    $fila = New-Fila; $fila.Margin = New-Margem 0 18 0 0
    $padrao = $null
    for ($i = 0; $i -lt $botoes.Count; $i++) {
        $b = New-Botao $botoes[$i] $(if ($i -gt 0) { 'Normal' } elseif ($Perigo) { 'Perigo' } else { 'Principal' })
        $b.Add_Click({ $this.FindForm().Tag = $this.Text; $this.FindForm().Close() })
        $fila.Controls.Add($b)
        $ultimo = $i -eq $botoes.Count - 1
        if (($i -eq 0 -and -not $Perigo) -or ($ultimo -and $Perigo)) { $f.AcceptButton = $b; $padrao = $b }
        if ($ultimo -and $botoes.Count -gt 1) { $f.CancelButton = $b }
    }
    $g.Controls.Add($pic, 0, 0); $g.Controls.Add($txt, 1, 0); $g.Controls.Add($fila, 1, 1)
    $f.Controls.Add($g)
    if ($padrao) { $f.ActiveControl = $padrao }
    if ($dono) { [void]$f.ShowDialog($dono) } else { [void]$f.ShowDialog() }
    $r = $f.Tag; $f.Dispose(); $r
}
function Show-Ajuda([string]$titulo, [string]$texto) { [void](Show-Dialogo $titulo $texto @('Entendi') 'Pergunta') }

# ═════════════════════════ dados ═════════════════════════
$script:Estado = $null
$script:EstadoEm = [datetime]::MinValue
$script:Inicio = Get-Date
function Save-Config { Save-GConfig $script:Config $ArqConfig; $script:ConfigEm = [IO.File]::GetLastWriteTimeUtc($ArqConfig) }
function Get-EstadoPerfil([string]$id) { if ($script:Estado) { foreach ($p in @($script:Estado.Perfis)) { if ($p.Id -eq $id) { return $p } } } }
function Get-NomeDisco($p) { if ($p.DestinoRotulo) { $p.DestinoRotulo } elseif ($p.DestinoUltimaLetra) { 'disco ' + $p.DestinoUltimaLetra.TrimEnd('\') } else { 'disco de backup' } }
function Test-ServicoVivo { $script:Estado -and $script:Estado.Atualizado -and ((Get-Date) - [datetime]$script:Estado.Atualizado).TotalSeconds -lt 45 }

function Get-EstadoGeral {
    $perfis = @($script:Config.Perfis)
    if ($perfis.Count -eq 0) { return @{ Estado = 'Parado'; Titulo = 'Vamos proteger seus arquivos'; Texto = 'Ainda não há nenhuma pasta protegida. Clique em "Proteger uma pasta" para começar.'; Resumo = ''; Acao = 'Novo' } }
    if (-not (Test-ServicoVivo)) {
        if (((Get-Date) - $script:Inicio).TotalSeconds -lt 30) { return @{ Estado = 'Copiando'; Titulo = 'Iniciando…'; Texto = 'Preparando o backup automático. É só um instante.'; Resumo = ''; Acao = '' } }
        return @{ Estado = 'SemServico'; Titulo = 'O backup automático não está funcionando'; Texto = 'Tentando ligar de novo… Se continuar assim, reinicie o computador.'; Resumo = ''; Acao = '' }
    }
    $lista = @($script:Estado.Perfis)
    $estados = @($lista | ForEach-Object { $_.Estado })
    $pior = 'EmDia'
    foreach ($o in 'Erro', 'DiscoAusente', 'OrigemAusente', 'Pausado', 'Copiando', 'EmDia', 'Parado') { if ($o -in $estados) { $pior = $o; break } }
    $e = @($lista | Where-Object { $_.Estado -eq $pior })[0]
    $p = if ($e) { @($perfis | Where-Object { $_.Id -eq $e.Id })[0] } else { $null }
    $nome = if ($e) { $e.Nome } else { '' }
    $disco = if ($p) { Get-NomeDisco $p } else { 'disco de backup' }
    $qtd = if ($perfis.Count -eq 1) { '1 backup' } else { "$($perfis.Count) backups" }
    [int64]$arqs = 0; foreach ($x in $lista) { if ($x.Arquivos) { $arqs += [int64]$x.Arquivos } }
    $resumo = $qtd + $(if ($arqs) { ' · ' + (Format-Numero $arqs) + ' arquivos guardados' } else { '' })
    switch ($pior) {
        'EmDia' {
            $copia = @($lista | Where-Object { $_.UltimaCopia } | ForEach-Object { [datetime]$_.UltimaCopia } | Sort-Object) | Select-Object -Last 1
            $conf = @($lista | Where-Object { $_.UltimaVarredura } | ForEach-Object { [datetime]$_.UltimaVarredura } | Sort-Object) | Select-Object -Last 1
            $t = if ($copia) { "A última cópia foi feita $(Format-Quando $copia)." } else { "Tudo foi conferido $(Format-Quando $conf)." }
            $discos = @($perfis | ForEach-Object { Get-NomeDisco $_ } | Select-Object -Unique)
            $t += if ($discos.Count -eq 1) { " O $($discos[0]) está conectado." } else { ' Os discos de backup estão conectados.' }
            @{ Estado = 'EmDia'; Titulo = 'Seus arquivos estão protegidos'; Texto = $t; Resumo = $resumo; Acao = '' }
        }
        'Copiando' { @{ Estado = 'Copiando'; Titulo = 'Copiando suas alterações…'; Texto = "$($nome): é só esperar. Você pode continuar usando o computador."; Resumo = $resumo; Acao = '' } }
        'Pausado' { @{ Estado = 'Pausado'; Titulo = 'O backup está pausado'; Texto = "$($e.Detalhe). Para voltar agora, clique em Retomar."; Resumo = $resumo; Acao = 'Retomar' } }
        'DiscoAusente' {
            $t = "O backup de $nome continua quando ele for conectado. Nada se perde enquanto isso."
            if ($e.DiscoVistoEm) { $d = [int][math]::Floor(((Get-Date) - [datetime]$e.DiscoVistoEm).TotalDays); if ($d -ge 1) { $t = "Ele não é conectado há $d $(if ($d -eq 1) { 'dia' } else { 'dias' }). " + $t } }
            @{ Estado = 'DiscoAusente'; Titulo = "Conecte o $disco"; Texto = $t; Resumo = $resumo; Acao = '' }
        }
        'OrigemAusente' { @{ Estado = 'OrigemAusente'; Titulo = 'Uma pasta protegida não foi encontrada'; Texto = "$($nome): a pasta $($p.Origem) não existe mais neste computador. Peça ajuda a quem instalou o Guardião."; Resumo = $resumo; Acao = '' } }
        'Erro' {
            if ("$($e.Detalhe)" -like '*cheio*') { @{ Estado = 'Erro'; Titulo = 'O disco de backup está cheio'; Texto = 'Nada foi apagado. Abra "Arquivos apagados" e use "Liberar espaço", ou peça ajuda.'; Resumo = $resumo; Acao = '' } }
            else { @{ Estado = 'Erro'; Titulo = 'O Guardião precisa de atenção'; Texto = "$($nome): $($e.Detalhe)"; Resumo = $resumo; Acao = '' } }
        }
        default { @{ Estado = 'Parado'; Titulo = 'Os backups estão desativados'; Texto = 'Peça ajuda a quem instalou o Guardião.'; Resumo = $resumo; Acao = '' } }
    }
}

function Send-Comando([string]$acao, [string]$perfil = '', [int]$minutos = 0) { Send-GComando $Dados $acao $perfil $minutos }

function Set-InicioComWindows([bool]$ligar) {
    foreach ($q in 'Servico', 'Bandeja') {
        $n = Get-GNomeTarefa $q
        if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) {
            if ($ligar) { Enable-ScheduledTask -TaskName $n | Out-Null } else { Disable-ScheduledTask -TaskName $n | Out-Null }
        }
    }
    $script:Config.IniciarComWindows = $ligar; Save-Config
}

# Backups com o disco conectado, prontos para procurar/recuperar; e os nomes dos que estão sem disco.
function Get-Alvos {
    $alvos = New-Object System.Collections.Generic.List[object]; $aus = New-Object System.Collections.Generic.List[string]
    foreach ($p in @($script:Config.Perfis)) {
        $b = $null; try { $b = Resolve-GBase $p } catch { }
        if ($b) { $alvos.Add(@{ Nome = $p.Nome; Ctx = (New-GContexto $p $b $Logs) }) } else { $aus.Add($p.Nome) }
    }
    @{ Alvos = $alvos.ToArray(); Ausentes = $aus.ToArray() }
}
function Get-TextoAusentes([string[]]$ausentes) {
    if (-not $ausentes.Count) { return '' }
    if ($ausentes.Count -eq 1) { " O disco do backup ""$($ausentes[0])"" não está conectado: os arquivos dele não aparecem aqui." }
    else { " Os discos dos backups $($ausentes -join ', ') não estão conectados: os arquivos deles não aparecem aqui." }
}

function Get-TextoTipos($p) {
    $exts = @($p.Extensoes | ForEach-Object { Format-GExtensao $_ })
    if (-not $exts.Count) { return 'todos os arquivos' }
    $grupos = Get-GGrupos; $nomes = @(); $cobertas = @()
    foreach ($g in $grupos.Keys) { if (@($grupos[$g] | Where-Object { $_ -in $exts }).Count -eq $grupos[$g].Count) { $nomes += ($g -replace ' \(.*$', '').ToLower(); $cobertas += $grupos[$g] } }
    $resto = @($exts | Where-Object { $_ -notin $cobertas })
    (@($nomes) + @($resto | Select-Object -First 3)) -join ', '
}

# Item de lista: um objeto com os dados e um texto que o leitor de tela fala.
$ToStringFalado = { $this.Falado }
function New-ItemLista([hashtable]$dados, [string]$falado) {
    $dados.Falado = $falado
    $o = [pscustomobject]$dados
    $o | Add-Member -MemberType ScriptMethod -Name ToString -Value $ToStringFalado -Force
    $o
}

# Buscas em segundo plano que ainda não terminaram quando deixaram de interessar: o relógio de 2 s as fecha depois.
$script:TarefasSoltas = New-Object System.Collections.Generic.List[object]
function Close-Tarefa($t) {
    if (-not $t -or -not $t.PS) { return }
    if ($t.H.IsCompleted) { try { [void]$t.PS.EndInvoke($t.H) } catch { }; $t.PS.Dispose() } else { $script:TarefasSoltas.Add($t) }
}
function Clear-TarefasSoltas {
    for ($i = $script:TarefasSoltas.Count - 1; $i -ge 0; $i--) {
        $t = $script:TarefasSoltas[$i]
        if ($t.H.IsCompleted) { try { [void]$t.PS.EndInvoke($t.H) } catch { }; $t.PS.Dispose(); $script:TarefasSoltas.RemoveAt($i) }
    }
}

# ═════════════════════════ janela principal e navegação ═════════════════════════
$Janela = New-Object Windows.Forms.Form
$Janela.Text = 'Guardião de Arquivos'; $Janela.StartPosition = 'CenterScreen'; $Janela.BackColor = $Cor.Fundo; $Janela.Icon = Get-IconeJanela 'EmDia'
$Janela.KeyPreview = $true
function Set-TamanhoJanela {
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $Janela.MinimumSize = New-Object Drawing.Size ([math]::Min(760, $area.Width)), ([math]::Min(560, $area.Height))
    $Janela.Size = New-Object Drawing.Size ([math]::Min((Get-Px 1040), $area.Width)), ([math]::Min((Get-Px 820), $area.Height))
}
Set-TamanhoJanela
$Conteudo = New-Object Windows.Forms.Panel; $Conteudo.Dock = 'Fill'; $Conteudo.AutoScroll = $true; $Conteudo.BackColor = $Cor.Fundo
$Janela.Controls.Add($Conteudo)

$script:Tela = $null   # @{ Nome; Painel; AoSair; Atualizar; Foco }
function Show-Tela([string]$nome) {
    if ($script:Tela -and $script:Tela.AoSair) { try { & $script:Tela.AoSair } catch { } }
    $Conteudo.SuspendLayout()
    foreach ($c in @($Conteudo.Controls)) { $Conteudo.Controls.Remove($c); $c.Dispose() }
    $Conteudo.AutoScrollPosition = New-Object Drawing.Point 0, 0
    $t = switch ($nome) { 'Procurar' { New-TelaProcurar } 'Apagados' { New-TelaApagados } 'Configuracoes' { New-TelaConfiguracoes } default { New-TelaInicio } }
    $t.Nome = $nome
    $Conteudo.Controls.Add($t.Painel)
    $Conteudo.ResumeLayout($true)
    $script:Tela = $t
    if ($t.Atualizar) { & $t.Atualizar $true }
    if ($t.Foco) { [void]$t.Foco.Focus() }
}
$Janela.Add_KeyDown({ if ($_.KeyCode -eq 'Escape' -and $script:Tela -and $script:Tela.Nome -ne 'Inicio') { Show-Tela 'Inicio'; $_.Handled = $true } })

# Moldura comum: cabeçalho (Voltar + título + Ajuda) e uma tabela de 1 coluna para o conteúdo.
# -Rolar: a tela cresce para baixo e a janela rola; senão a linha 'P100' ocupa o espaço que sobra.
function New-Moldura([string]$titulo, [string]$ajudaTitulo, [string]$ajudaTexto, [switch]$Rolar) {
    $g = New-Grade @('P100')
    $g.Padding = New-Margem 40 20 40 20; $g.BackColor = $Cor.Fundo
    if ($Rolar) { $g.Dock = 'Top'; $g.AutoSize = $true; $g.AutoSizeMode = 'GrowAndShrink' } else { $g.Dock = 'Fill' }
    $cab = New-Grade @('Auto', 'P100', 'Auto'); $cab.AutoSize = $true; $cab.Dock = 'Fill'; $cab.Margin = New-Margem 0 0 0 8
    $bVoltar = New-Botao 'Voltar ao início' 'Normal' 'voltar'
    $bVoltar.Add_Click({ Show-Tela 'Inicio' })
    $lt = New-Rotulo $titulo 22 $Cor.Texto -Negrito; $lt.Anchor = 'Left'; $lt.Margin = New-Margem 12 0 0 0
    $bAjuda = New-Botao 'Ajuda desta tela' 'Contorno' 'ajuda'
    $bAjuda.Tag = @{ T = $ajudaTitulo; X = $ajudaTexto }
    $bAjuda.Add_Click({ Show-Ajuda $this.Tag.T $this.Tag.X })
    $cab.Controls.Add($bVoltar, 0, 0); $cab.Controls.Add($lt, 1, 0); $cab.Controls.Add($bAjuda, 2, 0)
    Add-Linha $g $cab
    $g
}

# ═════════════════════════ tela: início ═════════════════════════
# Botão grande com ícone, título e explicação (desenhado aqui, mas continua sendo um botão de verdade).
function New-BotaoGrande([string]$titulo, [string]$descricao, [string]$icone, [switch]$Principal) {
    $b = New-Object Windows.Forms.Button
    $b.Text = ''; $b.AccessibleName = $titulo; $b.AccessibleDescription = $descricao
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.Cursor = [Windows.Forms.Cursors]::Hand
    $b.Dock = 'Fill'; $b.Margin = New-Margem 0 0 18 0; $b.BackColor = $Cor.Fundo
    $b.Tag = @{ Titulo = $titulo; Desc = $descricao; Icone = $icone; Principal = [bool]$Principal; Sobre = $false }
    $b.Add_MouseEnter({ $this.Tag.Sobre = $true; $this.Invalidate() })
    $b.Add_MouseLeave({ $this.Tag.Sobre = $false; $this.Invalidate() })
    $b.Add_GotFocus({ $this.Invalidate() }); $b.Add_LostFocus({ $this.Invalidate() })
    $b.Add_Paint({
        $t = $this.Tag; $g = $_.Graphics; $g.SmoothingMode = 'AntiAlias'
        $g.Clear($Cor.Fundo)
        $caminho = New-Retangulo (New-Object Drawing.Rectangle 2, 2, ($this.Width - 5), ($this.Height - 5)) (Get-Px 12)
        $fundo = if ($t.Principal) { if ($t.Sobre) { $Cor.AzulEscuro } else { $Cor.Azul } } else { if ($t.Sobre) { $Cor.AzulClaro } else { $Cor.Branco } }
        $pincel = New-Object Drawing.SolidBrush $fundo; $g.FillPath($pincel, $caminho); $pincel.Dispose()
        if (-not $t.Principal) { $pen = New-Object Drawing.Pen $Cor.Borda, 2; $g.DrawPath($pen, $caminho); $pen.Dispose() }
        $caminho.Dispose()
        if ($this.Focused) {
            $pen = New-Object Drawing.Pen $(if ($t.Principal) { $Cor.Grifo } else { $Cor.Azul }), 3
            $foco = New-Retangulo (New-Object Drawing.Rectangle 6, 6, ($this.Width - 13), ($this.Height - 13)) (Get-Px 9)
            $g.DrawPath($pen, $foco); $pen.Dispose(); $foco.Dispose()
        }
        $corTexto = if ($t.Principal) { $Cor.Branco } else { $Cor.Texto }
        $m = Get-Px 22; $tamIc = Get-Px 40
        $g.DrawImage((Get-Icone $t.Icone $tamIc $(if ($t.Principal) { $Cor.Branco } else { $Cor.Azul })), $m, $m, $tamIc, $tamIc)
        $larg = $this.Width - 2 * $m
        $fT = Get-Fonte 16 -Negrito; $fD = Get-Fonte 13
        $y = $m + $tamIc + (Get-Px 10)
        $hT = [Windows.Forms.TextRenderer]::MeasureText($t.Titulo, $fT, (New-Object Drawing.Size $larg, 1000), $FmtTexto).Height
        [Windows.Forms.TextRenderer]::DrawText($g, $t.Titulo, $fT, (New-Object Drawing.Rectangle $m, $y, $larg, $hT), $corTexto, $FmtTexto)
        [Windows.Forms.TextRenderer]::DrawText($g, $t.Desc, $fD, (New-Object Drawing.Rectangle $m, ($y + $hT + (Get-Px 6)), $larg, ($this.Height - $y - $hT - $m)), $(if ($t.Principal) { $Cor.Branco } else { $Cor.Suave }), $FmtTexto)
    })
    $b
}

$script:Ini = @{}
function New-TelaInicio {
    $g = New-Grade @('P100'); $g.Dock = 'Fill'; $g.Padding = New-Margem 40 28 40 20; $g.BackColor = $Cor.Fundo
    # quadro de estado
    $q = New-Cartao $Cor.Branco $Cor.Verde 2 @('Auto', 'P100'); $q.Padding = New-Margem 28 22 28 22; $q.Margin = New-Margem 0 0 0 22
    $pic = New-Object Windows.Forms.PictureBox; $pic.Size = New-Object Drawing.Size (Get-Px 88), (Get-Px 88); $pic.SizeMode = 'Zoom'; $pic.Margin = New-Margem 0 0 24 0; $pic.Anchor = 'Left'
    $txt = New-Fila 'TopDown'; $txt.Anchor = 'Left'
    $lT = New-Rotulo '' 23 $Cor.Texto -Negrito -largura 760
    $lF = New-Rotulo '' 14 $Cor.Suave -largura 760
    $lR = New-Rotulo '' 13 $Cor.Suave -largura 760
    $bAcao = New-Botao '' 'Principal'; $bAcao.Visible = $false
    $bAcao.Add_Click({ switch ($this.Tag) { 'Novo' { Invoke-NovoBackup } 'Retomar' { Send-Comando 'retomar' } } })
    $txt.Controls.AddRange(@($lT, $lF, $lR, $bAcao))
    $q.Controls.Add($pic, 0, 0); $q.Controls.Add($txt, 1, 0)
    Add-Linha $g $q
    $h2 = New-Rotulo 'O que você quer fazer?' 16 $Cor.Texto -Negrito; $h2.Margin = New-Margem 0 0 0 12
    Add-Linha $g $h2
    $botoes = New-Grade @('P33.34', 'P33.33', 'P33.33'); $botoes.Dock = 'Fill'
    [void]$botoes.RowStyles.Add((New-Object Windows.Forms.RowStyle 'Percent', 100)); $botoes.RowCount = 1
    $bP = New-BotaoGrande 'Procurar um arquivo' 'Ache um arquivo e veja todas as versões dele' 'busca' -Principal
    $bA = New-BotaoGrande 'Arquivos apagados' 'Recupere o que você apagou sem querer' 'lixeira'
    $bC = New-BotaoGrande 'Como usar' 'Um passo a passo curto, com calma' 'ajuda'; $bC.Margin = New-Object Windows.Forms.Padding 0
    $bP.Add_Click({ Show-Tela 'Procurar' }); $bA.Add_Click({ Show-Tela 'Apagados' }); $bC.Add_Click({ Show-Tutorial })
    $botoes.Controls.Add($bP, 0, 0); $botoes.Controls.Add($bA, 1, 0); $botoes.Controls.Add($bC, 2, 0)
    Add-Linha $g $botoes 'A200'
    Add-Linha $g (New-Object Windows.Forms.Panel) 'P100'
    $rod = New-Grade @('P100', 'Auto'); $rod.AutoSize = $true; $rod.Dock = 'Fill'; $rod.Margin = New-Margem 0 12 0 0
    $lRod = New-Rotulo 'Pode fechar esta janela. O Guardião continua trabalhando sozinho, aqui perto do relógio.' 12 $Cor.Suave -largura 600; $lRod.Anchor = 'Left'
    $bCfg = New-Botao 'Configurações' 'Normal' 'engrenagem'; $bCfg.Margin = New-Object Windows.Forms.Padding 0; $bCfg.Anchor = 'Right'
    $bCfg.Add_Click({ Show-Tela 'Configuracoes' })
    $rod.Controls.Add($lRod, 0, 0); $rod.Controls.Add($bCfg, 1, 0)
    Add-Linha $g $rod
    $script:Ini = @{ Quadro = $q; Escudo = $pic; Titulo = $lT; Frase = $lF; Resumo = $lR; Acao = $bAcao; BProcurar = $bP; BApagados = $bA; BComoUsar = $bC; Rodape = $lRod; Chave = '' }
    @{ Painel = $g; Foco = $bP; Atualizar = { param($forcar) Update-Quadro $forcar } }
}

function Update-Quadro([bool]$forcar = $false) {
    $q = $script:Ini; if (-not $q.Quadro -or $q.Quadro.IsDisposed) { return }
    $e = Get-EstadoGeral
    $chave = "$($e.Estado)|$($e.Titulo)|$($e.Texto)|$($e.Resumo)|$($e.Acao)"
    if (-not $forcar -and $chave -eq $q.Chave) { return }
    $q.Chave = $chave
    $q.Escudo.Image = Get-Escudo (Get-Px 88) $e.Estado
    $q.Titulo.Text = $e.Titulo; $q.Frase.Text = $e.Texto; $q.Resumo.Text = $e.Resumo; $q.Resumo.Visible = [bool]$e.Resumo
    $q.Quadro.Tag.Borda = Get-CorEstado $e.Estado; $q.Quadro.BackColor = Get-FundoEstado $e.Estado; $q.Quadro.Invalidate()
    $q.Acao.Visible = [bool]$e.Acao; $q.Acao.Tag = $e.Acao
    $q.Acao.Text = switch ($e.Acao) { 'Novo' { 'Proteger uma pasta' } 'Retomar' { 'Retomar' } default { '' } }
}

# ═════════════════════════ tela: procurar ═════════════════════════
# Lista com linhas grandes desenhadas aqui (rápida mesmo com centenas de itens).
function New-ListaGrande([int]$alturaItem) {
    $lb = New-Object Windows.Forms.ListBox
    $lb.DrawMode = 'OwnerDrawFixed'; $lb.ItemHeight = [math]::Min(255, (Get-Px $alturaItem)); $lb.IntegralHeight = $false
    $lb.BorderStyle = 'None'; $lb.BackColor = $Cor.Fundo; $lb.Dock = 'Fill'; $lb.Font = Get-Fonte 13; $lb.Margin = New-Object Windows.Forms.Padding 0
    $lb.Add_Resize({ $this.Invalidate() })
    $lb
}
# Desenha o fundo de uma linha (um cartão) e devolve o retângulo interno.
function Invoke-FundoLinha($e, [bool]$selecionado, $fundoLista = $Cor.Fundo) {
    $g = $e.Graphics; $g.SmoothingMode = 'AntiAlias'
    $b = $e.Bounds
    $pinc = New-Object Drawing.SolidBrush $fundoLista; $g.FillRectangle($pinc, $b); $pinc.Dispose()
    $r = New-Object Drawing.Rectangle ($b.X + 1), ($b.Y + 2), ($b.Width - 4), ($b.Height - (Get-Px 8))
    $p = New-Retangulo $r (Get-Px 10)
    $pinc = New-Object Drawing.SolidBrush $(if ($selecionado) { $Cor.AzulClaro } else { $Cor.Branco }); $g.FillPath($pinc, $p); $pinc.Dispose()
    $pen = New-Object Drawing.Pen $(if ($selecionado) { $Cor.Azul } else { $Cor.BordaSuave }), $(if ($selecionado) { 3 } else { 1 }); $g.DrawPath($pen, $p); $pen.Dispose()
    $p.Dispose()
    $r
}
# Texto de uma linha com as palavras procuradas grifadas em amarelo.
function Invoke-TextoGrifado($g, [string]$texto, $fonte, [Drawing.Rectangle]$r, $corTexto, [string[]]$palavras) {
    $flags = [Windows.Forms.TextFormatFlags]'Left, VerticalCenter, SingleLine, NoPrefix, NoPadding'
    $norm = ConvertTo-GNormal $texto
    if ($palavras -and $norm.Length -eq $texto.Length) {
        $pinc = New-Object Drawing.SolidBrush $Cor.Grifo
        foreach ($p in $palavras) {
            $i = 0
            while (($i = $norm.IndexOf($p, $i, [StringComparison]::Ordinal)) -ge 0) {
                $x0 = [Windows.Forms.TextRenderer]::MeasureText($g, $texto.Substring(0, $i), $fonte, $r.Size, $flags).Width
                $w = [Windows.Forms.TextRenderer]::MeasureText($g, $texto.Substring($i, $p.Length), $fonte, $r.Size, $flags).Width
                if ($x0 -lt $r.Width) { $g.FillRectangle($pinc, $r.X + $x0, $r.Y + 2, [math]::Min($w, $r.Width - $x0), $r.Height - 4) }
                $i += $p.Length
            }
        }
        $pinc.Dispose()
    }
    [Windows.Forms.TextRenderer]::DrawText($g, $texto, $fonte, $r, $corTexto, ([Windows.Forms.TextFormatFlags]'Left, VerticalCenter, SingleLine, NoPrefix, NoPadding, EndEllipsis'))
}

$script:Pro = @{}
$AjudaProcurar = "1. Escolha como procurar: pelo nome do arquivo ou por palavras que estão dentro do texto (Word e arquivos de texto).`n`n2. Escreva uma parte do nome ou as palavras e clique em Procurar.`n`n3. Clique no arquivo que você quer. Do lado direito aparecem todas as versões que o Guardião guardou, a mais nova em cima.`n`n4. Escolha a versão e clique em ""Abrir para ver"" (não muda nada no seu computador) ou em ""Recuperar esta versão"" (coloca esta versão no lugar; a de agora continua guardada)."
$TextoEscolhaArquivo = 'Escolha um arquivo na lista para ver todas as versões que o Guardião guardou.'
function New-TelaProcurar {
    $g = New-Moldura 'Procurar um arquivo' 'Como procurar um arquivo' $AjudaProcurar
    # como procurar
    $modo = New-Fila; $modo.Margin = New-Margem 0 6 0 4
    $lm = New-Rotulo 'Procurar:' 14; $lm.Margin = New-Margem 0 12 10 0
    $rbNome = New-Object Windows.Forms.RadioButton; $rbTexto = New-Object Windows.Forms.RadioButton
    $rbNome.Tag = 'pelo nome do arquivo'; $rbTexto.Tag = 'por palavras dentro do texto'
    foreach ($rb in $rbNome, $rbTexto) {
        $rb.Appearance = 'Button'; $rb.FlatStyle = 'Flat'; $rb.AutoSize = $true; $rb.MinimumSize = New-Object Drawing.Size 0, (Get-Px 48)
        $rb.Font = Get-Fonte 13; $rb.Padding = New-Margem 14 0 14 0; $rb.Margin = New-Margem 0 4 10 4; $rb.TextAlign = 'MiddleCenter'; $rb.Cursor = [Windows.Forms.Cursors]::Hand
        $rb.BackColor = $Cor.Branco; $rb.FlatAppearance.BorderColor = $Cor.Borda; $rb.FlatAppearance.BorderSize = 2
        $rb.FlatAppearance.CheckedBackColor = $Cor.AzulClaro; $rb.FlatAppearance.MouseOverBackColor = $Cor.Hover
        $rb.Text = '○  ' + $rb.Tag
        $rb.Add_CheckedChanged({ Update-ModoBusca })
    }
    $lFormatos = New-Rotulo 'Word e arquivos de texto' 12 $Cor.Suave; $lFormatos.Margin = New-Margem 4 14 0 0
    $modo.Controls.AddRange(@($lm, $rbNome, $rbTexto, $lFormatos))
    Add-Linha $g $modo
    $lBusca = New-Rotulo '' 14; $lBusca.Margin = New-Margem 0 6 0 6
    Add-Linha $g $lBusca
    $linha = New-Grade @('P100', 'Auto', 'Auto'); $linha.AutoSize = $true; $linha.Dock = 'Fill'
    $tBusca = New-Object Windows.Forms.TextBox; $tBusca.Font = Get-Fonte 16; $tBusca.Dock = 'Fill'; $tBusca.Margin = New-Margem 0 6 12 6; $tBusca.BorderStyle = 'FixedSingle'
    $tBusca.AccessibleName = 'O que procurar'
    $bProcurar = New-Botao 'Procurar' 'Principal' 'busca'
    $bPastas = New-Botao 'Ver as pastas' 'Normal' 'pasta'; $bPastas.Margin = New-Object Windows.Forms.Padding 0, (Get-Px 4), 0, (Get-Px 4)
    $linha.Controls.Add($tBusca, 0, 0); $linha.Controls.Add($bProcurar, 1, 0); $linha.Controls.Add($bPastas, 2, 0)
    Add-Linha $g $linha
    # navegação pelas pastas (só no modo "Ver as pastas")
    $nav = New-Fila; $nav.Visible = $false; $nav.Margin = New-Margem 0 4 0 4
    $lnb = New-Rotulo 'Backup:' 13; $lnb.Margin = New-Margem 0 12 8 0
    $cbBackup = New-Object Windows.Forms.ComboBox; $cbBackup.DropDownStyle = 'DropDownList'; $cbBackup.Font = Get-Fonte 13; $cbBackup.Width = Get-Px 240; $cbBackup.Margin = New-Margem 0 8 12 0
    $bSubir = New-Botao 'Subir uma pasta' 'Normal' 'subir'
    $lCaminho = New-Rotulo '' 13 $Cor.Suave -Negrito; $lCaminho.Margin = New-Margem 4 12 0 0
    $nav.Controls.AddRange(@($lnb, $cbBackup, $bSubir, $lCaminho))
    Add-Linha $g $nav
    # situação da busca
    $sit = New-Fila; $sit.Margin = New-Margem 0 4 0 4
    $lStatus = New-Rotulo '' 13 $Cor.Suave -largura 820
    $bParar = New-Botao 'Parar' 'Normal'; $bParar.Visible = $false
    $sit.Controls.AddRange(@($lStatus, $bParar))
    Add-Linha $g $sit
    # resultados | versões
    $corpo = New-Grade @('P46', 'P54'); $corpo.Dock = 'Fill'
    [void]$corpo.RowStyles.Add((New-Object Windows.Forms.RowStyle 'Percent', 100)); $corpo.RowCount = 1
    $lbRes = New-ListaGrande 96; $lbRes.Margin = New-Margem 0 0 20 0; $lbRes.AccessibleName = 'Arquivos encontrados'
    $lbRes.Add_DrawItem({ Invoke-DesenhoResultado $_ })
    $direita = New-Cartao $Cor.Branco $Cor.BordaSuave 1 @('P100'); $direita.AutoSize = $false; $direita.Padding = New-Margem 22 18 22 18
    $lArq = New-Rotulo '' 18 $Cor.Texto -Negrito -largura 470
    $lArqInfo = New-Rotulo $TextoEscolhaArquivo 13 $Cor.Suave -largura 470
    $lbVer = New-ListaGrande 66; $lbVer.AccessibleName = 'Versões guardadas'; $lbVer.Margin = New-Margem 0 8 0 8; $lbVer.BackColor = $Cor.Branco
    $lbVer.Add_DrawItem({ Invoke-DesenhoVersao $_ })
    $acoes = New-Fila
    $bAbrir = New-Botao 'Abrir para ver' 'Contorno'; $bRecuperar = New-Botao 'Recuperar esta versão' 'Principal'
    $bSalvar = New-Botao 'Salvar uma cópia em…' 'Link'; $bSalvar.BackColor = $Cor.Branco
    $acoes.Controls.AddRange(@($bAbrir, $bRecuperar, $bSalvar))
    Add-Linha $direita $lArq; Add-Linha $direita $lArqInfo
    Add-Linha $direita $lbVer 'P100'
    Add-Linha $direita $acoes
    $corpo.Controls.Add($lbRes, 0, 0); $corpo.Controls.Add($direita, 1, 0)
    Add-Linha $g $corpo 'P100'

    $script:Pro = @{ RbNome = $rbNome; RbTexto = $rbTexto; LFormatos = $lFormatos; LBusca = $lBusca; TBusca = $tBusca; BProcurar = $bProcurar; BPastas = $bPastas
                     Nav = $nav; CbBackup = $cbBackup; BSubir = $bSubir; LCaminho = $lCaminho; LStatus = $lStatus; BParar = $bParar
                     LbRes = $lbRes; LArq = $lArq; LArqInfo = $lArqInfo; LbVer = $lbVer; BAbrir = $bAbrir; BRecuperar = $bRecuperar; BSalvar = $bSalvar
                     Busca = $null; Vistos = 0; Palavras = @(); Pastas = $false; PastaAtual = ''; Alvos = $null; Timer = $null }
    $rbNome.Checked = $true
    $bProcurar.Add_Click({ Start-Busca }); $tBusca.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { Start-Busca; $_.SuppressKeyPress = $true } })
    $bParar.Add_Click({ if ($script:Pro.Busca) { $script:Pro.Busca.Estado.Cancelar = $true } })
    $bPastas.Add_Click({ Set-ModoPastas (-not $script:Pro.Pastas) })
    $cbBackup.Add_SelectedIndexChanged({ $script:Pro.PastaAtual = ''; Show-Pasta })
    $bSubir.Add_Click({ $a = $script:Pro.PastaAtual; $script:Pro.PastaAtual = if ($a.Contains('\')) { $a.Substring(0, $a.LastIndexOf('\')) } else { '' }; Show-Pasta })
    $lbRes.Add_SelectedIndexChanged({ Show-Versoes })
    $lbRes.Add_DoubleClick({ Open-ItemPasta }); $lbRes.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { Open-ItemPasta; $_.SuppressKeyPress = $true } })
    $lbVer.Add_SelectedIndexChanged({ Update-AcoesVersao }); $lbVer.Add_DoubleClick({ Open-Versao })
    $bAbrir.Add_Click({ Open-Versao }); $bRecuperar.Add_Click({ Restore-Versao }); $bSalvar.Add_Click({ Save-CopiaVersao })
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 300; $tm.Add_Tick({ Update-Busca }); $tm.Start(); $script:Pro.Timer = $tm
    Update-AcoesVersao
    @{ Painel = $g; Foco = $tBusca; AoSair = { Stop-Busca; if ($script:Pro.Timer) { $script:Pro.Timer.Stop(); $script:Pro.Timer.Dispose(); $script:Pro.Timer = $null } } }
}

function Update-ModoBusca {
    $p = $script:Pro; if (-not $p.RbNome) { return }
    foreach ($rb in $p.RbNome, $p.RbTexto) {
        $rb.FlatAppearance.BorderColor = if ($rb.Checked) { $Cor.Azul } else { $Cor.Borda }
        $rb.FlatAppearance.BorderSize = if ($rb.Checked) { 3 } else { 2 }
        $rb.Font = Get-Fonte 13 -Negrito:$rb.Checked
        $rb.Text = $(if ($rb.Checked) { '●  ' } else { '○  ' }) + $rb.Tag
    }
    $p.LFormatos.Visible = $p.RbTexto.Checked
    $p.LBusca.Text = if ($p.RbTexto.Checked) { 'Escreva as palavras que estão no arquivo:' } else { 'Escreva uma parte do nome do arquivo:' }
}

function Stop-Busca {
    $b = $script:Pro.Busca
    if ($b) { $b.Estado.Cancelar = $true; Close-Tarefa $b }
    $script:Pro.Busca = $null
}

function Start-Busca {
    $p = $script:Pro
    if ($p.Pastas) { Set-ModoPastas $false }
    $termo = $p.TBusca.Text.Trim()
    if (-not $termo) { $p.LStatus.Text = $(if ($p.RbTexto.Checked) { 'Escreva uma ou mais palavras que estão no arquivo.' } else { 'Escreva uma parte do nome do arquivo.' }); [void]$p.TBusca.Focus(); return }
    Stop-Busca
    $p.LbRes.Items.Clear(); Clear-Versoes
    $a = Get-Alvos
    if (-not $a.Alvos.Count) { $p.LStatus.Text = 'O disco de backup não está conectado. Conecte o disco e tente de novo.'; return }
    $modo = if ($p.RbTexto.Checked) { 'Texto' } else { 'Nome' }
    $estado = [hashtable]::Synchronized(@{ Cancelar = $false; Lidos = 0; Total = 0; Resultados = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); Fim = $false })
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($modulo, $alvos, $termo, $modo, $estado)
        try {
            [Threading.Thread]::CurrentThread.Priority = 'BelowNormal'
            Import-Module $modulo -DisableNameChecking
            Search-GArquivos $alvos $termo $modo $estado
        } catch { $estado.Erro = "$($_.Exception.Message)"; $estado.Fim = $true }
    }).AddArgument((Join-Path $Programa 'Busca.psm1')).AddArgument($a.Alvos).AddArgument($termo).AddArgument($modo).AddArgument($estado)
    $p.Busca = @{ PS = $ps; H = $ps.BeginInvoke(); Estado = $estado; Modo = $modo; Ausentes = $a.Ausentes; Alvos = $a.Alvos }
    $p.Vistos = 0; $p.Palavras = @(Get-GPalavras $termo)
    $p.LStatus.Text = 'Procurando…'; $p.BParar.Visible = $true; $p.BProcurar.Enabled = $false
}

function Update-Busca {
    $p = $script:Pro; $b = $p.Busca
    if (-not $b) { return }
    $e = $b.Estado
    $fim = $e.Fim   # lido antes da contagem: a busca só marca Fim depois de guardar todos os resultados
    $n = $e.Resultados.Count
    if ($n -gt $p.Vistos) {
        $p.LbRes.BeginUpdate()
        for ($i = $p.Vistos; $i -lt $n; $i++) {
            $r = $e.Resultados[$i]
            $nome = [IO.Path]::GetFileName($r.Rel)
            $l2 = if ($r.Lixeira) { 'Estava em ' + (Format-Onde $r.Backup $r.Rel) } else { 'Em ' + (Format-Onde $r.Backup $r.Rel) }
            $l3 = if ($r.Trecho) { $r.Trecho } elseif ($r.Lixeira) { "Você apagou $(Format-DiaApagado $r.ApagadoEm)" }
                  else { 'Salvo ' + (Format-Quando ([IO.File]::GetLastWriteTime($r.Caminho))) + $(if ($r.Versoes -gt 1) { " · $($r.Versoes) versões guardadas" } else { '' }) }
            [void]$p.LbRes.Items.Add((New-ItemLista @{ Tipo = 'Resultado'; R = $r; Nome = $nome; L2 = $l2; L3 = $l3; Trecho = [bool]$r.Trecho } "$nome. $l2. $l3"))
        }
        $p.LbRes.EndUpdate()
        $p.Vistos = $n
        if ($p.LbRes.SelectedIndex -lt 0 -and $p.LbRes.Items.Count) { $p.LbRes.SelectedIndex = 0 }
    }
    if (-not $fim) {
        $ja = if ($n) { " Já encontramos $n." } else { '' }
        $p.LStatus.Text = if ($b.Modo -eq 'Texto' -and $e.Total) { "Lendo $(Format-Numero $e.Lidos) de $(Format-Numero $e.Total) arquivos…$ja" } else { "Procurando…$ja" }
        return
    }
    $sumiu = @($b.Alvos | Where-Object { -not [IO.Directory]::Exists((ConvertTo-GLongo $_.Ctx.Base)) }).Count -gt 0
    $t = if ($sumiu) { 'O disco de backup foi desconectado durante a busca. Conecte o disco e procure de novo.' + $(if ($n) { " Encontramos $n até ele sair." } else { '' }) }
         elseif ($e.Erro) { "Não foi possível procurar: $($e.Erro)" }
         elseif ($e.Cancelar) { 'Busca interrompida.' + $(if ($n) { " Encontramos $n até aqui." } else { '' }) }
         elseif (-not $n) { if ($b.Modo -eq 'Texto') { 'Nada encontrado com essas palavras. Tente outras palavras, ou procure pelo nome do arquivo.' } else { 'Nada encontrado com esse nome. Tente uma parte menor do nome, ou procure por palavras do texto.' } }
         elseif ($n -ge 300) { 'Encontramos muitos arquivos. Mostrando os 300 primeiros: escreva mais palavras para achar mais rápido.' }
         elseif ($n -eq 1) { 'Encontramos 1 arquivo.' } else { "Encontramos $n arquivos. Clique em um para ver as versões." }
    $p.LStatus.Text = $t + (Get-TextoAusentes $b.Ausentes)
    $p.BParar.Visible = $false; $p.BProcurar.Enabled = $true
    try { $b.PS.EndInvoke($b.H) | Out-Null; $b.PS.Dispose() } catch { }
    $p.Busca = $null
}

function Invoke-DesenhoResultado($e) {
    if ($e.Index -lt 0) { return }
    $it = $script:Pro.LbRes.Items[$e.Index]
    $sel = ($e.State -band [Windows.Forms.DrawItemState]::Selected) -ne 0
    $r = Invoke-FundoLinha $e $sel
    $g = $e.Graphics
    $pad = Get-Px 14; $ic = Get-Px 32
    if ($it.Tipo -eq 'Pasta') {
        $g.DrawImage((Get-Icone 'pasta' $ic $Cor.Azul), $r.X + $pad, $r.Y + [int](($r.Height - $ic) / 2), $ic, $ic)
        $x = $r.X + 2 * $pad + $ic; $w = $r.Width - ($x - $r.X) - $pad
        [Windows.Forms.TextRenderer]::DrawText($g, $it.Nome, (Get-Fonte 14 -Negrito), (New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 14)), $w, (Get-Px 30)), $Cor.Texto, $FmtLinha)
        [Windows.Forms.TextRenderer]::DrawText($g, 'Pasta: clique duas vezes para abrir', (Get-Fonte 12), (New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 44)), $w, (Get-Px 24)), $Cor.Suave, $FmtLinha)
        return
    }
    $apagado = $it.R -and $it.R.Lixeira
    $g.DrawImage((Get-Icone (Get-IconeArquivo $it.Nome) $ic $(if ($apagado) { $Cor.Laranja } else { $Cor.Azul })), $r.X + $pad, $r.Y + $pad, $ic, $ic)
    $x = $r.X + 2 * $pad + $ic; $w = $r.Width - ($x - $r.X) - $pad
    [Windows.Forms.TextRenderer]::DrawText($g, $it.Nome, (Get-Fonte 14 -Negrito), (New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 8)), $w, (Get-Px 28)), $Cor.Texto, $FmtLinha)
    [Windows.Forms.TextRenderer]::DrawText($g, $it.L2, (Get-Fonte 12), (New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 36)), $w, (Get-Px 22)), $Cor.Suave, $FmtLinha)
    $r3 = New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 60)), $w, (Get-Px 22)
    if ($it.Trecho) { Invoke-TextoGrifado $g $it.L3 (Get-Fonte 12) $r3 $Cor.Texto $script:Pro.Palavras }
    else { [Windows.Forms.TextRenderer]::DrawText($g, $it.L3, (Get-Fonte 12 -Negrito:$apagado), $r3, $(if ($apagado) { $Cor.Laranja } else { $Cor.Suave }), $FmtLinha) }
}

function Invoke-DesenhoVersao($e) {
    if ($e.Index -lt 0) { return }
    $it = $script:Pro.LbVer.Items[$e.Index]
    $sel = ($e.State -band [Windows.Forms.DrawItemState]::Selected) -ne 0
    $r = Invoke-FundoLinha $e $sel $Cor.Branco
    $g = $e.Graphics
    $pad = Get-Px 14; $d = Get-Px 22
    $cy = $r.Y + [int](($r.Height - $d) / 2)
    $pen = New-Object Drawing.Pen $(if ($sel) { $Cor.Azul } else { $Cor.Borda }), 2
    $g.FillEllipse([Drawing.Brushes]::White, $r.X + $pad, $cy, $d, $d); $g.DrawEllipse($pen, $r.X + $pad, $cy, $d, $d); $pen.Dispose()
    if ($sel) { $pinc = New-Object Drawing.SolidBrush $Cor.Azul; $g.FillEllipse($pinc, $r.X + $pad + [int]($d * 0.25), $cy + [int]($d * 0.25), [int]($d * 0.5), [int]($d * 0.5)); $pinc.Dispose() }
    $x = $r.X + 2 * $pad + $d; $w = $r.Width - ($x - $r.X) - $pad
    [Windows.Forms.TextRenderer]::DrawText($g, $it.L1, (Get-Fonte 14 -Negrito), (New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 6)), $w, (Get-Px 28)), $Cor.Texto, $FmtLinha)
    [Windows.Forms.TextRenderer]::DrawText($g, $it.L2, (Get-Fonte 12 -Negrito:$it.Atual), (New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 34)), $w, (Get-Px 22)), $(if ($it.Atual) { $Cor.Verde } else { $Cor.Suave }), $FmtLinha)
}

function Clear-Versoes {
    $p = $script:Pro
    $p.LbVer.Items.Clear(); $p.LArq.Text = ''; $p.LArqInfo.Text = $TextoEscolhaArquivo
    Update-AcoesVersao
}
function Update-AcoesVersao {
    $p = $script:Pro; $tem = $p.LbVer.SelectedIndex -ge 0
    foreach ($b in $p.BAbrir, $p.BRecuperar, $p.BSalvar) { $b.Enabled = $tem }
}

function Show-Versoes {
    $p = $script:Pro
    $it = $p.LbRes.SelectedItem
    if (-not $it -or $it.Tipo -eq 'Pasta') { Clear-Versoes; return }
    $p.LbVer.Items.Clear()
    $r = $it.R
    $vs = New-Object System.Collections.Generic.List[object]
    if ($r.Lixeira) {
        $fi = New-Object IO.FileInfo $r.Caminho
        $vs.Add((New-ItemLista @{ L1 = (Format-DataFalada $fi.LastWriteTime); L2 = "Como estava quando você apagou ($(Format-DiaApagado $r.ApagadoEm))"; Caminho = $r.Caminho; Atual = $false } 'Como estava quando você apagou'))
    }
    $lista = @(Get-GVersoes $r.Ctx $r.Rel)
    $i = 0
    foreach ($v in $lista) {
        $i++
        if ($r.Lixeira -and $v.EhAtual) { continue }   # um arquivo novo com o mesmo nome: não é "a versão de agora" do apagado
        $l2 = if ($v.EhAtual) { 'Versão de agora, igual ao seu computador' } elseif ($i -eq $lista.Count -and $lista.Count -gt 2) { 'A mais antiga que guardamos' } else { Format-Ha $v.SalvoEm }
        $vs.Add((New-ItemLista @{ L1 = (Format-DataFalada $v.SalvoEm); L2 = $l2; Caminho = $v.Caminho; Atual = [bool]$v.EhAtual } "$(Format-DataFalada $v.SalvoEm). $l2"))
    }
    $p.LArq.Text = $it.Nome
    $p.LArqInfo.Text = if ($vs.Count -eq 1) { 'Guardamos 1 versão deste arquivo.' } else { "Guardamos $($vs.Count) versões. A mais nova está em cima." }
    foreach ($v in $vs) { [void]$p.LbVer.Items.Add($v) }
    if ($p.LbVer.Items.Count) { $p.LbVer.SelectedIndex = 0 }
    Update-AcoesVersao
}

# Cópias abertas com "Abrir para ver" (só leitura, na pasta temporária). As de mais de um dia saem ao abrir o Guardião.
$PastaVersoesAbertas = Join-Path $env:TEMP 'Guardiao-versoes'
function Clear-VersoesAbertas {
    if (-not [IO.Directory]::Exists($PastaVersoesAbertas)) { return }
    foreach ($d in [IO.Directory]::GetDirectories($PastaVersoesAbertas)) {
        try {
            if ([IO.Directory]::GetCreationTime($d) -gt (Get-Date).AddDays(-1)) { continue }
            foreach ($f in [IO.Directory]::GetFiles($d)) { [IO.File]::SetAttributes($f, 'Normal') }
            [IO.Directory]::Delete($d, $true)
        } catch { }   # ainda aberto em outro programa: fica para a próxima vez
    }
}
function Get-VersaoEscolhida {
    $p = $script:Pro
    if ($p.LbVer.SelectedIndex -lt 0 -or -not $p.LbRes.SelectedItem -or $p.LbRes.SelectedItem.Tipo -ne 'Resultado') { [void](Show-Dialogo 'Escolha uma versão' 'Clique primeiro no arquivo e depois na versão que você quer.' @('OK') 'Alerta'); return $null }
    @{ V = $p.LbVer.SelectedItem; R = $p.LbRes.SelectedItem.R }
}
function Open-Versao {
    $e = Get-VersaoEscolhida; if (-not $e) { return }
    try {
        $pasta = Join-Path $PastaVersoesAbertas ((Get-Date).ToString('yyyyMMdd-HHmmss-fff')); [IO.Directory]::CreateDirectory($pasta) | Out-Null
        $c = Join-Path $pasta ([IO.Path]::GetFileName($e.R.Rel))
        [IO.File]::Copy($e.V.Caminho, $c, $true); (New-Object IO.FileInfo $c).IsReadOnly = $true
        Start-Process -FilePath $c
    } catch { [void](Show-Dialogo 'Não foi possível abrir' "$((Get-GErroBase $_).Message)" @('OK') 'Alerta') }
}
function Restore-Versao {
    $e = Get-VersaoEscolhida; if (-not $e) { return }
    $nome = [IO.Path]::GetFileName($e.R.Rel)
    $dest = Get-GCaminhoOrigem $e.R.Ctx $e.R.Rel
    $existe = [IO.File]::Exists($dest)
    if ($e.V.Atual -and $existe) { [void](Show-Dialogo 'Esta já é a versão de agora' 'O arquivo no seu computador já está igual a esta versão. Escolha uma versão mais antiga para recuperar.'); return }
    $pasta = ConvertTo-GCurto ([IO.Path]::GetDirectoryName($dest))
    $msg = if ($existe) { "O arquivo fica na pasta:`n$pasta`n`nA versão de agora continua guardada no backup." } else { "O arquivo vai voltar para a pasta:`n$pasta" }
    $data = $e.V.L1.Substring(0, 1).ToLower() + $e.V.L1.Substring(1)
    if ((Show-Dialogo "Colocar a versão de $data no lugar de ""$nome""?" $msg @('Recuperar', 'Cancelar') 'Pergunta') -ne 'Recuperar') { return }
    try {
        $d = Restore-GArquivo $e.R.Ctx $e.R.Rel $e.V.Caminho
        if ((Show-Dialogo 'Pronto! O arquivo foi recuperado.' "Ele está na pasta:`n$pasta" @('OK', 'Mostrar a pasta') 'Ok') -eq 'Mostrar a pasta') { Start-Process explorer.exe "/select,`"$(ConvertTo-GCurto $d)`"" }
        Show-Versoes
    } catch { [void](Show-Dialogo 'Não foi possível recuperar' "$((Get-GErroBase $_).Message)`n`nSe o arquivo estiver aberto em outro programa, feche-o e tente de novo." @('OK') 'Alerta') }
}
function Save-CopiaVersao {
    $e = Get-VersaoEscolhida; if (-not $e) { return }
    $d = New-Object Windows.Forms.SaveFileDialog; $d.FileName = [IO.Path]::GetFileName($e.R.Rel); $d.Title = 'Salvar uma cópia desta versão'
    if ($d.ShowDialog($Janela) -eq 'OK') {
        try { [IO.File]::Copy($e.V.Caminho, $d.FileName, $true); [void](Show-Dialogo 'Cópia salva.' $d.FileName @('OK') 'Ok') }
        catch { [void](Show-Dialogo 'Não foi possível salvar' "$((Get-GErroBase $_).Message)" @('OK') 'Alerta') }
    }
}

# ── navegar pelas pastas do backup ──
function Set-ModoPastas([bool]$ligar) {
    $p = $script:Pro
    $p.Pastas = $ligar; $p.Nav.Visible = $ligar
    $p.BPastas.Text = if ($ligar) { 'Voltar para a busca' } else { 'Ver as pastas' }
    $p.LbRes.Items.Clear(); Clear-Versoes
    if (-not $ligar) { $p.LStatus.Text = ''; return }
    Stop-Busca; $p.BParar.Visible = $false; $p.BProcurar.Enabled = $true
    $a = Get-Alvos; $p.Alvos = $a.Alvos; $p.PastaAtual = ''
    $p.CbBackup.Items.Clear(); foreach ($x in $a.Alvos) { [void]$p.CbBackup.Items.Add($x.Nome) }
    if ($p.CbBackup.Items.Count) { $p.CbBackup.SelectedIndex = 0; $p.LStatus.Text += (Get-TextoAusentes $a.Ausentes) }
    else { $p.LStatus.Text = 'Nenhum disco de backup está conectado. Conecte o disco e tente de novo.'; $p.LCaminho.Text = '' }
}
function Show-Pasta {
    $p = $script:Pro
    if ($p.CbBackup.SelectedIndex -lt 0) { return }
    $alvo = $p.Alvos[$p.CbBackup.SelectedIndex]
    $p.LbRes.BeginUpdate(); $p.LbRes.Items.Clear()
    foreach ($i in @(Get-GPasta $alvo.Ctx $p.PastaAtual)) {
        if ($i.EhPasta) { [void]$p.LbRes.Items.Add((New-ItemLista @{ Tipo = 'Pasta'; Nome = $i.Nome; Rel = $i.Rel } "Pasta $($i.Nome)")) }
        else {
            $r = [pscustomobject]@{ Backup = $alvo.Nome; Rel = $i.Rel; Caminho = (Get-GCaminhoAtual $alvo.Ctx $i.Rel); Lixeira = $false; ApagadoEm = $null; Trecho = $null; Ctx = $alvo.Ctx }
            [void]$p.LbRes.Items.Add((New-ItemLista @{ Tipo = 'Resultado'; R = $r; Nome = $i.Nome; L2 = 'Em ' + (Format-Onde $alvo.Nome $i.Rel); L3 = 'Salvo ' + (Format-Quando $i.Modificado); Trecho = $false } $i.Nome))
        }
    }
    $p.LbRes.EndUpdate(); Clear-Versoes
    $p.LCaminho.Text = $alvo.Nome + $(if ($p.PastaAtual) { ' › ' + ($p.PastaAtual -replace '\\', ' › ') } else { '' })
    $p.BSubir.Enabled = [bool]$p.PastaAtual
    $p.LStatus.Text = if (-not $p.LbRes.Items.Count) { 'Esta pasta está vazia.' } else { 'Clique duas vezes numa pasta para entrar nela. Clique num arquivo para ver as versões.' }
}
function Open-ItemPasta {
    $p = $script:Pro; $it = $p.LbRes.SelectedItem
    if ($it -and $it.Tipo -eq 'Pasta') { $p.PastaAtual = $it.Rel; Show-Pasta }
}

# ═════════════════════════ tela: arquivos apagados ═════════════════════════
$script:Apa = @{}
$LimiteApagados = 500
$AjudaApagados = "Quando você apaga um arquivo no computador, o Guardião guarda uma cópia aqui. Nada sai daqui sem você decidir.`n`nPara trazer um arquivo de volta, clique em ""Recuperar"" na linha dele. Ele volta para a pasta onde estava.`n`nSe o disco de backup ficar cheio, use ""Liberar espaço"" para apagar de vez o que foi apagado há muito tempo."
function New-TelaApagados {
    $g = New-Moldura 'Arquivos apagados' 'Arquivos apagados' $AjudaApagados
    $f1 = New-Rotulo 'Quando você apaga um arquivo no computador, ele continua guardado aqui.' 14 -largura 900; $f1.Margin = New-Margem 0 6 0 0
    $f2 = New-Rotulo 'Nada sai daqui sem você decidir.' 14 -Negrito; $f2.Margin = New-Margem 0 0 0 8
    Add-Linha $g $f1; Add-Linha $g $f2
    $linha = New-Grade @('P100', 'Auto'); $linha.AutoSize = $true; $linha.Dock = 'Fill'
    $tBusca = New-Object Windows.Forms.TextBox; $tBusca.Font = Get-Fonte 15; $tBusca.Dock = 'Fill'; $tBusca.Margin = New-Margem 0 6 12 6; $tBusca.BorderStyle = 'FixedSingle'
    $tBusca.AccessibleName = 'Procurar entre os apagados'
    $bProcurar = New-Botao 'Procurar' 'Principal' 'busca'; $bProcurar.Margin = New-Object Windows.Forms.Padding 0, (Get-Px 4), 0, (Get-Px 4)
    $linha.Controls.Add($tBusca, 0, 0); $linha.Controls.Add($bProcurar, 1, 0)
    Add-Linha $g $linha
    $lStatus = New-Rotulo 'Carregando…' 13 $Cor.Suave -largura 900
    Add-Linha $g $lStatus
    $lb = New-ListaGrande 84; $lb.AccessibleName = 'Arquivos apagados'; $lb.Margin = New-Margem 0 6 0 6
    $lb.Add_DrawItem({ Invoke-DesenhoApagado $_ })
    $lb.Add_MouseClick({ $i = $this.IndexFromPoint($_.Location); if ($i -ge 0 -and $this.Items[$i].Tipo -eq 'Apagado' -and (Get-RetanguloRecuperar $this $i).Contains($_.Location)) { Restore-Apagado $this.Items[$i] } })
    $lb.Add_MouseMove({ $i = $this.IndexFromPoint($_.Location); $this.Cursor = if ($i -ge 0 -and $this.Items[$i].Tipo -eq 'Apagado' -and (Get-RetanguloRecuperar $this $i).Contains($_.Location)) { [Windows.Forms.Cursors]::Hand } else { [Windows.Forms.Cursors]::Default } })
    $lb.Add_KeyDown({ if ($_.KeyCode -eq 'Enter' -and $this.SelectedItem -and $this.SelectedItem.Tipo -eq 'Apagado') { Restore-Apagado $this.SelectedItem; $_.SuppressKeyPress = $true } })
    # o título de um grupo não é escolhido: a seleção pula para o arquivo de baixo (ou o de cima, subindo com a seta)
    $lb.Add_SelectedIndexChanged({
        $i = $this.SelectedIndex; $s = $this.SelectedItem
        if ($s -and $s.Tipo -eq 'Grupo') {
            if ($i -lt $script:Apa.Anterior -and $i -gt 0) { $this.SelectedIndex = $i - 1 }
            elseif ($i + 1 -lt $this.Items.Count) { $this.SelectedIndex = $i + 1 }
            return
        }
        $script:Apa.Anterior = $i
    })
    Add-Linha $g $lb 'P100'
    $rod = New-Grade @('P100', 'Auto'); $rod.AutoSize = $true; $rod.Dock = 'Fill'; $rod.Margin = New-Margem 0 8 0 0
    $lResumo = New-Rotulo '' 12 $Cor.Suave -largura 700; $lResumo.Anchor = 'Left'
    $bLiberar = New-Botao 'Liberar espaço…' 'Normal' 'lixeira'; $bLiberar.Margin = New-Object Windows.Forms.Padding 0; $bLiberar.Anchor = 'Right'
    $rod.Controls.Add($lResumo, 0, 0); $rod.Controls.Add($bLiberar, 1, 0)
    Add-Linha $g $rod
    $script:Apa = @{ TBusca = $tBusca; LStatus = $lStatus; Lb = $lb; LResumo = $lResumo; Carga = $null; Termo = ''; Timer = $null; Ausentes = @(); Anterior = -1 }
    $bProcurar.Add_Click({ Start-CargaApagados $script:Apa.TBusca.Text.Trim() })
    $tBusca.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { Start-CargaApagados $script:Apa.TBusca.Text.Trim(); $_.SuppressKeyPress = $true } })
    $bLiberar.Add_Click({ Show-LiberarEspaco })
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 300; $tm.Add_Tick({ Update-CargaApagados }); $tm.Start(); $script:Apa.Timer = $tm
    Start-CargaApagados ''
    @{ Painel = $g; Foco = $tBusca; AoSair = { Close-Tarefa $script:Apa.Carga; $script:Apa.Carga = $null; if ($script:Apa.Timer) { $script:Apa.Timer.Stop(); $script:Apa.Timer.Dispose(); $script:Apa.Timer = $null } } }
}

function Start-CargaApagados([string]$termo) {
    $a = $script:Apa
    Close-Tarefa $a.Carga; $a.Carga = $null
    $a.Lb.Items.Clear(); $a.LStatus.Text = 'Carregando…'; $a.Termo = $termo
    $al = Get-Alvos; $a.Ausentes = $al.Ausentes
    if (-not $al.Alvos.Count) { $a.LStatus.Text = 'O disco de backup não está conectado. Conecte o disco para ver os arquivos apagados.'; $a.LResumo.Text = ''; $a.Carga = $null; return }
    $ps = [powershell]::Create()
    [void]$ps.AddScript({ param($m, $alvos, $termo) Import-Module $m -DisableNameChecking; , @(Get-GApagados $alvos $termo) }).AddArgument((Join-Path $Programa 'Busca.psm1')).AddArgument($al.Alvos).AddArgument($termo)
    $a.Carga = @{ PS = $ps; H = $ps.BeginInvoke() }
}

function Update-CargaApagados {
    $a = $script:Apa; $c = $a.Carga
    if (-not $c -or -not $c.H.IsCompleted) { return }
    $a.Carga = $null
    $lista = @(); $erro = ''
    try { $lista = @($c.PS.EndInvoke($c.H) | ForEach-Object { $_ }) } catch { $erro = (Get-GErroBase $_).Message }
    $c.PS.Dispose()
    $semana = (Get-Date).Date.AddDays(-7)
    $a.Lb.BeginUpdate(); $a.Lb.Items.Clear()
    $grupo = ''
    [int64]$bytes = 0; $mostrados = 0
    foreach ($x in $lista) {
        $bytes += $x.Tamanho
        if ($mostrados -ge $LimiteApagados) { continue }   # lista longa: só os mais recentes (a busca pelo nome acha o resto)
        $mostrados++
        $gr = if ($x.ApagadoEm -ge $semana) { 'Apagados esta semana' } else { 'Apagados há mais tempo' }
        if ($gr -ne $grupo) { $grupo = $gr; [void]$a.Lb.Items.Add((New-ItemLista @{ Tipo = 'Grupo'; Nome = $gr } $gr)) }
        $nome = [IO.Path]::GetFileName($x.Rel)
        $l2 = 'Estava em ' + (Format-Onde $x.Backup $x.Rel) + ' · apagado ' + (Format-DiaApagado $x.ApagadoEm)
        [void]$a.Lb.Items.Add((New-ItemLista @{ Tipo = 'Apagado'; X = $x; Nome = $nome; L2 = $l2 } "$nome. $l2"))
    }
    $a.Lb.EndUpdate()
    $n = $lista.Count
    $a.LStatus.Text = $(if ($erro) { "Não foi possível ler os arquivos apagados: $erro" }
                        elseif ($a.Termo) { if ($n) { "Encontramos $n arquivo(s) apagado(s) com esse nome." } else { 'Nenhum arquivo apagado com esse nome.' } }
                        elseif ($n) { 'Clique em "Recuperar" para trazer um arquivo de volta para a pasta onde ele estava.' }
                        else { 'Nenhum arquivo apagado guardado. Quando você apagar algo, ele aparece aqui.' }) +
                      $(if ($n -gt $LimiteApagados) { " Mostrando os $LimiteApagados mais recentes: escreva o nome para achar os outros." } else { '' }) + (Get-TextoAusentes $a.Ausentes)
    if (-not $a.Termo) { $a.LResumo.Text = if ($n) { "$(Format-Numero $n) arquivo(s) apagado(s) guardado(s), ocupando $(Format-GTamanho $bytes)." } else { '' } }
    if ($a.Lb.Items.Count -gt 1) { $a.Lb.SelectedIndex = 1 }
}

function Get-RetanguloRecuperar($lb, [int]$i) {
    $b = $lb.GetItemRectangle($i)
    $w = Get-Px 140; $h = Get-Px 44
    New-Object Drawing.Rectangle ($b.Right - $w - (Get-Px 18)), ($b.Y + [int](($b.Height - (Get-Px 6) - $h) / 2)), $w, $h
}
function Invoke-DesenhoApagado($e) {
    if ($e.Index -lt 0) { return }
    $lb = $script:Apa.Lb; $it = $lb.Items[$e.Index]; $g = $e.Graphics
    if ($it.Tipo -eq 'Grupo') {
        $pinc = New-Object Drawing.SolidBrush $Cor.Fundo; $g.FillRectangle($pinc, $e.Bounds); $pinc.Dispose()
        [Windows.Forms.TextRenderer]::DrawText($g, $it.Nome, (Get-Fonte 15 -Negrito), (New-Object Drawing.Rectangle ($e.Bounds.X + 2), ($e.Bounds.Y + (Get-Px 24)), ($e.Bounds.Width - 4), (Get-Px 40)), $Cor.Texto, $FmtLinha)
        return
    }
    $sel = ($e.State -band [Windows.Forms.DrawItemState]::Selected) -ne 0
    $r = Invoke-FundoLinha $e $sel
    $pad = Get-Px 16; $ic = Get-Px 32
    $g.DrawImage((Get-Icone (Get-IconeArquivo $it.Nome) $ic $Cor.Azul), $r.X + $pad, $r.Y + [int](($r.Height - $ic) / 2), $ic, $ic)
    $br = Get-RetanguloRecuperar $lb $e.Index
    $x = $r.X + 2 * $pad + $ic; $w = $br.X - $x - $pad
    [Windows.Forms.TextRenderer]::DrawText($g, $it.Nome, (Get-Fonte 14 -Negrito), (New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 10)), $w, (Get-Px 28)), $Cor.Texto, $FmtLinha)
    [Windows.Forms.TextRenderer]::DrawText($g, $it.L2, (Get-Fonte 12), (New-Object Drawing.Rectangle $x, ($r.Y + (Get-Px 40)), $w, (Get-Px 24)), $Cor.Suave, $FmtLinha)
    $p = New-Retangulo $br (Get-Px 8)
    $pinc = New-Object Drawing.SolidBrush $Cor.Branco; $g.FillPath($pinc, $p); $pinc.Dispose()
    $pen = New-Object Drawing.Pen $Cor.Azul, 2; $g.DrawPath($pen, $p); $pen.Dispose(); $p.Dispose()
    [Windows.Forms.TextRenderer]::DrawText($g, 'Recuperar', (Get-Fonte 13 -Negrito), $br, $Cor.Azul, ([Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, SingleLine, NoPrefix'))
}

function Restore-Apagado($it) {
    if (-not $it -or $it.Tipo -ne 'Apagado') { return }
    $x = $it.X
    $dest = Get-GCaminhoOrigem $x.Ctx $x.Rel
    $pasta = ConvertTo-GCurto ([IO.Path]::GetDirectoryName($dest))
    if ([IO.File]::Exists($dest)) {
        if ((Show-Dialogo "Já existe um arquivo chamado ""$($it.Nome)"" lá" "Trocar pelo que foi apagado? O de lá continua guardado no backup.`n`nPasta: $pasta" @('Trocar', 'Cancelar') 'Pergunta') -ne 'Trocar') { return }
    }
    try {
        $d = Restore-GArquivo $x.Ctx $x.Rel $x.Caminho
        Remove-LinhaApagado $it
        if ((Show-Dialogo 'Pronto! O arquivo voltou.' """$($it.Nome)"" está de novo na pasta:`n$pasta" @('OK', 'Mostrar a pasta') 'Ok') -eq 'Mostrar a pasta') { Start-Process explorer.exe "/select,`"$(ConvertTo-GCurto $d)`"" }
    } catch { [void](Show-Dialogo 'Não foi possível recuperar' "$((Get-GErroBase $_).Message)`n`nSe houver um arquivo com esse nome aberto em outro programa, feche-o e tente de novo." @('OK') 'Alerta') }
}

# Tira da lista o arquivo que acabou de voltar (e o título do grupo, se ele ficou vazio).
function Remove-LinhaApagado($it) {
    $lb = $script:Apa.Lb; $i = -1
    for ($k = 0; $k -lt $lb.Items.Count; $k++) { $o = $lb.Items[$k]; if ($o.Tipo -eq 'Apagado' -and $o.X.Caminho -eq $it.X.Caminho) { $i = $k; break } }
    if ($i -lt 0) { return }
    $lb.BeginUpdate()
    $lb.Items.RemoveAt($i)
    if ($i -gt 0 -and $lb.Items[$i - 1].Tipo -eq 'Grupo' -and ($i -ge $lb.Items.Count -or $lb.Items[$i].Tipo -eq 'Grupo')) { $lb.Items.RemoveAt($i - 1); $i-- }
    $lb.EndUpdate()
    $script:Apa.Anterior = -1
    if ($i -lt $lb.Items.Count) { $lb.SelectedIndex = $i } elseif ($lb.Items.Count) { $lb.SelectedIndex = $lb.Items.Count - 1 }
    if (-not $lb.Items.Count) { $script:Apa.LStatus.Text = 'Nenhum arquivo apagado para mostrar aqui.' }
}

function Show-LiberarEspaco {
    $al = Get-Alvos
    if (-not $al.Alvos.Count) { [void](Show-Dialogo 'O disco de backup não está conectado' 'Conecte o disco para liberar espaço.' @('OK') 'Alerta'); return }
    $f = New-Object Windows.Forms.Form
    $f.Text = 'Liberar espaço'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.StartPosition = 'CenterParent'
    $f.BackColor = $Cor.Branco; $f.AutoSize = $true; $f.AutoSizeMode = 'GrowAndShrink'; $f.Icon = Get-IconeJanela 'EmDia'
    $g = New-Grade @('P100'); $g.AutoSize = $true; $g.Padding = New-Margem 28 24 28 20
    Add-Linha $g (New-Rotulo 'Liberar espaço no disco de backup' 16 -Negrito)
    Add-Linha $g (New-Rotulo 'Apagar de vez o que foi apagado no computador há mais de:' 13 -largura 560)
    $cb = New-Object Windows.Forms.ComboBox; $cb.DropDownStyle = 'DropDownList'; $cb.Font = Get-Fonte 14; $cb.Width = Get-Px 220; $cb.Margin = New-Margem 0 6 0 6
    $opc = [ordered]@{ '3 meses' = 90; '6 meses' = 180; '1 ano' = 365; '2 anos' = 730 }
    foreach ($k in $opc.Keys) { [void]$cb.Items.Add($k) }
    Add-Linha $g $cb
    $lRes = New-Rotulo '' 13 $Cor.Texto -largura 560; Add-Linha $g $lRes
    Add-Linha $g (New-Rotulo 'O que for apagado aqui sai do backup para sempre. Isso não tem volta.' 12 $Cor.Laranja -Negrito -largura 560)
    $fila = New-Fila; $fila.Margin = New-Margem 0 16 0 0
    $bOk = New-Botao 'Apagar de vez…' 'Perigo'; $bNao = New-Botao 'Cancelar' 'Normal'
    $fila.Controls.AddRange(@($bOk, $bNao)); Add-Linha $g $fila
    $f.Controls.Add($g); $f.CancelButton = $bNao
    $script:Liberar = @{ Alvos = $al.Alvos; Opc = $opc; Cb = $cb; LRes = $lRes; BOk = $bOk; Total = 0; Bytes = 0; Antes = $null }
    $cb.Add_SelectedIndexChanged({
        $L = $script:Liberar; $antes = (Get-Date).Date.AddDays(-$L.Opc[$L.Cb.SelectedItem])
        $n = 0; [int64]$b = 0
        foreach ($x in $L.Alvos) { $r = Get-GResumoLixeira $x.Ctx $antes; $n += $r.Arquivos; $b += $r.Bytes }
        $L.Total = $n; $L.Bytes = $b; $L.Antes = $antes
        $L.LRes.Text = if ($n) { "Isso apagaria de vez $(Format-Numero $n) arquivo(s), liberando $(Format-GTamanho $b)." } else { 'Não há nada apagado há tanto tempo. Nada seria apagado.' }
        $L.BOk.Enabled = $n -gt 0
    })
    $bNao.Add_Click({ $this.FindForm().Close() })
    $bOk.Add_Click({
        $L = $script:Liberar
        if ((Show-Dialogo "Apagar de vez $(Format-Numero $L.Total) arquivo(s) ($(Format-GTamanho $L.Bytes))?" 'Eles saem do backup para sempre. Isso não tem volta.' @('Apagar de vez', 'Cancelar') 'Alerta' -Perigo) -ne 'Apagar de vez') { return }
        $n = 0; foreach ($x in $L.Alvos) { $n += Clear-GLixeiraAntesDe $x.Ctx $L.Antes }
        $this.FindForm().Close()
        [void](Show-Dialogo 'Pronto.' "$(Format-Numero $n) arquivo(s) saíram do backup." @('OK') 'Ok')
        Start-CargaApagados ''
    })
    $cb.SelectedIndex = 2
    [void]$f.ShowDialog($Janela); $f.Dispose()
}

# ═════════════════════════ tela: configurações ═════════════════════════
$script:Cfg = @{}
$AjudaConfig = "Aqui fica o que é preciso para configurar o Guardião. No dia a dia, não precisa mexer.`n`nPastas protegidas: cada cartão é uma pasta que o Guardião copia para o disco de backup. ""Alterar"" muda o que é copiado e para onde; ""Remover"" para de proteger a pasta (o que já foi copiado continua no disco).`n`nTamanho da letra: use A+ para deixar tudo maior."
function New-TelaConfiguracoes {
    $g = New-Moldura 'Configurações' 'Configurações' $AjudaConfig -Rolar
    Add-Linha $g (New-Rotulo 'Esta parte é para quem instalou o Guardião. No dia a dia, não precisa mexer aqui.' 13 $Cor.Suave -largura 900)
    $h = New-Rotulo 'Pastas protegidas' 16 -Negrito; $h.Margin = New-Margem 0 14 0 8; Add-Linha $g $h
    $cartoes = New-Grade @('P100'); $cartoes.AutoSize = $true; $cartoes.Dock = 'Fill'
    Add-Linha $g $cartoes
    $acoes = New-Fila; $acoes.Margin = New-Margem 0 6 0 0
    $bNovo = New-Botao 'Proteger outra pasta' 'Principal' 'mais'; $bNovo.Add_Click({ Invoke-NovoBackup })
    $bConf = New-Botao 'Conferir tudo agora' 'Normal' 'conferir'
    $bConf.Add_Click({ Send-Comando 'sincronizar'; [void](Show-Dialogo 'Conferindo todos os backups' 'O Guardião vai comparar tudo e copiar o que faltar. Você pode continuar usando o computador.' @('OK') 'Ok') })
    $bPausa = New-Botao 'Pausar por 1 hora' 'Normal' 'pausa'
    $bPausa.Add_Click({ if ($script:Estado -and $script:Estado.PausadoAte) { Send-Comando 'retomar' } else { Send-Comando 'pausar' '' 60 } })
    $acoes.Controls.AddRange(@($bNovo, $bConf, $bPausa)); Add-Linha $g $acoes
    $h = New-Rotulo 'Outras opções' 16 -Negrito; $h.Margin = New-Margem 0 22 0 8; Add-Linha $g $h
    $op = New-Cartao $Cor.Branco $Cor.BordaSuave 1 @('P100'); $op.Padding = New-Margem 20 8 20 8
    $cInicio = New-Object Windows.Forms.CheckBox; $cInicio.Text = 'Começar junto com o Windows'
    $cAtual = New-Object Windows.Forms.CheckBox; $cAtual.Text = 'Atualizar o Guardião sozinho'
    foreach ($c in $cInicio, $cAtual) { $c.Font = Get-Fonte 13; $c.AutoSize = $true; $c.Margin = New-Margem 0 10 12 10; $c.Cursor = [Windows.Forms.Cursors]::Hand }
    $cInicio.Checked = $script:Config.IniciarComWindows; $cAtual.Checked = $script:Config.AtualizarAutomaticamente
    $cInicio.Add_CheckedChanged({ try { Set-InicioComWindows $this.Checked } catch { [void](Show-Dialogo 'Não foi possível alterar' "$($_.Exception.Message)" @('OK') 'Alerta') } })
    $cAtual.Add_CheckedChanged({ $script:Config.AtualizarAutomaticamente = $this.Checked; Save-Config })
    Add-Linha $op $cInicio
    $fa = New-Fila; $bAtu = New-Botao 'Procurar atualização agora' 'Link'; $bAtu.BackColor = $Cor.Branco; $bAtu.Add_Click({ Start-ProcuraAtualizacao })
    $fa.Controls.AddRange(@($cAtual, $bAtu)); Add-Linha $op $fa
    $fd = New-Fila
    $cAvisar = New-Object Windows.Forms.CheckBox; $cAvisar.Text = 'Avisar se o disco de backup ficar sem ser conectado por'; $cAvisar.Font = Get-Fonte 13; $cAvisar.AutoSize = $true; $cAvisar.Margin = New-Margem 0 12 8 10; $cAvisar.Cursor = [Windows.Forms.Cursors]::Hand
    $nDias = New-Object Windows.Forms.NumericUpDown; $nDias.Minimum = 1; $nDias.Maximum = 60; $nDias.Font = Get-Fonte 13; $nDias.Width = Get-Px 70; $nDias.Margin = New-Margem 0 8 8 8
    $nDias.AccessibleName = 'Dias sem conectar o disco'
    $dias = [int]$script:Config.AvisarDiscoAusenteDias
    $cAvisar.Checked = $dias -gt 0; $nDias.Value = [math]::Max(1, [math]::Min(60, $(if ($dias -gt 0) { $dias } else { 3 }))); $nDias.Enabled = $cAvisar.Checked
    $lDias = New-Rotulo 'dias' 13; $lDias.Margin = New-Margem 0 12 0 0
    $script:Cfg = @{ Cartoes = $cartoes; BPausa = $bPausa; CAvisar = $cAvisar; NDias = $nDias; Chave = '' }
    $salvarAviso = { $c = $script:Cfg; $c.NDias.Enabled = $c.CAvisar.Checked; $script:Config.AvisarDiscoAusenteDias = $(if ($c.CAvisar.Checked) { [int]$c.NDias.Value } else { 0 }); Save-Config }
    $cAvisar.Add_CheckedChanged($salvarAviso); $nDias.Add_ValueChanged($salvarAviso)
    $fd.Controls.AddRange(@($cAvisar, $nDias, $lDias)); Add-Linha $op $fd
    $fl = New-Fila
    $ll = New-Rotulo 'Tamanho da letra:' 13; $ll.Margin = New-Margem 0 14 14 0
    $bMenos = New-Botao 'A−' 'Normal'; $bMenos.AccessibleName = 'Diminuir a letra'
    $lTam = New-Rotulo $NomeTamanho[$script:Config.TamanhoLetra] 13 -Negrito; $lTam.Margin = New-Margem 4 14 14 0
    $bMais = New-Botao 'A+' 'Normal'; $bMais.Font = Get-Fonte 15 -Negrito; $bMais.AccessibleName = 'Aumentar a letra'
    $bMenos.Enabled = $script:Config.TamanhoLetra -ne 'Normal'; $bMais.Enabled = $script:Config.TamanhoLetra -ne 'MuitoGrande'
    $bMenos.Add_Click({ Set-TamanhoLetra -1 }); $bMais.Add_Click({ Set-TamanhoLetra 1 })
    $fl.Controls.AddRange(@($ll, $bMenos, $lTam, $bMais)); Add-Linha $op $fl
    Add-Linha $g $op
    $rod = New-Fila; $rod.Margin = New-Margem 0 16 0 0
    $bReg = New-Botao 'Ver o registro técnico' 'Link'; $bReg.Add_Click({ Show-Registro })
    $lVer = New-Rotulo ('Versão ' + (Get-GVersaoLocal $Programa)) 12 $Cor.Suave; $lVer.Margin = New-Margem 16 12 0 0
    $rod.Controls.AddRange(@($bReg, $lVer)); Add-Linha $g $rod
    @{ Painel = $g; Foco = $bNovo; Atualizar = { param($forcar) Update-Cartoes $forcar } }
}

function Set-TamanhoLetra([int]$passo) {
    $ordem = @('Normal', 'Grande', 'MuitoGrande')
    $i = [math]::Max(0, [math]::Min(2, [array]::IndexOf($ordem, $script:Config.TamanhoLetra) + $passo))
    if ($ordem[$i] -eq $script:Config.TamanhoLetra) { return }
    $script:Config.TamanhoLetra = $ordem[$i]; Save-Config
    $script:Escala = $EscalaPorTamanho[$ordem[$i]]
    Set-TamanhoJanela
    Show-Tela 'Configuracoes'
}

function Update-Cartoes([bool]$forcar = $false) {
    $c = $script:Cfg; if (-not $c.Cartoes -or $c.Cartoes.IsDisposed) { return }
    $pausado = $script:Estado -and $script:Estado.PausadoAte
    $c.BPausa.Text = if ($pausado) { 'Retomar' } else { 'Pausar por 1 hora' }
    $vivo = Test-ServicoVivo
    $chave = "$vivo;" + ((@($script:Config.Perfis) | ForEach-Object { $e = Get-EstadoPerfil $_.Id; "$($_.Id)|$($_.Nome)|$($_.Origem)|$($_.DestinoPasta)|$($_.Ativo)|$($e.Estado)|$($e.Detalhe)" }) -join ';')
    if (-not $forcar -and $chave -eq $c.Chave) { return }
    $c.Chave = $chave
    $g = $c.Cartoes
    $g.SuspendLayout()
    foreach ($x in @($g.Controls)) { $g.Controls.Remove($x); $x.Dispose() }
    $g.RowStyles.Clear(); $g.RowCount = 0
    if (-not @($script:Config.Perfis).Count) { Add-Linha $g (New-Rotulo 'Nenhuma pasta protegida ainda. Clique em "Proteger outra pasta".' 13 $Cor.Suave) }
    foreach ($p in @($script:Config.Perfis)) { Add-Linha $g (New-CartaoPerfil $p (Get-EstadoPerfil $p.Id) $vivo) }
    $g.ResumeLayout($true)
}

function New-CartaoPerfil($p, $e, [bool]$vivo) {
    $estado = if (-not $p.Ativo) { 'Parado' } elseif (-not $vivo) { 'SemServico' } elseif ($e) { $e.Estado } else { 'Copiando' }
    $problema = $estado -in 'DiscoAusente', 'OrigemAusente', 'Erro', 'Pausado', 'SemServico'
    $corE = Get-CorEstado $estado
    $c = New-Cartao (Get-FundoEstado $estado) $(if ($problema) { $corE } else { $Cor.BordaSuave }) $(if ($problema) { 2 } else { 1 }) @('Auto', 'P100', 'Auto', 'Auto', 'Auto')
    $c.Margin = New-Margem 0 0 0 10
    $pic = New-Object Windows.Forms.PictureBox; $pic.Size = New-Object Drawing.Size (Get-Px 34), (Get-Px 34); $pic.Image = Get-Icone 'pasta' (Get-Px 34) $(if ($problema) { $corE } else { $Cor.Azul }); $pic.Anchor = 'Left'; $pic.Margin = New-Margem 0 0 16 0
    $txt = New-Fila 'TopDown'; $txt.Anchor = 'Left'
    $txt.Controls.Add((New-Rotulo $p.Nome 15 -Negrito))
    $txt.Controls.Add((New-Rotulo "$(ConvertTo-GCurto $p.Origem) → $(Get-NomeDisco $p) · $(Get-TextoTipos $p)" 12 $Cor.Suave -largura 520))
    $linha = switch ($estado) {
        'DiscoAusente' { "O $(Get-NomeDisco $p) está desconectado. Nada se perde: o backup continua quando ele voltar." }
        'OrigemAusente' { 'A pasta não foi encontrada neste computador.' }
        'SemServico' { 'O backup automático não está rodando.' }
        { $_ -in 'Erro', 'Pausado', 'Copiando' } { "$($e.Detalhe)" }
        default { '' }
    }
    if ($linha) { $txt.Controls.Add((New-Rotulo $linha 12 $(if ($problema) { $corE } else { $Cor.Suave }) -Negrito:$problema -largura 520)) }
    $st = New-Fila; $st.WrapContents = $false; $st.Anchor = 'Right'; $st.Margin = New-Margem 12 0 16 0
    $stIc = New-Object Windows.Forms.PictureBox; $stIc.Size = New-Object Drawing.Size (Get-Px 22), (Get-Px 22); $stIc.Margin = New-Margem 0 5 6 0
    $stIc.Image = Get-Icone $(if ($estado -eq 'EmDia') { 'certo' } elseif ($estado -eq 'Copiando') { 'conferir' } else { 'alerta' }) (Get-Px 22) $corE
    $stTx = New-Rotulo $TextoEstado[$estado] 13 $corE -Negrito
    $st.Controls.AddRange(@($stIc, $stTx))
    $bAlt = New-Botao 'Alterar' 'Contorno'; $bAlt.Tag = $p.Id; $bAlt.Anchor = 'Right'
    $bAlt.Add_Click({ Invoke-EditarBackup $this.Tag })
    $bRem = New-Botao 'Remover' 'Link'; $bRem.BackColor = $c.BackColor; $bRem.Tag = $p.Id; $bRem.Anchor = 'Right'; $bRem.Margin = New-Object Windows.Forms.Padding 0
    $bRem.Add_Click({ Remove-Backup $this.Tag })
    $c.Controls.Add($pic, 0, 0); $c.Controls.Add($txt, 1, 0); $c.Controls.Add($st, 2, 0); $c.Controls.Add($bAlt, 3, 0); $c.Controls.Add($bRem, 4, 0)
    $c
}

function Invoke-NovoBackup {
    $p = Show-Assistente $null
    if ($p) {
        $script:Config.Perfis = @($script:Config.Perfis) + $p; Save-Config
        $Tray.ShowBalloonTip(4000, "Backup ""$($p.Nome)"" criado", 'A primeira cópia começou. Você pode fechar a janela: o Guardião continua trabalhando.', 'Info')
        if ($script:Tela) { Show-Tela $script:Tela.Nome }
        Request-TutorialPrimeiraVez
    }
}
function Invoke-EditarBackup([string]$id) {
    $atual = @($script:Config.Perfis) | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if (-not $atual) { return }
    $p = Show-Assistente $atual
    if ($p) { $script:Config.Perfis = @($script:Config.Perfis | ForEach-Object { if ($_.Id -eq $p.Id) { $p } else { $_ } }); Save-Config; Update-Cartoes $true }
}
function Remove-Backup([string]$id) {
    $p = @($script:Config.Perfis) | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if (-not $p) { return }
    $r = Show-Dialogo "Parar de proteger ""$($p.Nome)""?" "Os arquivos já copiados NÃO serão apagados: continuam no disco de backup, na pasta $($p.DestinoPasta)." @('Parar de proteger', 'Cancelar') 'Alerta' -Perigo
    if ($r -eq 'Parar de proteger') { $script:Config.Perfis = @($script:Config.Perfis | Where-Object { $_.Id -ne $id }); Save-Config; Update-Cartoes $true }
}

function Show-Registro {
    $f = New-Object Windows.Forms.Form
    $f.Text = 'Registro técnico'; $f.StartPosition = 'CenterParent'; $f.Size = New-Object Drawing.Size ([math]::Min((Get-Px 900), 1300)), ([math]::Min((Get-Px 560), 900)); $f.Icon = Get-IconeJanela 'EmDia'; $f.BackColor = $Cor.Branco
    $g = New-Grade @('P100'); $g.Dock = 'Fill'; $g.Padding = New-Margem 16 12 16 12
    Add-Linha $g (New-Rotulo 'O que o Guardião fez hoje, o mais recente em cima.' 12 $Cor.Suave)
    $lb = New-Object Windows.Forms.ListBox; $lb.Dock = 'Fill'; $lb.Font = Get-Fonte 10; $lb.HorizontalScrollbar = $true; $lb.IntegralHeight = $false
    $arq = "$Logs\guardiao_$((Get-Date).ToString('yyyy-MM-dd')).log"
    $linhas = @(); if ([IO.File]::Exists($arq)) { try { $linhas = @(Get-Content -LiteralPath $arq -Tail 200 -Encoding UTF8) } catch { } }
    for ($i = $linhas.Count - 1; $i -ge 0; $i--) { [void]$lb.Items.Add($linhas[$i]) }
    if (-not $linhas.Count) { [void]$lb.Items.Add('Nenhuma atividade hoje ainda.') }
    Add-Linha $g $lb 'P100'
    $fila = New-Fila; $fila.Margin = New-Margem 0 10 0 0
    $bF = New-Botao 'Fechar' 'Principal'; $bF.Add_Click({ $this.FindForm().Close() })
    $bPasta = New-Botao 'Abrir a pasta de registros' 'Normal'; $bPasta.Add_Click({ Start-Process explorer.exe "`"$Logs`"" })
    $fila.Controls.AddRange(@($bF, $bPasta)); Add-Linha $g $fila
    $f.Controls.Add($g); $f.CancelButton = $bF
    [void]$f.ShowDialog($Janela); $f.Dispose()
}

# ═════════════════════════ assistente (novo backup / alterar) ═════════════════════════
function Get-Sugestoes {
    $lista = New-Object System.Collections.Generic.List[object]
    function Add([string]$nome, [string]$caminho) { if ($caminho -and [IO.Directory]::Exists($caminho) -and -not ($lista | Where-Object { $_.Caminho -eq $caminho })) { $c = $caminho.TrimEnd('\'); if ($c -match '^[A-Za-z]:$') { $c += '\' }; $lista.Add([pscustomobject]@{ Nome = $nome; Caminho = $c }) } }
    foreach ($info in "$env:LOCALAPPDATA\Dropbox\info.json", "$env:APPDATA\Dropbox\info.json") {
        try { $j = Get-Content -LiteralPath $info -Raw | ConvertFrom-Json; foreach ($t in 'personal', 'business') { if ($j.$t.path) { Add 'Dropbox' $j.$t.path } } } catch { }
    }
    Add 'Dropbox' "$env:USERPROFILE\Dropbox"
    Add 'OneDrive' $env:OneDrive
    foreach ($g in 'G:\Meu Drive', 'G:\My Drive') { Add 'Google Drive' $g }
    Add 'Documentos' ([Environment]::GetFolderPath('MyDocuments'))
    Add 'Área de Trabalho' ([Environment]::GetFolderPath('Desktop'))
    Add 'Imagens' ([Environment]::GetFolderPath('MyPictures'))
    Add 'Downloads' "$env:USERPROFILE\Downloads"
    Add 'Pasta do usuário' $env:USERPROFILE
    Add 'Disco inteiro C:' 'C:\'
    $lista
}

function New-Lista {
    $lv = New-Object Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HideSelection = $false; $lv.MultiSelect = $false
    $lv.Font = Get-Fonte 12; $lv.BorderStyle = 'FixedSingle'
    $lv
}
function New-Caixa([int]$largura = 420) { $t = New-Object Windows.Forms.TextBox; $t.Font = Get-Fonte 13; $t.Width = Get-Px $largura; $t.Margin = New-Margem 0 2 8 6; $t }
function New-Numero([int]$min, [int]$max, [int]$valor) { $n = New-Object Windows.Forms.NumericUpDown; $n.Minimum = $min; $n.Maximum = $max; $n.Value = [math]::Min($max, [math]::Max($min, $valor)); $n.Width = Get-Px 80; $n.Font = Get-Fonte 13; $n.Margin = New-Margem 6 6 6 4; $n }
function New-Opcao([string]$texto) { $r = New-Object Windows.Forms.RadioButton; $r.Text = $texto; $r.AutoSize = $true; $r.Font = Get-Fonte 13 -Negrito; $r.Margin = New-Margem 0 8 6 2; $r.Cursor = [Windows.Forms.Cursors]::Hand; $r }

$PrazosVersao = [ordered]@{ 'sempre' = 0; '30 dias' = 30; '90 dias' = 90; '1 ano' = 365; '2 anos' = 730 }
$TitulosAssistente = 'O que você quer proteger?', 'Que tipos de arquivo?', 'Para onde vai o backup?', 'Quando apagar do backup'
function Show-Assistente($existente) {
    $p = if ($existente) { ConvertTo-GPerfil (ConvertTo-Json $existente -Depth 4 | ConvertFrom-Json) } else { New-GPerfil }
    $f = New-Object Windows.Forms.Form
    $f.Text = $(if ($existente) { "Alterar backup — $($p.Nome)" } else { 'Proteger uma pasta' })
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $f.Size = New-Object Drawing.Size ([math]::Min((Get-Px 860), $area.Width)), ([math]::Min((Get-Px 700), $area.Height))
    $f.StartPosition = 'CenterParent'; $f.MinimizeBox = $false; $f.BackColor = $Cor.Branco; $f.Font = Get-Fonte 12; $f.Icon = Get-IconeJanela 'EmDia'
    $raiz = New-Grade @('P100'); $raiz.Dock = 'Fill'; $raiz.Padding = New-Margem 28 18 28 14
    $passo = New-Rotulo '' 12 $Cor.Azul -Negrito; $titulo = New-Rotulo '' 20 -Negrito
    Add-Linha $raiz $passo; Add-Linha $raiz $titulo
    $area2 = New-Object Windows.Forms.Panel; $area2.Dock = 'Fill'; $area2.Margin = New-Margem 0 8 0 8
    Add-Linha $raiz $area2 'P100'
    $paineis = foreach ($k in 1..4) { $pn = New-Fila 'TopDown'; $pn.AutoSize = $false; $pn.Dock = 'Fill'; $pn.AutoScroll = $true; $pn.Visible = $false; $area2.Controls.Add($pn); $pn }
    $larg = 740

    # Passo 1 — o que proteger
    $p1 = $paineis[0]
    $p1.Controls.Add((New-Rotulo 'Nome deste backup (ex.: Documentos, Fotos)' 13))
    $tNome = New-Caixa 320; $tNome.Text = $p.Nome; $p1.Controls.Add($tNome)
    $p1.Controls.Add((New-Rotulo 'Pasta (ou disco inteiro) que você quer proteger' 13))
    $linha = New-Fila
    $tOrigem = New-Caixa 540; $tOrigem.Text = $p.Origem
    $bEscolher = New-Botao 'Escolher…' 'Normal' 'pasta'
    $bEscolher.Add_Click({
        $A = $script:Ass
        $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = 'Escolha a pasta que o Guardião vai proteger'
        if ($A.TOrigem.Text -and (Test-Path -LiteralPath $A.TOrigem.Text)) { $d.SelectedPath = $A.TOrigem.Text }
        if ($d.ShowDialog($A.Form) -eq 'OK') { $A.TOrigem.Text = $d.SelectedPath; if (-not $A.TNome.Text) { $A.TNome.Text = Split-Path $d.SelectedPath -Leaf } }
    })
    $linha.Controls.AddRange(@($tOrigem, $bEscolher)); $p1.Controls.Add($linha)
    $p1.Controls.Add((New-Rotulo 'Sugestões (clique para escolher):' 12 $Cor.Suave))
    $lvSug = New-Lista; $lvSug.Size = New-Object Drawing.Size (Get-Px $larg), (Get-Px 230); $lvSug.HeaderStyle = 'None'
    [void]$lvSug.Columns.Add('Nome', (Get-Px 200)); [void]$lvSug.Columns.Add('Caminho', (Get-Px 520))
    foreach ($s in Get-Sugestoes) { $it = New-Object Windows.Forms.ListViewItem $s.Nome; [void]$it.SubItems.Add($s.Caminho); $it.Tag = $s; [void]$lvSug.Items.Add($it) }
    $lvSug.Add_SelectedIndexChanged({
        $A = $script:Ass
        if ($this.SelectedItems.Count) { $s = $this.SelectedItems[0].Tag; $A.TOrigem.Text = $s.Caminho; if (-not $A.TNome.Text -or ($A.TNome.Tag -eq 'auto')) { $A.TNome.Text = $s.Nome; $A.TNome.Tag = 'auto' } }
    })
    $p1.Controls.Add($lvSug)

    # Passo 2 — tipos
    $p2 = $paineis[1]
    $rTodos = New-Opcao 'Todos os arquivos'; $rAlguns = New-Opcao 'Só estes tipos:'
    $clGrupos = New-Object Windows.Forms.CheckedListBox; $clGrupos.Size = New-Object Drawing.Size (Get-Px $larg), (Get-Px 210); $clGrupos.CheckOnClick = $true; $clGrupos.BorderStyle = 'FixedSingle'; $clGrupos.Font = Get-Fonte 12
    $grupos = Get-GGrupos
    $extsPerfil = @($p.Extensoes | ForEach-Object { Format-GExtensao $_ })
    foreach ($gk in $grupos.Keys) {
        $marcado = $extsPerfil.Count -gt 0 -and @($grupos[$gk] | Where-Object { $_ -in $extsPerfil }).Count -eq $grupos[$gk].Count
        [void]$clGrupos.Items.Add("$gk   ($($grupos[$gk] -join ' '))", $marcado)
    }
    $todasDosGrupos = @($grupos.Values | ForEach-Object { $_ })
    $tExtras = New-Caixa $larg; $tExtras.Text = (@($extsPerfil | Where-Object { $_ -notin $todasDosGrupos }) -join ', ')
    $tExcl = New-Caixa $larg; $tExcl.Text = (@($p.Exclusoes) -join ', ')
    $rTodos.Checked = $extsPerfil.Count -eq 0; $rAlguns.Checked = -not $rTodos.Checked
    $rTodos.Add_CheckedChanged({ $A = $script:Ass; $A.ClGrupos.Enabled = $A.RAlguns.Checked; $A.TExtras.Enabled = $A.RAlguns.Checked })
    $clGrupos.Enabled = $rAlguns.Checked; $tExtras.Enabled = $rAlguns.Checked
    $p2.Controls.AddRange(@($rTodos, $rAlguns, $clGrupos, (New-Rotulo 'Outras extensões (separadas por vírgula), ex.: .dwg, .skp' 12 $Cor.Suave), $tExtras,
                            (New-Rotulo 'Ignorar (separados por vírgula; aceita *), ex.: node_modules, *.bak, C:\Users\ana\Dropbox\Antigo' 12 $Cor.Suave -largura $larg), $tExcl))

    # Passo 3 — destino
    $p3 = $paineis[2]
    $p3.Controls.Add((New-Rotulo 'Escolha o disco onde o backup vai ficar (HD externo, pendrive ou outro disco):' 13 -largura $larg))
    $lvDiscos = New-Lista; $lvDiscos.Size = New-Object Drawing.Size (Get-Px $larg), (Get-Px 190)
    foreach ($c in @(@('Disco', 80), @('Nome', 250), @('Livre', 120), @('Tamanho', 120), @('Tipo', 120))) { [void]$lvDiscos.Columns.Add($c[0], (Get-Px $c[1])) }
    $lDiscos = New-Rotulo 'Procurando discos…' 12 $Cor.Suave -largura $larg
    $lAviso = New-Rotulo '' 12 $Cor.Laranja -Negrito -largura $larg
    $tPasta = New-Caixa 440; $tPasta.Text = $p.DestinoPasta
    $bRecarregar = New-Botao 'Procurar de novo' 'Normal' 'conferir'
    $p3.Controls.AddRange(@($lvDiscos, $lDiscos, $bRecarregar, (New-Rotulo 'Pasta dentro do disco' 13), $tPasta, $lAviso))

    # Passo 4 — quando apagar (nada sai do backup sem o usuário decidir)
    $p4 = $paineis[3]
    $p4.Controls.Add((New-Rotulo 'Quando você apagar um arquivo no computador:' 15 -Negrito))
    $rSempre = New-Opcao 'Guardar no backup para sempre  (recomendado)'
    $p4.Controls.Add($rSempre)
    $ls = New-Rotulo 'Fica em "Arquivos apagados" até você mesmo decidir apagar.' 12 $Cor.Suave; $ls.Margin = New-Margem 26 0 0 6; $p4.Controls.Add($ls)
    $fPrazo = New-Fila
    $rPrazo = New-Opcao 'Guardar por'
    $nDiasL = New-Numero 1 3650 $(if ($p.DiasLixeira -gt 0) { $p.DiasLixeira } else { 365 }); $nDiasL.AccessibleName = 'Dias para guardar os apagados'
    $lPrazo = New-Rotulo 'dias e depois apagar' 13; $lPrazo.Margin = New-Margem 0 10 0 0
    $fPrazo.Controls.AddRange(@($rPrazo, $nDiasL, $lPrazo)); $p4.Controls.Add($fPrazo)
    $rSempre.Checked = $p.RegraApagados -ne 'Prazo'; $rPrazo.Checked = $p.RegraApagados -eq 'Prazo'
    $nDiasL.Enabled = $rPrazo.Checked
    $rPrazo.Add_CheckedChanged({ $script:Ass.NDiasL.Enabled = $this.Checked })
    $hv = New-Rotulo 'Versões anteriores de cada arquivo:' 15 -Negrito; $hv.Margin = New-Margem 0 18 0 4; $p4.Controls.Add($hv)
    $fVer = New-Fila
    $l1 = New-Rotulo 'Guardar até' 13; $l1.Margin = New-Margem 0 10 0 0
    $nVersoes = New-Numero 0 100 $p.MaxVersoes; $nVersoes.AccessibleName = 'Quantas versões guardar'
    $l2 = New-Rotulo 'versões, por' 13; $l2.Margin = New-Margem 0 10 6 0
    $cbPrazoV = New-Object Windows.Forms.ComboBox; $cbPrazoV.DropDownStyle = 'DropDownList'; $cbPrazoV.Font = Get-Fonte 13; $cbPrazoV.Width = Get-Px 140; $cbPrazoV.Margin = New-Margem 0 6 0 0
    $cbPrazoV.AccessibleName = 'Por quanto tempo guardar as versões'
    foreach ($k in $PrazosVersao.Keys) { [void]$cbPrazoV.Items.Add($k) }
    $kv = @($PrazosVersao.Keys | Where-Object { $PrazosVersao[$_] -eq $p.DiasVersoes })
    if ($kv.Count) { $cbPrazoV.SelectedItem = $kv[0] } else { [void]$cbPrazoV.Items.Add("$($p.DiasVersoes) dias"); $cbPrazoV.SelectedIndex = $cbPrazoV.Items.Count - 1 }
    $fVer.Controls.AddRange(@($l1, $nVersoes, $l2, $cbPrazoV)); $p4.Controls.Add($fVer)
    $lAvisoEsp = New-Rotulo 'Guardar para sempre usa mais espaço. Se o disco ficar cheio, o Guardião avisa e não apaga nada sozinho.' 12 $Cor.Suave -largura $larg; $lAvisoEsp.Margin = New-Margem 0 10 0 6
    $p4.Controls.Add($lAvisoEsp)
    $cNuvem = New-Object Windows.Forms.CheckBox; $cNuvem.AutoSize = $true; $cNuvem.Checked = -not $p.IgnorarSomenteNuvem; $cNuvem.Font = Get-Fonte 12; $cNuvem.MaximumSize = New-Object Drawing.Size (Get-Px $larg), 0
    $cNuvem.Text = 'Baixar arquivos que estão "só na nuvem" (Dropbox, OneDrive) para incluí-los no backup'
    $p4.Controls.Add($cNuvem)
    $lResumo = New-Rotulo '' 12 $Cor.Suave -largura $larg; $lResumo.Margin = New-Margem 0 12 0 0; $p4.Controls.Add($lResumo)

    $rodape = New-Object Windows.Forms.FlowLayoutPanel; $rodape.FlowDirection = 'RightToLeft'; $rodape.AutoSize = $true; $rodape.Dock = 'Fill'; $rodape.WrapContents = $false
    $bAvancar = New-Botao 'Avançar' 'Principal'; $bVoltar = New-Botao 'Voltar' 'Normal' 'voltar'; $bCancelar = New-Botao 'Cancelar' 'Link'; $bCancelar.BackColor = $Cor.Branco
    $rodape.Controls.AddRange(@($bAvancar, $bVoltar, $bCancelar)); Add-Linha $raiz $rodape
    $f.Controls.Add($raiz)
    $f.CancelButton = $bCancelar
    $bCancelar.Add_Click({ $script:Ass.Form.DialogResult = 'Cancel'; $script:Ass.Form.Close() })

    $script:Ass = @{ Form = $f; P = $p; Existente = $existente; Paineis = @($paineis); Titulo = $titulo; Passo = $passo; Atual = 0
                     TNome = $tNome; TOrigem = $tOrigem; RTodos = $rTodos; RAlguns = $rAlguns; ClGrupos = $clGrupos; TExtras = $tExtras; TExcl = $tExcl; Grupos = $grupos
                     LvDiscos = $lvDiscos; LDiscos = $lDiscos; LAviso = $lAviso; TPasta = $tPasta; Busca = $null
                     RSempre = $rSempre; RPrazo = $rPrazo; NDiasL = $nDiasL; NVersoes = $nVersoes; CbPrazoV = $cbPrazoV; CNuvem = $cNuvem; LResumo = $lResumo
                     BVoltar = $bVoltar; BAvancar = $bAvancar }
    $bRecarregar.Add_Click({ Start-BuscaDiscos })
    $lvDiscos.Add_SelectedIndexChanged({ Update-AvisoDisco })
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 300; $tm.Add_Tick({ Update-BuscaDiscos }); $tm.Start()
    $bVoltar.Add_Click({ Show-PassoAssistente ($script:Ass.Atual - 1) })
    $bAvancar.Add_Click({ Invoke-AvancarAssistente })
    Start-BuscaDiscos
    Show-PassoAssistente 0
    if ($Captura) { $f.Add_Shown({ Invoke-CapturaAssistente }) }
    $dono = if ($Janela.Visible) { $Janela } else { $null }
    $r = if ($dono) { $f.ShowDialog($dono) } else { $f.ShowDialog() }
    $tm.Stop(); $tm.Dispose(); Close-Tarefa $script:Ass.Busca; $script:Ass.Busca = $null
    $res = if ($r -eq 'OK') { $f.Tag } else { $null }
    $f.Dispose()
    $res
}

function Start-BuscaDiscos {
    $A = $script:Ass
    Close-Tarefa $A.Busca; $A.Busca = $null
    $A.LvDiscos.Items.Clear(); $A.LDiscos.Text = 'Procurando discos…'
    $ps = [powershell]::Create().AddScript({ param($m) Import-Module $m -DisableNameChecking; @(Get-GDiscos) }).AddArgument((Join-Path $Programa 'Guardiao.psm1'))
    $A.Busca = @{ PS = $ps; H = $ps.BeginInvoke() }
}
function Update-BuscaDiscos {
    $A = $script:Ass; $b = $A.Busca
    if (-not $b -or -not $b.H.IsCompleted) { return }
    $A.Busca = $null
    $discos = @(); try { $discos = @($b.PS.EndInvoke($b.H)) } catch { }
    $b.PS.Dispose()
    foreach ($d in $discos) {
        $it = New-Object Windows.Forms.ListViewItem $d.Letra.TrimEnd('\')
        foreach ($v in @($(if ($d.Rotulo) { $d.Rotulo } else { '(sem nome)' }), (Format-GTamanho $d.Livre), (Format-GTamanho $d.Total), $(if ($d.Tipo -eq 'Removable') { 'Removível' } else { 'Disco' }))) { [void]$it.SubItems.Add($v) }
        $it.Tag = $d; [void]$A.LvDiscos.Items.Add($it)
        if ($A.P.DestinoVolumeId -and $d.VolumeId -eq $A.P.DestinoVolumeId) { $it.Selected = $true }
    }
    $A.LDiscos.Text = if ($discos.Count) { "$($discos.Count) disco(s) encontrado(s). Conectou um disco agora? Clique em ""Procurar de novo""." } else { 'Nenhum disco encontrado. Conecte o disco e clique em "Procurar de novo".' }
}
function Update-AvisoDisco {
    $A = $script:Ass; $A.LAviso.Text = ''
    if (-not $A.LvDiscos.SelectedItems.Count) { return }
    $d = $A.LvDiscos.SelectedItems[0].Tag; $o = $A.TOrigem.Text.Trim()
    if ($o.Length -ge 2 -and $o.Substring(0, 2) -ieq $d.Letra.Substring(0, 2)) {
        $A.LAviso.Text = 'Atenção: este é o mesmo disco da pasta protegida. Isso protege contra arquivos apagados por engano, mas não contra defeito ou perda do disco. Prefira outro disco.'
    }
}

function Show-PassoAssistente([int]$i) {
    $A = $script:Ass
    $A.Atual = $i
    for ($k = 0; $k -lt 4; $k++) { $A.Paineis[$k].Visible = ($k -eq $i) }
    $A.Titulo.Text = $TitulosAssistente[$i]; $A.Passo.Text = "Passo $($i + 1) de 4"
    $A.BVoltar.Visible = $i -gt 0
    $A.BAvancar.Text = if ($i -eq 3) { if ($A.Existente) { 'Salvar' } else { 'Começar o backup' } } else { 'Avançar' }
    if ($i -eq 2 -and -not $A.TPasta.Text) { $A.TPasta.Text = 'Guardião\' + ($A.TNome.Text.Trim() -replace '[\\/:*?"<>|]', '-') }
    if ($i -eq 2) { Update-AvisoDisco }
    if ($i -eq 3 -and $A.LvDiscos.SelectedItems.Count) {
        $d = $A.LvDiscos.SelectedItems[0].Tag
        $tipos = if ($A.RTodos.Checked) { 'todos os arquivos' } else { 'os tipos escolhidos' }
        $A.LResumo.Text = "Resumo: o Guardião vai copiar $tipos de $($A.TOrigem.Text.Trim()) para $($d.Letra)$($A.TPasta.Text.Trim('\')) $(if ($d.Rotulo) { "($($d.Rotulo)) " } else { '' })e depois acompanhar cada alteração."
    }
}

function Test-PassoAssistente([int]$i) {
    $A = $script:Ass; $p = $A.P
    $aviso = { param($t) [void](Show-Dialogo $t '' @('OK') 'Alerta'); $false }
    switch ($i) {
        0 {
            $n = $A.TNome.Text.Trim(); $o = $A.TOrigem.Text.Trim().TrimEnd('\'); if ($o -match '^[A-Za-z]:$') { $o += '\' }
            if (-not $n) { return (& $aviso 'Dê um nome a este backup (ex.: Documentos, Fotos).') }
            if (@($script:Config.Perfis | Where-Object { $_.Nome -eq $n -and $_.Id -ne $p.Id }).Count) { return (& $aviso "Já existe um backup chamado ""$n"".") }
            if (-not $o -or -not [IO.Directory]::Exists($o)) { return (& $aviso 'Escolha uma pasta que exista neste computador.') }
        }
        1 { if ($A.RAlguns.Checked -and $A.ClGrupos.CheckedIndices.Count -eq 0 -and -not $A.TExtras.Text.Trim()) { return (& $aviso 'Marque pelo menos um tipo de arquivo, ou escolha "Todos os arquivos".') } }
        2 {
            if (-not $A.LvDiscos.SelectedItems.Count) { return (& $aviso 'Escolha na lista o disco onde o backup vai ficar.') }
            $pasta = $A.TPasta.Text.Trim().Trim('\')
            if (-not $pasta -or $pasta -match '[/:*?"<>|]') { return (& $aviso 'Digite um nome de pasta válido (ex.: Guardião\Documentos).') }
            $destino = $A.LvDiscos.SelectedItems[0].Tag.Letra + $pasta
            $o = $A.TOrigem.Text.Trim().TrimEnd('\')
            if (($destino + '\').StartsWith($o + '\', [StringComparison]::OrdinalIgnoreCase)) { return (& $aviso 'O backup não pode ficar dentro da própria pasta que está sendo protegida. Escolha outro disco ou outra pasta.') }
            if (($o + '\').StartsWith($destino + '\', [StringComparison]::OrdinalIgnoreCase)) { return (& $aviso 'A pasta protegida não pode ficar dentro da pasta do backup.') }
            $outro = @($script:Config.Perfis | Where-Object { $_.Id -ne $p.Id -and $_.DestinoVolumeId -eq $A.LvDiscos.SelectedItems[0].Tag.VolumeId -and $_.DestinoPasta.Trim('\') -ieq $pasta })
            if ($outro.Count) { return (& $aviso "O backup ""$($outro[0].Nome)"" já usa essa pasta. Escolha outra.") }
        }
    }
    $true
}

# Ao encurtar o prazo dos apagados, mostra quantos arquivos sairiam e pede confirmação ($true = pode salvar).
function Confirm-ReducaoPrazo($antigo, $novo) {
    if (-not $antigo -or $novo.RegraApagados -ne 'Prazo') { return $true }
    if ($antigo.RegraApagados -eq 'Prazo' -and $novo.DiasLixeira -ge $antigo.DiasLixeira) { return $true }
    $b = $null; try { $b = Resolve-GBase $antigo } catch { }
    if (-not $b) {
        # sem o disco não dá para contar, mas a mudança vale assim que ele voltar: pergunta do mesmo jeito
        return (Show-Dialogo "Apagar de vez o que foi apagado há mais de $($novo.DiasLixeira) dias?" "O disco de backup não está conectado, então agora não dá para contar quantos arquivos são.`n`nQuando o disco voltar, os arquivos apagados há mais de $($novo.DiasLixeira) dias saem do backup de vez." @('Continuar', 'Voltar') 'Alerta' -Perigo) -eq 'Continuar'
    }
    $r = Get-GResumoLixeira (New-GContexto $antigo $b $Logs) (Get-Date).Date.AddDays(-$novo.DiasLixeira)
    if (-not $r.Arquivos) { return $true }
    (Show-Dialogo "Com essa mudança, $(Format-Numero $r.Arquivos) arquivo(s) apagado(s) ($(Format-GTamanho $r.Bytes)) vão sair do backup de vez. Continuar?" "São os que foram apagados há mais de $($novo.DiasLixeira) dias. Eles saem na próxima limpeza." @('Continuar', 'Voltar') 'Alerta' -Perigo) -eq 'Continuar'
}

function Invoke-AvancarAssistente {
    $A = $script:Ass; $p = $A.P
    if (-not (Test-PassoAssistente $A.Atual)) { return }
    if ($A.Atual -lt 3) { Show-PassoAssistente ($A.Atual + 1); return }
    $d = $A.LvDiscos.SelectedItems[0].Tag
    $o = $A.TOrigem.Text.Trim().TrimEnd('\'); if ($o -match '^[A-Za-z]:$') { $o += '\' }
    $p.Nome = $A.TNome.Text.Trim(); $p.Origem = $o
    $p.Extensoes = @()
    if ($A.RAlguns.Checked) {
        $exts = New-Object System.Collections.Generic.List[string]
        foreach ($i in $A.ClGrupos.CheckedIndices) { foreach ($e in $A.Grupos[@($A.Grupos.Keys)[$i]]) { if (-not $exts.Contains($e)) { $exts.Add($e) } } }
        foreach ($e in ($A.TExtras.Text -split '[,; ]+')) { $n = Format-GExtensao $e; if ($n -and -not $exts.Contains($n)) { $exts.Add($n) } }
        $p.Extensoes = @($exts)
    }
    $p.Exclusoes = @($A.TExcl.Text -split '[,;]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $ex = $A.Existente
    $mudouDestino = $ex -and ($ex.DestinoVolumeId -ne $d.VolumeId -or $ex.DestinoPasta.Trim('\') -ine $A.TPasta.Text.Trim().Trim('\'))
    $p.DestinoVolumeId = $d.VolumeId; $p.DestinoRotulo = $d.Rotulo; $p.DestinoUltimaLetra = $d.Letra; $p.DestinoPasta = $A.TPasta.Text.Trim().Trim('\')
    $p.RegraApagados = if ($A.RPrazo.Checked) { 'Prazo' } else { 'Sempre' }
    $p.DiasLixeira = [int]$A.NDiasL.Value
    $p.MaxVersoes = [int]$A.NVersoes.Value
    $sel = "$($A.CbPrazoV.SelectedItem)"
    $p.DiasVersoes = if ($PrazosVersao.Contains($sel)) { $PrazosVersao[$sel] } else { [int]($sel -replace '\D', '') }
    $p.IgnorarSomenteNuvem = -not $A.CNuvem.Checked
    if ($ex -and -not $mudouDestino -and -not (Confirm-ReducaoPrazo $ex $p)) { return }
    if ($mudouDestino) { [void](Show-Dialogo 'O destino mudou' 'O backup novo começa do zero no novo local. O backup antigo continua onde estava (não é apagado).') }
    $A.Form.Tag = $p; $A.Form.DialogResult = 'OK'; $A.Form.Close()
}

# ═════════════════════════ tutorial ═════════════════════════
$PassosTutorial = @(
    @{ Alvo = 'Quadro'; Titulo = 'Este quadro diz se está tudo bem'; Texto = "Verde, com o sinal de certo: seus arquivos estão guardados no backup. Você não precisa fazer nada.`n`nSe ele ficar laranja, ele explica o que aconteceu e o que fazer, com palavras simples." }
    @{ Alvo = 'BProcurar'; Titulo = 'Procurar um arquivo'; Texto = "Aqui você acha qualquer arquivo, pelo nome ou por palavras do texto, e vê todas as versões dele.`n`nDá para abrir uma versão só para ver, sem mudar nada, ou recuperá-la." }
    @{ Alvo = 'BApagados'; Titulo = 'Apagou sem querer?'; Texto = "Ele continua guardado aqui. É só clicar em ""Recuperar"" e ele volta para a pasta onde estava." }
    @{ Alvo = 'Rodape'; Titulo = 'Pode fechar a janela'; Texto = "O Guardião continua trabalhando perto do relógio.`n`nClique no escudo para abrir de novo. Para rever este passo a passo, clique em ""Como usar""." }
)
function Show-Tutorial {
    if (-not $script:Tela -or $script:Tela.Nome -ne 'Inicio') { Show-Tela 'Inicio' }
    Show-Janela; $Janela.Refresh(); [Windows.Forms.Application]::DoEvents()
    $sombra = New-Object Windows.Forms.Form
    $sombra.FormBorderStyle = 'None'; $sombra.BackColor = [Drawing.Color]::Black; $sombra.Opacity = 0.6; $sombra.ShowInTaskbar = $false
    $sombra.StartPosition = 'Manual'; $sombra.Bounds = $Janela.RectangleToScreen($Janela.ClientRectangle)
    $balao = New-Object Windows.Forms.Form
    $balao.FormBorderStyle = 'None'; $balao.BackColor = $Cor.Branco; $balao.ShowInTaskbar = $false; $balao.StartPosition = 'Manual'; $balao.KeyPreview = $true
    $balao.Width = Get-Px 600
    $g = New-Grade @('P100'); $g.Dock = 'Fill'; $g.Padding = New-Margem 28 22 28 20
    $g.Add_Paint({ $pen = New-Object Drawing.Pen $Cor.Azul, 3; $_.Graphics.DrawRectangle($pen, 1, 1, $this.Width - 3, $this.Height - 3); $pen.Dispose() })
    $lPasso = New-Rotulo '' 12 $Cor.Azul -Negrito; $lT = New-Rotulo '' 18 -Negrito -largura 540; $lX = New-Rotulo '' 14 -largura 540
    $pontos = New-Rotulo '' 14 $Cor.Azul
    $fila = New-Fila; $fila.Margin = New-Margem 0 14 0 0
    $bProx = New-Botao 'Próximo' 'Principal'; $bVolta = New-Botao 'Voltar' 'Normal'; $bPular = New-Botao 'Pular o tutorial' 'Link'; $bPular.BackColor = $Cor.Branco
    $fila.Controls.AddRange(@($bProx, $bVolta, $bPular))
    foreach ($c in $lPasso, $lT, $lX, $pontos, $fila) { Add-Linha $g $c }
    $balao.Controls.Add($g)
    $script:Tut = @{ Sombra = $sombra; Balao = $balao; Grade = $g; LPasso = $lPasso; LT = $lT; LX = $lX; Pontos = $pontos; BProx = $bProx; BVolta = $bVolta; I = 0 }
    $bProx.Add_Click({ if ($script:Tut.I -ge $PassosTutorial.Count - 1) { $script:Tut.Balao.Close() } else { Show-PassoTutorial ($script:Tut.I + 1) } })
    $bVolta.Add_Click({ Show-PassoTutorial ($script:Tut.I - 1) })
    $bPular.Add_Click({ $script:Tut.Balao.Close() })
    $balao.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $this.Close() } })
    $balao.AcceptButton = $bProx
    $sombra.Show($Janela)
    $balao.Add_Shown({ Show-PassoTutorial 0; if ($Captura) { Invoke-CapturaTutorial } })
    [void]$balao.ShowDialog($sombra)
    $sombra.Close(); $sombra.Dispose(); $balao.Dispose()
    if (-not $script:Config.TutorialVisto -and -not $Captura) { $script:Config.TutorialVisto = $true; Save-Config }
}
function Show-PassoTutorial([int]$i) {
    $T = $script:Tut; $T.I = $i
    $ps = $PassosTutorial[$i]
    $alvo = $script:Ini[$ps.Alvo]
    $T.LPasso.Text = "Passo $($i + 1) de $($PassosTutorial.Count)"; $T.LT.Text = $ps.Titulo; $T.LX.Text = $ps.Texto
    $T.Pontos.Text = ((0..($PassosTutorial.Count - 1)) | ForEach-Object { if ($_ -eq $i) { '●' } else { '○' } }) -join ' '
    $T.BVolta.Visible = $i -gt 0; $T.BProx.Text = if ($i -eq $PassosTutorial.Count - 1) { 'Terminar' } else { 'Próximo' }
    $T.Balao.Height = $T.Grade.GetPreferredSize((New-Object Drawing.Size $T.Balao.Width, 0)).Height
    $sb = $T.Sombra.Bounds
    $ra = $alvo.RectangleToScreen($alvo.ClientRectangle); $ra.Inflate(8, 8)
    $reg = New-Object Drawing.Region (New-Object Drawing.Rectangle 0, 0, $sb.Width, $sb.Height)
    $reg.Exclude((New-Object Drawing.Rectangle ($ra.X - $sb.X), ($ra.Y - $sb.Y), $ra.Width, $ra.Height))
    $T.Sombra.Region = $reg
    $y = if ($ra.Bottom + 16 + $T.Balao.Height -le $sb.Bottom) { $ra.Bottom + 16 } else { [math]::Max($sb.Y + 8, $ra.Y - 16 - $T.Balao.Height) }
    $x = [math]::Max($sb.X + 16, [math]::Min($ra.X, $sb.Right - $T.Balao.Width - 16))
    $T.Balao.Location = New-Object Drawing.Point $x, $y
}

# ═════════════════════════ ícone perto do relógio ═════════════════════════
$Tray = New-Object Windows.Forms.NotifyIcon
$Tray.Icon = Get-IconeJanela 'EmDia'; $Tray.Text = 'Guardião de Arquivos'
$menu = New-Object Windows.Forms.ContextMenuStrip; $menu.Font = Get-Fonte 11
function Add-ItemMenu($itens, [string]$texto, [scriptblock]$acao) { $i = New-Object Windows.Forms.ToolStripMenuItem $texto; $i.Add_Click($acao); [void]$itens.Add($i); $i }
$miAbrir = Add-ItemMenu $menu.Items 'Abrir o Guardião' { Show-Janela; Show-Tela 'Inicio' }; $miAbrir.Font = Get-Fonte 11 -Negrito
[void](Add-ItemMenu $menu.Items 'Procurar um arquivo' { Show-Janela; Show-Tela 'Procurar' })
[void](Add-ItemMenu $menu.Items 'Arquivos apagados' { Show-Janela; Show-Tela 'Apagados' })
[void]$menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
$miPausar = New-Object Windows.Forms.ToolStripMenuItem 'Pausar'; [void]$menu.Items.Add($miPausar)
[void](Add-ItemMenu $miPausar.DropDownItems '1 hora' { Send-Comando 'pausar' '' 60 })
[void](Add-ItemMenu $miPausar.DropDownItems '4 horas' { Send-Comando 'pausar' '' 240 })
[void](Add-ItemMenu $miPausar.DropDownItems 'Até eu retomar' { Send-Comando 'pausar' '' 0 })
$miRetomar = Add-ItemMenu $menu.Items 'Retomar' { Send-Comando 'retomar' }
[void](Add-ItemMenu $menu.Items 'Sair' {
    $r = Show-Dialogo 'Fechar o Guardião?' 'O backup automático vai parar até você abrir o Guardião de novo ou reiniciar o computador.' @('Continuar protegendo', 'Fechar') 'Alerta'
    if ($r -eq 'Fechar') { Send-Comando 'sair'; Close-App }
})
$Tray.ContextMenuStrip = $menu
$Tray.Add_MouseClick({ if ($_.Button -eq 'Left') { Show-Janela } })
$Tray.Visible = -not $Captura

function Show-Janela {
    if (-not $Janela.Visible) { $Janela.Show() }
    if ($Janela.WindowState -eq 'Minimized') { $Janela.WindowState = 'Normal' }
    $Janela.Activate(); $Janela.BringToFront()
}
$script:AvisouBandeja = $false
$script:Saindo = $false
$Janela.Add_FormClosing({
    if (-not $script:Saindo -and $_.CloseReason -eq 'UserClosing') {
        $_.Cancel = $true; $Janela.Hide()
        if ($script:Tela -and $script:Tela.Nome -ne 'Inicio') { Show-Tela 'Inicio' }
        if (-not $script:AvisouBandeja) { $script:AvisouBandeja = $true; $Tray.ShowBalloonTip(4000, 'O Guardião continua protegendo', 'Ele fica aqui perto do relógio. Clique no escudo para abrir.', 'Info') }
    }
})
function Close-App { $script:Saindo = $true; $Tray.Visible = $false; $Timer.Stop(); [Windows.Forms.Application]::Exit() }

# ═════════════════════════ atualização do programa ═════════════════════════
$ArqAtualizacao = "$Dados\atualizacao.json"
$script:ProcuraManualEm = $null
$script:AtualizacaoEm = if ([IO.File]::Exists($ArqAtualizacao)) { [IO.File]::GetLastWriteTimeUtc($ArqAtualizacao) } else { [datetime]::MinValue }
function Start-ProcuraAtualizacao {
    $c = Get-GComandoOculto "$Programa\atualizar.ps1" "-Dados `"$Dados`" -Forcar"
    Start-Process -FilePath $c.Exe -ArgumentList $c.Args -WindowStyle Hidden
    $script:ProcuraManualEm = Get-Date
    $Tray.ShowBalloonTip(3000, 'Guardião de Arquivos', 'Procurando versão nova…', 'Info')
}
# Resposta da procura manual (o atualizador grava atualizacao.json)
function Update-Atualizacao {
    if (-not $script:ProcuraManualEm) { return }
    if (((Get-Date) - $script:ProcuraManualEm).TotalMinutes -gt 3) { $script:ProcuraManualEm = $null; return }
    if (-not [IO.File]::Exists($ArqAtualizacao)) { return }
    $em = [IO.File]::GetLastWriteTimeUtc($ArqAtualizacao)
    if ($em -eq $script:AtualizacaoEm) { return }
    $script:AtualizacaoEm = $em; $script:ProcuraManualEm = $null
    try { $r = [IO.File]::ReadAllText($ArqAtualizacao, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { return }
    switch -Wildcard ($r.Resultado) {
        'EmDia' { $Tray.ShowBalloonTip(4000, 'Guardião está atualizado', "Você já tem a versão mais nova ($($r.Local)).", 'Info') }
        'SemVersoes' { $Tray.ShowBalloonTip(4000, 'Guardião de Arquivos', 'Nenhuma versão publicada no GitHub ainda.', 'Info') }
        'Instalando' { $Tray.ShowBalloonTip(4000, 'Atualizando o Guardião', "Instalando a versão $($r.Remota). Ele fecha e abre de novo sozinho.", 'Info') }
        'Erro*' { $Tray.ShowBalloonTip(6000, 'Não foi possível atualizar', ($r.Resultado -replace '^Erro: ', ''), 'Warning') }
    }
}
# Depois de uma atualização: avisa uma vez qual versão foi instalada
function Show-AvisoVersaoNova {
    $atual = Get-GVersaoLocal $Programa
    $arq = "$Dados\versao-vista.txt"
    $vista = try { (Get-Content -LiteralPath $arq -TotalCount 1 -ErrorAction Stop).Trim() } catch { '' }
    if ($vista -eq $atual) { return }
    try { [IO.File]::WriteAllText($arq, $atual) } catch { }
    if ($vista) { $Tray.ShowBalloonTip(6000, 'Guardião atualizado', "Agora na versão $atual. Seus backups continuam normalmente.", 'Info') }
}

# ═════════════════════════ atualização periódica ═════════════════════════
$script:ConfigEm = if ([IO.File]::Exists($ArqConfig)) { [IO.File]::GetLastWriteTimeUtc($ArqConfig) } else { [datetime]::MinValue }
$script:EstadoAnterior = @{}
$script:UltimaTentativaServico = [datetime]::MinValue
$ArqAvisos = "$Dados\avisos.json"
$script:Avisos = @{}
try { $o = [IO.File]::ReadAllText($ArqAvisos) | ConvertFrom-Json; foreach ($pr in $o.PSObject.Properties) { $script:Avisos[$pr.Name] = "$($pr.Value)" } } catch { }

# Aviso de disco esquecido: no máximo uma vez por dia, depois de N dias sem conectar.
function Update-AvisoDiscoEsquecido {
    $n = [int]$script:Config.AvisarDiscoAusenteDias
    if ($n -le 0 -or -not $script:Estado) { return }
    $hoje = (Get-Date).ToString('yyyy-MM-dd')
    foreach ($e in @($script:Estado.Perfis)) {
        if ($e.Estado -ne 'DiscoAusente' -or -not $e.DiscoVistoEm) { continue }
        $dias = [int][math]::Floor(((Get-Date) - [datetime]$e.DiscoVistoEm).TotalDays)
        if ($dias -lt $n -or $script:Avisos[$e.Id] -eq $hoje) { continue }
        $p = @($script:Config.Perfis | Where-Object { $_.Id -eq $e.Id })[0]
        $disco = if ($p) { Get-NomeDisco $p } else { 'disco de backup' }
        $Tray.ShowBalloonTip(10000, "O $disco não é conectado há $dias dias", "Conecte-o para o backup de $($e.Nome) continuar.", 'Warning')
        $script:Avisos[$e.Id] = $hoje
        try { Save-GTextoAtomico $ArqAvisos (ConvertTo-Json -InputObject $script:Avisos) } catch { }
        break
    }
}

function Update-Tudo {
    if ($evSair.WaitOne(0)) { Close-App; return }
    if ($evMostrar.WaitOne(0)) { Show-Janela }
    $em = if ([IO.File]::Exists($ArqConfig)) { [IO.File]::GetLastWriteTimeUtc($ArqConfig) } else { [datetime]::MinValue }
    if ($em -ne $script:ConfigEm) { $script:ConfigEm = $em; $script:Config = Read-GConfig $ArqConfig }
    $arqEstado = "$Dados\estado.json"
    $ee = if ([IO.File]::Exists($arqEstado)) { [IO.File]::GetLastWriteTimeUtc($arqEstado) } else { [datetime]::MinValue }
    if ($ee -ne $script:EstadoEm) { $script:EstadoEm = $ee; $script:Estado = Read-GEstado $Dados }
    $g = Get-EstadoGeral
    if (-not $Captura -and $g.Estado -eq 'SemServico' -and @($script:Config.Perfis).Count -and ((Get-Date) - $script:UltimaTentativaServico).TotalSeconds -gt 60) {
        $script:UltimaTentativaServico = Get-Date
        try { Start-GServico $Programa $Dados } catch { }
    }
    $Tray.Icon = Get-IconeJanela $g.Estado
    $tip = "Guardião — $($g.Titulo)"; if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 63) }; $Tray.Text = $tip
    $Janela.Icon = $Tray.Icon
    $pausado = $script:Estado -and $script:Estado.PausadoAte
    $miRetomar.Visible = [bool]$pausado; $miPausar.Visible = -not $pausado
    Update-Atualizacao
    Clear-TarefasSoltas
    if ($script:Estado) {
        foreach ($e in @($script:Estado.Perfis)) {
            $ant = $script:EstadoAnterior[$e.Id]
            if ($ant -and $ant -ne $e.Estado) {
                if ($e.Estado -eq 'DiscoAusente') { $Tray.ShowBalloonTip(6000, 'Disco de backup desconectado', "$($e.Nome): nada se perde. O backup continua quando o disco for conectado de novo.", 'Warning') }
                elseif ($ant -eq 'DiscoAusente') { $Tray.ShowBalloonTip(5000, 'Disco de backup conectado', "$($e.Nome): conferindo o que mudou enquanto ele estava fora.", 'Info') }
                elseif ($e.Estado -eq 'Erro') { $Tray.ShowBalloonTip(6000, 'O Guardião precisa de atenção', "$($e.Nome): $($e.Detalhe)", 'Error') }
            }
            $script:EstadoAnterior[$e.Id] = $e.Estado
        }
    }
    Update-AvisoDiscoEsquecido
    if ($Janela.Visible -and $script:Tela -and $script:Tela.Atualizar) { & $script:Tela.Atualizar $false }
}
$Timer = New-Object Windows.Forms.Timer; $Timer.Interval = 2000
$Timer.Add_Tick({ try { Update-Tudo } catch { try { [IO.File]::AppendAllText("$Logs\interface-falhas.log", "$(Get-Date -f s)  $($_.Exception.Message)`r`n$($_.ScriptStackTrace)`r`n") } catch { } } })

# Tutorial na primeira vez que a janela aparece com pelo menos um backup.
$script:TutorialAgendado = $false
function Request-TutorialPrimeiraVez {
    if ($Captura -or $script:Config.TutorialVisto -or $script:TutorialAgendado -or -not @($script:Config.Perfis).Count) { return }
    $script:TutorialAgendado = $true
    $t = New-Object Windows.Forms.Timer; $t.Interval = 800
    $t.Add_Tick({ $this.Stop(); $this.Dispose(); $script:TutorialAgendado = $false; if ($Janela.Visible -and -not $script:Config.TutorialVisto) { Show-Tutorial } })
    $t.Start()
}
$Janela.Add_VisibleChanged({ if ($Janela.Visible) { if ($script:Tela -and $script:Tela.Atualizar) { & $script:Tela.Atualizar $true }; Request-TutorialPrimeiraVez } })

# ═════════════════════════ capturas de tela (testes e documentação) ═════════════════════════
function Wait-Ate([scriptblock]$cond, [int]$segundos = 15) {
    $fim = (Get-Date).AddSeconds($segundos)
    while (-not (& $cond) -and (Get-Date) -lt $fim) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
}
function Add-Verificacao([string]$nome, [bool]$ok, [string]$detalhe) {
    [IO.Directory]::CreateDirectory($Captura) | Out-Null
    [IO.File]::AppendAllText("$Captura\verificacoes.txt", "$(if ($ok) { 'ok' } else { 'FALHOU' }): $nome ($detalhe)`r`n", (New-Object Text.UTF8Encoding $false))
}
function Save-Captura($form, [string]$nome) {
    [IO.Directory]::CreateDirectory($Captura) | Out-Null
    $form.Refresh(); [Windows.Forms.Application]::DoEvents()
    $bmp = New-Object Drawing.Bitmap $form.Width, $form.Height
    $form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $form.Width, $form.Height))
    $bmp.Save("$Captura\$nome.png", [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}
# O tutorial usa janelas sobrepostas: monta a imagem desenhando janela, sombra e balão (não depende da escala da tela).
function Invoke-CapturaTutorial {
    [IO.Directory]::CreateDirectory($Captura) | Out-Null
    $T = $script:Tut; $Janela.Refresh(); $T.Balao.Refresh(); [Windows.Forms.Application]::DoEvents()
    $bmp = New-Object Drawing.Bitmap $Janela.Width, $Janela.Height
    $Janela.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $Janela.Width, $Janela.Height))
    $g = [Drawing.Graphics]::FromImage($bmp)
    $cliente = $Janela.PointToScreen([Drawing.Point]::Empty)
    $reg = $T.Sombra.Region.Clone(); $reg.Translate($cliente.X - $Janela.Left, $cliente.Y - $Janela.Top)
    $pinc = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(153, 0, 0, 0)); $g.FillRegion($pinc, $reg); $pinc.Dispose(); $reg.Dispose()
    $bb = New-Object Drawing.Bitmap $T.Balao.Width, $T.Balao.Height
    $T.Balao.DrawToBitmap($bb, (New-Object Drawing.Rectangle 0, 0, $T.Balao.Width, $T.Balao.Height))
    $g.DrawImage($bb, $T.Balao.Left - $Janela.Left, $T.Balao.Top - $Janela.Top); $bb.Dispose(); $g.Dispose()
    $bmp.Save("$Captura\tutorial-1.png", [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    $T.Balao.Close()
}
function Invoke-CapturaAssistente {
    $A = $script:Ass
    Save-Captura $A.Form 'assistente-1'
    Show-PassoAssistente 1; Save-Captura $A.Form 'assistente-2'
    if (-not $A.TNome.Text) { $A.TNome.Text = 'Documentos'; $A.TOrigem.Text = [Environment]::GetFolderPath('MyDocuments') }
    Show-PassoAssistente 2
    Wait-Ate { $A.LvDiscos.Items.Count -gt 0 } 10
    if ($A.LvDiscos.Items.Count -and -not $A.LvDiscos.SelectedItems.Count) { $A.LvDiscos.Items[0].Selected = $true }
    Save-Captura $A.Form 'assistente-3'
    Show-PassoAssistente 3; Save-Captura $A.Form 'assistente-4'
    $A.Form.Close()
}
if ($Captura) {
    $Janela.ShowInTaskbar = $false
    $Janela.Add_Shown({
        Update-Tudo; Show-Tela 'Inicio'; Save-Captura $Janela 'inicio'
        Show-Tela 'Configuracoes'; Save-Captura $Janela 'configuracoes'
        Show-Tela 'Procurar'
        $termo = if ($env:GUARDIAO_CAPTURA_TERMO) { $env:GUARDIAO_CAPTURA_TERMO } else { 'aluguel' }
        $script:Pro.RbTexto.Checked = $true; $script:Pro.TBusca.Text = $termo; Start-Busca
        Wait-Ate { -not $script:Pro.Busca } 30
        $mais = 0; for ($i = 0; $i -lt $script:Pro.LbRes.Items.Count; $i++) { $r = $script:Pro.LbRes.Items[$i].R; $n = @(Get-GVersoes $r.Ctx $r.Rel).Count; if ($n -gt $mais) { $mais = $n; $script:Pro.LbRes.SelectedIndex = $i } }
        Save-Captura $Janela 'procurar'
        # verificações (o teste das telas lê verificacoes.txt): busca por nome mostra quantas versões há
        $script:Pro.RbNome.Checked = $true; $script:Pro.TBusca.Text = 'contrato'; Start-Busca
        Wait-Ate { -not $script:Pro.Busca } 30
        Add-Verificacao 'busca por nome diz quantas versões' (@($script:Pro.LbRes.Items | Where-Object { $_.L3 -match '\d+ versões guardadas' }).Count -gt 0) "$(@($script:Pro.LbRes.Items | ForEach-Object { $_.L3 }) -join ' | ')"
        Show-Tela 'Apagados'; Wait-Ate { -not $script:Apa.Carga } 30; Save-Captura $Janela 'apagados'
        $lb = $script:Apa.Lb
        $grupos = @(for ($i = 0; $i -lt $lb.Items.Count; $i++) { if ($lb.Items[$i].Tipo -eq 'Grupo') { $i } })
        if ($grupos.Count -ge 2) {
            $lb.SelectedIndex = $grupos[1] + 1; $lb.SelectedIndex = $grupos[1]
            Add-Verificacao 'seta para cima pula o título do grupo' ($lb.SelectedIndex -eq $grupos[1] - 1) "ficou em $($lb.SelectedIndex)"
        } else { Add-Verificacao 'seta para cima pula o título do grupo' $false "só $($grupos.Count) grupo(s)" }
        $antes = $lb.Items.Count; $esperado = $antes - 1 - [int]($antes -lt 3 -or $lb.Items[2].Tipo -eq 'Grupo')
        Remove-LinhaApagado $lb.Items[1]
        Add-Verificacao 'recuperado sai da lista (e o título do grupo, se ficou vazio)' ($lb.Items.Count -eq $esperado) "$antes → $($lb.Items.Count)"
        $tm = New-Object Windows.Forms.Timer; $tm.Interval = 400
        $tm.Add_Tick({
            $this.Stop(); $f = @([Windows.Forms.Application]::OpenForms)[-1]
            if ($f -eq $Janela) { Add-Verificacao 'confirmação abriu' $false ''; return }
            Save-Captura $f 'confirmar'
            Add-Verificacao 'Enter escolhe a opção segura' ($f.AcceptButton.Text -eq 'Cancelar') "Enter = $($f.AcceptButton.Text)"
            $f.Close()
        })
        $tm.Start()
        [void](Show-Dialogo 'Apagar de vez 3 arquivo(s) (1,2 MB)?' 'Eles saem do backup para sempre. Isso não tem volta.' @('Apagar de vez', 'Cancelar') 'Alerta' -Perigo)
        $tm.Dispose()
        Show-Tutorial
        [void](Show-Assistente $null)
        Close-App
    })
    Show-Tela 'Inicio'
    $Janela.Show()
    [Windows.Forms.Application]::Run()
    exit 0
}

# ═════════════════════════ início ═════════════════════════
try { Clear-VersoesAbertas } catch { }
$Timer.Start()
Show-AvisoVersaoNova
Show-Tela 'Inicio'
Update-Tudo
if (-not $Bandeja) {
    if (-not @($script:Config.Perfis).Count) { $Janela.Add_Shown({ Invoke-NovoBackup }) }
    Show-Janela
}
[Windows.Forms.Application]::Run()
$Tray.Dispose()
try { $mutex.ReleaseMutex() } catch { }
