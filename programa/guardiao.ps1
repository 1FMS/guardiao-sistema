#requires -Version 5.1
<#
  Guardião de Arquivos — interface: ícone perto do relógio, janela principal, assistente de backup e restauração.
  O backup em si roda no serviço (servico.ps1); a interface só configura e mostra.
#>
param(
    [string]$Dados = (Join-Path (Split-Path $PSScriptRoot) 'dados'),
    [switch]$Bandeja,
    [string]$Captura = ''      # uso interno/testes: salva imagens das telas nesta pasta e sai
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Import-Module (Join-Path $PSScriptRoot 'Guardiao.psm1') -Force -DisableNameChecking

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

[Windows.Forms.Application]::EnableVisualStyles()

# ───────── visual ─────────
$Cor = @{
    Fundo = [Drawing.Color]::FromArgb(247, 248, 250); Branco = [Drawing.Color]::White
    Texto = [Drawing.Color]::FromArgb(32, 33, 36); Suave = [Drawing.Color]::FromArgb(95, 99, 104)
    Destaque = [Drawing.Color]::FromArgb(26, 115, 232); DestaqueEscuro = [Drawing.Color]::FromArgb(23, 78, 166)
    Verde = [Drawing.Color]::FromArgb(30, 142, 62); Azul = [Drawing.Color]::FromArgb(26, 115, 232)
    Amarelo = [Drawing.Color]::FromArgb(227, 116, 0); Vermelho = [Drawing.Color]::FromArgb(217, 48, 37)
    Cinza = [Drawing.Color]::FromArgb(128, 134, 139); Borda = [Drawing.Color]::FromArgb(218, 220, 224)
}
$Fonte = @{
    Base = New-Object Drawing.Font('Segoe UI', 9.5)
    Negrito = New-Object Drawing.Font('Segoe UI Semibold', 9.5)
    Titulo = New-Object Drawing.Font('Segoe UI Semibold', 15)
    Sub = New-Object Drawing.Font('Segoe UI', 10.5)
    Secao = New-Object Drawing.Font('Segoe UI Semibold', 11)
}
$TextoEstado = @{ EmDia = 'Em dia'; Copiando = 'Copiando'; DiscoAusente = 'Disco desconectado'; OrigemAusente = 'Origem não encontrada'
                  Pausado = 'Pausado'; Erro = 'Precisa de atenção'; Parado = 'Desativado'; SemServico = 'Backup parado' }
function Get-CorEstado([string]$e) {
    switch ($e) { 'EmDia' { $Cor.Verde } 'Copiando' { $Cor.Azul } { $_ -in 'DiscoAusente', 'OrigemAusente', 'Pausado' } { $Cor.Amarelo }
                  { $_ -in 'Erro', 'SemServico' } { $Cor.Vermelho } default { $Cor.Cinza } }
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
    $ponto = { param($x, $y) New-Object Drawing.PointF ([single]($x * $s)), ([single]($y * $s)) }
    switch ($estado) {
        { $_ -in 'EmDia', 'Parado' } { $g.DrawLines($c, [Drawing.PointF[]]@((& $ponto 9.5 16), (& $ponto 14 20.5), (& $ponto 22.5 11))) }
        'Copiando' {
            $g.DrawArc($c, [single](9 * $s), [single](8.5 * $s), [single](14 * $s), [single](14 * $s), 200, 250)
            $g.DrawLines($c, [Drawing.PointF[]]@((& $ponto 9 9.5), (& $ponto 9.5 14), (& $ponto 14 13)))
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
$Icones = @{}
function Get-Icone([string]$estado) {
    if (-not $Icones[$estado]) { $Icones[$estado] = [Drawing.Icon]::FromHandle((New-Escudo 32 $estado).GetHicon()) }
    $Icones[$estado]
}
$Imagens = @{}
function Get-ImagemEscudo([string]$estado) { if (-not $Imagens[$estado]) { $Imagens[$estado] = New-Escudo 56 $estado }; $Imagens[$estado] }

function New-Rotulo([string]$texto, $fonte = $Fonte.Base, $cor = $Cor.Texto) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $texto; $l.Font = $fonte; $l.ForeColor = $cor; $l.AutoSize = $true; $l.Margin = New-Object Windows.Forms.Padding 0, 6, 0, 3
    $l
}
function New-Botao([string]$texto, [bool]$principal = $false) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $texto; $b.Font = $Fonte.Base; $b.AutoSize = $true; $b.AutoSizeMode = 'GrowAndShrink'
    $b.Padding = New-Object Windows.Forms.Padding 10, 4, 10, 4; $b.Margin = New-Object Windows.Forms.Padding 0, 0, 8, 0
    $b.FlatStyle = 'Flat'; $b.Cursor = [Windows.Forms.Cursors]::Hand
    $b.FlatAppearance.BorderColor = $(if ($principal) { $Cor.Destaque } else { $Cor.Borda })
    $b.BackColor = $(if ($principal) { $Cor.Destaque } else { $Cor.Branco })
    $b.ForeColor = $(if ($principal) { $Cor.Branco } else { $Cor.Texto })
    $b.FlatAppearance.MouseOverBackColor = $(if ($principal) { $Cor.DestaqueEscuro } else { [Drawing.Color]::FromArgb(241, 243, 244) })
    $b
}
function New-Caixa([int]$largura = 420) { $t = New-Object Windows.Forms.TextBox; $t.Font = $Fonte.Base; $t.Width = $largura; $t }
function New-Lista {
    $lv = New-Object Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HideSelection = $false; $lv.MultiSelect = $false
    $lv.Font = $Fonte.Base; $lv.BorderStyle = 'FixedSingle'; $lv.Dock = 'Fill'
    $lv
}
function Show-Mensagem([string]$texto, [string]$icone = 'Information', [string]$botoes = 'OK') {
    [Windows.Forms.MessageBox]::Show($texto, 'Guardião de Arquivos', $botoes, $icone)
}
function Format-Quando($d) {
    if (-not $d) { return 'ainda não' }
    $d = [datetime]$d; $s = ((Get-Date) - $d).TotalSeconds
    if ($s -lt 60) { 'agora há pouco' } elseif ($s -lt 3600) { "há $([int]($s / 60)) min" }
    elseif ($d.Date -eq (Get-Date).Date) { 'hoje às ' + $d.ToString('HH:mm') }
    elseif ($d.Date -eq (Get-Date).Date.AddDays(-1)) { 'ontem às ' + $d.ToString('HH:mm') }
    else { $d.ToString('dd/MM/yyyy HH:mm') }
}

# ───────── dados ─────────
$script:Config = Read-GConfig $ArqConfig
$script:Estado = $null
function Save-Config { Save-GConfig $script:Config $ArqConfig; $script:ConfigEm = [IO.File]::GetLastWriteTimeUtc($ArqConfig) }
function Get-EstadoPerfil([string]$id) { if ($script:Estado) { @($script:Estado.Perfis) | Where-Object { $_.Id -eq $id } | Select-Object -First 1 } }

function Get-EstadoGeral {
    $perfis = @($script:Config.Perfis)
    if ($perfis.Count -eq 0) { return @{ Estado = 'Parado'; Titulo = 'Nenhum backup configurado'; Texto = 'Clique em "Novo backup" para começar.' } }
    $e = $script:Estado
    $vivo = $e -and ((Get-Date) - [datetime]$e.Atualizado).TotalSeconds -lt 45
    if (-not $vivo) { return @{ Estado = 'SemServico'; Titulo = 'O backup automático não está rodando'; Texto = 'Tentando iniciar… Se continuar assim, reinicie o computador.' } }
    $estados = @($e.Perfis | ForEach-Object { $_.Estado })
    $ordem = 'Erro', 'DiscoAusente', 'OrigemAusente', 'Copiando', 'Pausado', 'EmDia', 'Parado'
    $pior = $ordem | Where-Object { $_ -in $estados } | Select-Object -First 1
    if (-not $pior) { $pior = 'EmDia' }
    $ultima = @($e.Perfis | Where-Object { $_.UltimaVarredura } | ForEach-Object { [datetime]$_.UltimaVarredura } | Sort-Object)[-1]
    $n = $perfis.Count; $qtd = if ($n -eq 1) { '1 backup' } else { "$n backups" }
    $p = @($e.Perfis | Where-Object { $_.Estado -eq $pior })[0]
    switch ($pior) {
        'EmDia' { @{ Estado = $pior; Titulo = 'Tudo em dia'; Texto = "$qtd · última conferência $(Format-Quando $ultima)" } }
        'Copiando' { @{ Estado = $pior; Titulo = 'Copiando alterações…'; Texto = "$($p.Nome): $($p.Detalhe)" } }
        'Pausado' { @{ Estado = $pior; Titulo = 'Backup pausado'; Texto = $p.Detalhe } }
        'DiscoAusente' { @{ Estado = $pior; Titulo = 'Disco de backup desconectado'; Texto = "$($p.Nome): $($p.Detalhe). Nada se perde — o backup continua quando ele voltar." } }
        'OrigemAusente' { @{ Estado = $pior; Titulo = 'Pasta de origem não encontrada'; Texto = "$($p.Nome): $($p.Detalhe)" } }
        'Erro' { @{ Estado = $pior; Titulo = 'Precisa de atenção'; Texto = "$($p.Nome): $($p.Detalhe)" } }
        default { @{ Estado = $pior; Titulo = 'Backups desativados'; Texto = $qtd } }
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

# Pastas sugeridas para proteger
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

# ───────── assistente (novo backup / editar) ─────────
function Show-Assistente($existente) {
    $p = if ($existente) { ConvertTo-GPerfil (ConvertTo-Json $existente -Depth 4 | ConvertFrom-Json) } else { New-GPerfil }
    $f = New-Object Windows.Forms.Form
    $f.Text = $(if ($existente) { "Editar backup — $($p.Nome)" } else { 'Novo backup' })
    $f.Size = New-Object Drawing.Size 760, 600; $f.StartPosition = 'CenterParent'; $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.BackColor = $Cor.Branco; $f.Font = $Fonte.Base; $f.Icon = Get-Icone 'EmDia'

    $titulo = New-Rotulo '' $Fonte.Titulo; $titulo.Location = New-Object Drawing.Point 24, 16
    $passo = New-Rotulo '' $Fonte.Base $Cor.Suave; $passo.Location = New-Object Drawing.Point 26, 52
    $f.Controls.AddRange(@($titulo, $passo))
    $paineis = 1..4 | ForEach-Object {
        $pn = New-Object Windows.Forms.FlowLayoutPanel
        $pn.FlowDirection = 'TopDown'; $pn.WrapContents = $false; $pn.Location = New-Object Drawing.Point 24, 84
        $pn.Size = New-Object Drawing.Size 700, 400; $pn.Visible = $false; $pn.AutoScroll = $true
        $f.Controls.Add($pn); $pn
    }

    # Passo 1 — o que proteger
    $p1 = $paineis[0]
    $p1.Controls.Add((New-Rotulo 'Nome deste backup'))
    $tNome = New-Caixa 300; $tNome.Text = $p.Nome; $p1.Controls.Add($tNome)
    $p1.Controls.Add((New-Rotulo 'Pasta (ou disco inteiro) que você quer proteger'))
    $linha = New-Object Windows.Forms.FlowLayoutPanel; $linha.AutoSize = $true; $linha.WrapContents = $false; $linha.Margin = New-Object Windows.Forms.Padding 0
    $tOrigem = New-Caixa 520; $tOrigem.Text = $p.Origem
    $bEscolher = New-Botao 'Escolher…'
    $bEscolher.Add_Click({
        $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = 'Escolha a pasta que o Guardião vai proteger'
        if ($tOrigem.Text -and (Test-Path -LiteralPath $tOrigem.Text)) { $d.SelectedPath = $tOrigem.Text }
        if ($d.ShowDialog($f) -eq 'OK') { $tOrigem.Text = $d.SelectedPath; if (-not $tNome.Text) { $tNome.Text = Split-Path $d.SelectedPath -Leaf } }
    })
    $linha.Controls.AddRange(@($tOrigem, $bEscolher)); $p1.Controls.Add($linha)
    $p1.Controls.Add((New-Rotulo 'Sugestões (clique para escolher):' $Fonte.Base $Cor.Suave))
    $lvSug = New-Lista; $lvSug.Dock = 'None'; $lvSug.Size = New-Object Drawing.Size 660, 200; $lvSug.HeaderStyle = 'None'
    [void]$lvSug.Columns.Add('Nome', 170); [void]$lvSug.Columns.Add('Caminho', 470)
    foreach ($s in Get-Sugestoes) { $it = New-Object Windows.Forms.ListViewItem $s.Nome; [void]$it.SubItems.Add($s.Caminho); $it.Tag = $s; [void]$lvSug.Items.Add($it) }
    $lvSug.Add_SelectedIndexChanged({
        if ($lvSug.SelectedItems.Count) {
            $s = $lvSug.SelectedItems[0].Tag; $tOrigem.Text = $s.Caminho
            if (-not $tNome.Text -or ($tNome.Tag -eq 'auto')) { $tNome.Text = $s.Nome; $tNome.Tag = 'auto' }
        }
    })
    $p1.Controls.Add($lvSug)

    # Passo 2 — tipos
    $p2 = $paineis[1]
    $rTodos = New-Object Windows.Forms.RadioButton; $rTodos.Text = 'Todos os arquivos'; $rTodos.AutoSize = $true; $rTodos.Font = $Fonte.Negrito
    $rAlguns = New-Object Windows.Forms.RadioButton; $rAlguns.Text = 'Só estes tipos:'; $rAlguns.AutoSize = $true; $rAlguns.Font = $Fonte.Negrito
    $clGrupos = New-Object Windows.Forms.CheckedListBox; $clGrupos.Size = New-Object Drawing.Size 660, 170; $clGrupos.CheckOnClick = $true; $clGrupos.BorderStyle = 'FixedSingle'
    $grupos = Get-GGrupos
    $extsPerfil = @($p.Extensoes | ForEach-Object { Format-GExtensao $_ })
    foreach ($g in $grupos.Keys) {
        $marcado = $extsPerfil.Count -gt 0 -and @($grupos[$g] | Where-Object { $_ -in $extsPerfil }).Count -eq $grupos[$g].Count
        [void]$clGrupos.Items.Add("$g   ($($grupos[$g] -join ' '))", $marcado)
    }
    $todasDosGrupos = @($grupos.Values | ForEach-Object { $_ })
    $tExtras = New-Caixa 660; $tExtras.Text = (@($extsPerfil | Where-Object { $_ -notin $todasDosGrupos }) -join ', ')
    $tExcl = New-Caixa 660; $tExcl.Text = (@($p.Exclusoes) -join ', ')
    $rTodos.Checked = $extsPerfil.Count -eq 0; $rAlguns.Checked = -not $rTodos.Checked
    $atualizaTipos = { $clGrupos.Enabled = $rAlguns.Checked; $tExtras.Enabled = $rAlguns.Checked }
    $rTodos.Add_CheckedChanged($atualizaTipos); & $atualizaTipos
    $p2.Controls.AddRange(@($rTodos, $rAlguns, $clGrupos, (New-Rotulo 'Outras extensões (separadas por vírgula), ex.: .dwg, .skp'), $tExtras,
                            (New-Rotulo 'Ignorar (separados por vírgula; aceita *), ex.: node_modules, *.bak, C:\Users\ana\Dropbox\Antigo'), $tExcl))

    # Passo 3 — destino
    $p3 = $paineis[2]
    $p3.Controls.Add((New-Rotulo 'Escolha o disco onde o backup vai ficar (HD externo, pendrive ou outro disco):'))
    $lvDiscos = New-Lista; $lvDiscos.Dock = 'None'; $lvDiscos.Size = New-Object Drawing.Size 660, 170
    foreach ($c in @(@('Disco', 90), @('Nome', 240), @('Livre', 110), @('Tamanho', 110), @('Tipo', 90))) { [void]$lvDiscos.Columns.Add($c[0], $c[1]) }
    $lDiscos = New-Rotulo 'Procurando discos…' $Fonte.Base $Cor.Suave
    $lAviso = New-Rotulo '' $Fonte.Base $Cor.Amarelo; $lAviso.MaximumSize = New-Object Drawing.Size 660, 0
    $tPasta = New-Caixa 420; $tPasta.Text = $p.DestinoPasta
    $bRecarregar = New-Botao 'Procurar de novo'
    $p3.Controls.AddRange(@($lvDiscos, $lDiscos, $bRecarregar, (New-Rotulo 'Pasta dentro do disco'), $tPasta, $lAviso))

    $script:BuscaDiscos = $null
    $iniciarBusca = {
        $lvDiscos.Items.Clear(); $lDiscos.Text = 'Procurando discos…'
        $ps = [powershell]::Create().AddScript({ param($m) Import-Module $m -DisableNameChecking; @(Get-GDiscos) }).AddArgument((Join-Path $Programa 'Guardiao.psm1'))
        $script:BuscaDiscos = @{ PS = $ps; H = $ps.BeginInvoke() }
    }
    $bRecarregar.Add_Click($iniciarBusca)
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 300
    $tm.Add_Tick({
        $b = $script:BuscaDiscos
        if (-not $b -or -not $b.H.IsCompleted) { return }
        $script:BuscaDiscos = $null
        $discos = @($b.PS.EndInvoke($b.H)); $b.PS.Dispose()
        foreach ($d in $discos) {
            $it = New-Object Windows.Forms.ListViewItem $d.Letra.TrimEnd('\')
            foreach ($v in @($(if ($d.Rotulo) { $d.Rotulo } else { '(sem nome)' }), (Format-GTamanho $d.Livre), (Format-GTamanho $d.Total), $(if ($d.Tipo -eq 'Removable') { 'Removível' } else { 'Disco' }))) { [void]$it.SubItems.Add($v) }
            $it.Tag = $d; [void]$lvDiscos.Items.Add($it)
            if ($p.DestinoVolumeId -and $d.VolumeId -eq $p.DestinoVolumeId) { $it.Selected = $true }
        }
        $lDiscos.Text = if ($discos.Count) { "$($discos.Count) disco(s) encontrados. Conectou um disco agora? Clique em ""Procurar de novo""." } else { 'Nenhum disco encontrado.' }
    })
    $tm.Start()
    $avisar = {
        $lAviso.Text = ''
        if (-not $lvDiscos.SelectedItems.Count) { return }
        $d = $lvDiscos.SelectedItems[0].Tag
        $o = $tOrigem.Text.Trim()
        if ($o -and $o.Substring(0, [math]::Min(2, $o.Length)) -ieq $d.Letra.Substring(0, 2)) {
            $lAviso.Text = 'Atenção: este é o mesmo disco da pasta de origem. Protege contra arquivos apagados por engano, mas não contra defeito ou perda do disco. Prefira outro disco.'
        }
    }
    $lvDiscos.Add_SelectedIndexChanged($avisar)

    # Passo 4 — versões e lixeira
    $p4 = $paineis[3]
    function New-Numero([int]$min, [int]$max, [int]$valor) { $n = New-Object Windows.Forms.NumericUpDown; $n.Minimum = $min; $n.Maximum = $max; $n.Value = [math]::Min($max, [math]::Max($min, $valor)); $n.Width = 80; $n.Font = $Fonte.Base; $n }
    $nVersoes = New-Numero 0 100 $p.MaxVersoes; $nDiasV = New-Numero 1 3650 $p.DiasVersoes; $nDiasL = New-Numero 1 3650 $p.DiasLixeira
    $cNuvem = New-Object Windows.Forms.CheckBox; $cNuvem.AutoSize = $true; $cNuvem.Checked = -not $p.IgnorarSomenteNuvem
    $cNuvem.Text = 'Baixar arquivos que estão "só na nuvem" (Dropbox, OneDrive) para incluí-los no backup'
    $lResumo = New-Rotulo '' $Fonte.Base $Cor.Suave; $lResumo.MaximumSize = New-Object Drawing.Size 660, 0
    $p4.Controls.AddRange(@((New-Rotulo 'Quantas versões anteriores guardar de cada arquivo (0 = só a última)'), $nVersoes,
                            (New-Rotulo 'Guardar as versões anteriores por até (dias)'), $nDiasV,
                            (New-Rotulo 'Manter arquivos apagados na lixeira do backup por (dias)'), $nDiasL,
                            (New-Rotulo ''), $cNuvem, (New-Rotulo ''), $lResumo))

    $bVoltar = New-Botao '< Voltar'; $bAvancar = New-Botao 'Avançar >' $true; $bCancelar = New-Botao 'Cancelar'
    $rodape = New-Object Windows.Forms.FlowLayoutPanel; $rodape.FlowDirection = 'RightToLeft'; $rodape.Size = New-Object Drawing.Size 700, 40
    $rodape.Location = New-Object Drawing.Point 24, 500; $rodape.Controls.AddRange(@($bCancelar, $bAvancar, $bVoltar)); $f.Controls.Add($rodape)
    $bCancelar.Add_Click({ $f.DialogResult = 'Cancel'; $f.Close() })

    $titulos = 'O que você quer proteger?', 'Que tipos de arquivo?', 'Para onde vai o backup?', 'Versões e lixeira'
    $script:PassoAtual = 0
    $mostrar = {
        param($i)
        $script:PassoAtual = $i
        for ($k = 0; $k -lt 4; $k++) { $paineis[$k].Visible = ($k -eq $i) }
        $titulo.Text = $titulos[$i]; $passo.Text = "Passo $($i + 1) de 4"
        $bVoltar.Enabled = $i -gt 0
        $bAvancar.Text = $(if ($i -eq 3) { $(if ($existente) { 'Salvar' } else { 'Começar backup' }) } else { 'Avançar >' })
        if ($i -eq 2 -and -not $tPasta.Text) { $tPasta.Text = 'Guardião\' + ($tNome.Text.Trim() -replace '[\\/:*?"<>|]', '-') }
        if ($i -eq 2) { & $avisar }
        if ($i -eq 3) {
            $d = $lvDiscos.SelectedItems[0].Tag
            $tipos = if ($rTodos.Checked) { 'todos os arquivos' } else { 'os tipos escolhidos' }
            $lResumo.Text = "Resumo: o Guardião vai copiar $tipos de`n   $($tOrigem.Text.Trim())`npara`n   $($d.Letra)$($tPasta.Text.Trim('\'))  ($($d.Rotulo))`n`ne depois acompanhar cada alteração em tempo real."
        }
    }
    $validar = {
        param($i)
        switch ($i) {
            0 {
                $n = $tNome.Text.Trim(); $o = $tOrigem.Text.Trim().TrimEnd('\'); if ($o -match '^[A-Za-z]:$') { $o += '\' }
                if (-not $n) { Show-Mensagem 'Dê um nome a este backup (ex.: Dropbox, Documentos).' 'Warning'; return $false }
                if (@($script:Config.Perfis | Where-Object { $_.Nome -eq $n -and $_.Id -ne $p.Id }).Count) { Show-Mensagem "Já existe um backup chamado ""$n""." 'Warning'; return $false }
                if (-not $o -or -not [IO.Directory]::Exists($o)) { Show-Mensagem 'Escolha uma pasta que exista neste computador.' 'Warning'; return $false }
            }
            1 {
                if ($rAlguns.Checked -and $clGrupos.CheckedIndices.Count -eq 0 -and -not $tExtras.Text.Trim()) { Show-Mensagem 'Marque pelo menos um tipo de arquivo, ou escolha "Todos os arquivos".' 'Warning'; return $false }
            }
            2 {
                if (-not $lvDiscos.SelectedItems.Count) { Show-Mensagem 'Escolha o disco do backup na lista.' 'Warning'; return $false }
                $pasta = $tPasta.Text.Trim().Trim('\')
                if (-not $pasta -or $pasta -match '[/:*?"<>|]') { Show-Mensagem 'Digite um nome de pasta válido (ex.: Guardião\Documentos).' 'Warning'; return $false }
                $destino = $lvDiscos.SelectedItems[0].Tag.Letra + $pasta
                $o = $tOrigem.Text.Trim().TrimEnd('\')
                if (($destino + '\').StartsWith($o + '\', [StringComparison]::OrdinalIgnoreCase)) { Show-Mensagem 'O backup não pode ficar dentro da própria pasta de origem. Escolha outro disco ou outra pasta.' 'Warning'; return $false }
                if (($o + '\').StartsWith($destino + '\', [StringComparison]::OrdinalIgnoreCase)) { Show-Mensagem 'A pasta de origem não pode ficar dentro da pasta do backup.' 'Warning'; return $false }
                $outro = @($script:Config.Perfis | Where-Object { $_.Id -ne $p.Id -and $_.DestinoVolumeId -eq $lvDiscos.SelectedItems[0].Tag.VolumeId -and $_.DestinoPasta.Trim('\') -ieq $pasta })
                if ($outro.Count) { Show-Mensagem "O backup ""$($outro[0].Nome)"" já usa essa pasta. Escolha outra." 'Warning'; return $false }
            }
        }
        $true
    }
    $bVoltar.Add_Click({ & $mostrar ($script:PassoAtual - 1) })
    $bAvancar.Add_Click({
        if (-not (& $validar $script:PassoAtual)) { return }
        if ($script:PassoAtual -lt 3) { & $mostrar ($script:PassoAtual + 1); return }
        # concluir
        $d = $lvDiscos.SelectedItems[0].Tag
        $o = $tOrigem.Text.Trim().TrimEnd('\'); if ($o -match '^[A-Za-z]:$') { $o += '\' }
        $p.Nome = $tNome.Text.Trim(); $p.Origem = $o
        $p.Extensoes = @()
        if ($rAlguns.Checked) {
            $exts = New-Object System.Collections.Generic.List[string]
            foreach ($i in $clGrupos.CheckedIndices) { foreach ($e in $grupos[@($grupos.Keys)[$i]]) { if (-not $exts.Contains($e)) { $exts.Add($e) } } }
            foreach ($e in ($tExtras.Text -split '[,; ]+')) { $n = Format-GExtensao $e; if ($n -and -not $exts.Contains($n)) { $exts.Add($n) } }
            $p.Extensoes = @($exts)
        }
        $p.Exclusoes = @($tExcl.Text -split '[,;]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $mudouDestino = $existente -and ($existente.DestinoVolumeId -ne $d.VolumeId -or $existente.DestinoPasta.Trim('\') -ine $tPasta.Text.Trim().Trim('\'))
        $p.DestinoVolumeId = $d.VolumeId; $p.DestinoRotulo = $d.Rotulo; $p.DestinoUltimaLetra = $d.Letra; $p.DestinoPasta = $tPasta.Text.Trim().Trim('\')
        $p.MaxVersoes = [int]$nVersoes.Value; $p.DiasVersoes = [int]$nDiasV.Value; $p.DiasLixeira = [int]$nDiasL.Value
        $p.IgnorarSomenteNuvem = -not $cNuvem.Checked
        if ($mudouDestino) { Show-Mensagem 'O destino mudou: o backup novo começa do zero no novo local. O backup antigo continua onde estava (não é apagado).' }
        $f.Tag = $p; $f.DialogResult = 'OK'; $f.Close()
    })
    & $iniciarBusca
    & $mostrar 0
    if ($Captura) { $f.Add_Shown({
        $f.Refresh(); Save-Captura $f 'assistente-1'; & $mostrar 1; $f.Refresh(); Save-Captura $f 'assistente-2'
        $tNome.Text = 'Documentos'; $tOrigem.Text = 'C:\Users'; & $mostrar 2
        $fim = (Get-Date).AddSeconds(10); while ($lvDiscos.Items.Count -eq 0 -and (Get-Date) -lt $fim) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
        if ($lvDiscos.Items.Count) { $lvDiscos.Items[0].Selected = $true }
        $f.Refresh(); Save-Captura $f 'assistente-3'
        if ($lvDiscos.Items.Count) { & $mostrar 3; $f.Refresh(); Save-Captura $f 'assistente-4' }
        $f.Close() }) }
    $r = $f.ShowDialog()
    $tm.Stop(); $tm.Dispose()
    if ($r -eq 'OK') { $f.Tag } else { $null }
}

# ───────── restaurar ─────────
function Show-Restaurar {
    $perfis = @($script:Config.Perfis)
    if (-not $perfis.Count) { Show-Mensagem 'Ainda não há nenhum backup configurado.'; return }
    $f = New-Object Windows.Forms.Form
    $f.Text = 'Restaurar arquivos'; $f.Size = New-Object Drawing.Size 1040, 680; $f.StartPosition = 'CenterScreen'
    $f.BackColor = $Cor.Branco; $f.Font = $Fonte.Base; $f.Icon = Get-Icone 'EmDia'; $f.MinimumSize = New-Object Drawing.Size 800, 500
    $tl = New-Object Windows.Forms.TableLayoutPanel; $tl.Dock = 'Fill'; $tl.Padding = New-Object Windows.Forms.Padding 16; $tl.ColumnCount = 1
    foreach ($e in @('AutoSize', 'AutoSize', 'Percent', 'AutoSize', 'Percent', 'AutoSize')) {
        $rs = New-Object Windows.Forms.RowStyle $e; if ($e -eq 'Percent') { $rs.Height = 50 }; [void]$tl.RowStyles.Add($rs)
    }
    $f.Controls.Add($tl)
    $topo = New-Object Windows.Forms.FlowLayoutPanel; $topo.AutoSize = $true; $topo.WrapContents = $false
    $cbPerfil = New-Object Windows.Forms.ComboBox; $cbPerfil.DropDownStyle = 'DropDownList'; $cbPerfil.Width = 200; $cbPerfil.Font = $Fonte.Base
    foreach ($p in $perfis) { [void]$cbPerfil.Items.Add($p.Nome) }; $cbPerfil.SelectedIndex = 0
    $tBusca = New-Caixa 300; $bProcurar = New-Botao 'Procurar' $true
    $cLixeira = New-Object Windows.Forms.CheckBox; $cLixeira.Text = 'Incluir apagados (lixeira)'; $cLixeira.AutoSize = $true; $cLixeira.Checked = $true; $cLixeira.Margin = New-Object Windows.Forms.Padding 8, 6, 0, 0
    $lb = New-Rotulo 'Backup:'; $lb.Margin = New-Object Windows.Forms.Padding 0, 6, 6, 0
    $lp = New-Rotulo 'Nome do arquivo:'; $lp.Margin = New-Object Windows.Forms.Padding 16, 6, 6, 0
    $topo.Controls.AddRange(@($lb, $cbPerfil, $lp, $tBusca, $bProcurar, $cLixeira))
    $tl.Controls.Add($topo)
    $lInfo = New-Rotulo 'Digite parte do nome do arquivo e clique em Procurar (vazio = listar tudo).' $Fonte.Base $Cor.Suave; $tl.Controls.Add($lInfo)
    $lvArq = New-Lista
    foreach ($c in @(@('Arquivo', 470), @('Onde', 180), @('Tamanho', 100), @('Modificado', 150))) { [void]$lvArq.Columns.Add($c[0], $c[1]) }
    $tl.Controls.Add($lvArq)
    $tl.Controls.Add((New-Rotulo 'Versões do arquivo selecionado (a de cima é a mais recente):' $Fonte.Secao))
    $lvVer = New-Lista
    foreach ($c in @(@('Versão', 330), @('Conteúdo salvo em', 200), @('Tamanho', 100))) { [void]$lvVer.Columns.Add($c[0], $c[1]) }
    $tl.Controls.Add($lvVer)
    $botoes = New-Object Windows.Forms.FlowLayoutPanel; $botoes.AutoSize = $true; $botoes.Margin = New-Object Windows.Forms.Padding 0, 10, 0, 0
    $bRestaurar = New-Botao 'Restaurar no local original' $true; $bSalvar = New-Botao 'Salvar uma cópia em…'; $bAbrir = New-Botao 'Abrir esta versão'; $bMostrar = New-Botao 'Mostrar no backup'
    $botoes.Controls.AddRange(@($bRestaurar, $bSalvar, $bAbrir, $bMostrar)); $tl.Controls.Add($botoes)

    $script:CtxRest = $null
    $procurar = {
        $lvArq.Items.Clear(); $lvVer.Items.Clear()
        $p = $perfis[$cbPerfil.SelectedIndex]
        $base = Resolve-GBase $p
        if (-not $base) { $lInfo.Text = "O disco deste backup ($($p.DestinoRotulo)) não está conectado. Conecte-o e clique em Procurar."; $lInfo.ForeColor = $Cor.Amarelo; return }
        $lInfo.ForeColor = $Cor.Suave
        $ctx = New-GContexto $p $base $null; $script:CtxRest = $ctx
        $termo = $tBusca.Text.Trim(); $padrao = if ($termo) { "*$termo*" } else { '*' }
        $f.Cursor = 'WaitCursor'; $lvArq.BeginUpdate()
        $n = 0; $limite = 3000
        try {
            $raiz = Get-GRaizAtual $ctx
            if ([IO.Directory]::Exists($raiz)) {
                foreach ($arq in [IO.Directory]::EnumerateFiles($raiz, $padrao, 'AllDirectories')) {
                    if ($arq.EndsWith('.guardiao-tmp')) { continue }
                    $fi = New-Object IO.FileInfo $arq; $rel = Get-GRelativo $raiz $arq
                    $it = New-Object Windows.Forms.ListViewItem $rel
                    foreach ($v in @('No backup', (Format-GTamanho $fi.Length), $fi.LastWriteTime.ToString('dd/MM/yyyy HH:mm'))) { [void]$it.SubItems.Add($v) }
                    $it.Tag = @{ Rel = $rel; Caminho = $arq }; [void]$lvArq.Items.Add($it)
                    if (++$n -ge $limite) { break }
                }
            }
            $lix = Get-GRaizLixeira $ctx
            if ($cLixeira.Checked -and $n -lt $limite -and [IO.Directory]::Exists($lix)) {
                foreach ($dia in ([IO.Directory]::GetDirectories($lix) | Sort-Object -Descending)) {
                    foreach ($arq in [IO.Directory]::EnumerateFiles($dia, $padrao, 'AllDirectories')) {
                        $fi = New-Object IO.FileInfo $arq; $rel = Get-GRelativo $dia $arq
                        $it = New-Object Windows.Forms.ListViewItem $rel; $it.ForeColor = $Cor.Suave
                        $dt = [datetime]::ParseExact([IO.Path]::GetFileName($dia), 'yyyy-MM-dd', $null)
                        foreach ($v in @("Apagado em $($dt.ToString('dd/MM/yyyy'))", (Format-GTamanho $fi.Length), $fi.LastWriteTime.ToString('dd/MM/yyyy HH:mm'))) { [void]$it.SubItems.Add($v) }
                        $it.Tag = @{ Rel = (($rel -replace ' \(\d+\)(\.[^.\\]*)?$', '$1')); Caminho = $arq; Lixeira = $true }; [void]$lvArq.Items.Add($it)
                        if (++$n -ge $limite) { break }
                    }
                    if ($n -ge $limite) { break }
                }
            }
        } catch { Show-Mensagem "Erro ao procurar: $((Get-GErroBase $_).Message)" 'Warning' }
        finally { $lvArq.EndUpdate(); $f.Cursor = 'Default' }
        $lInfo.Text = if ($n -ge $limite) { "Mostrando os primeiros $limite resultados — refine a busca." } elseif ($n) { "$n arquivo(s) encontrado(s). Selecione um para ver as versões." } else { 'Nada encontrado com esse nome.' }
    }
    $bProcurar.Add_Click($procurar); $tBusca.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { & $procurar; $_.SuppressKeyPress = $true } })
    $lvArq.Add_SelectedIndexChanged({
        $lvVer.Items.Clear()
        if (-not $lvArq.SelectedItems.Count -or -not $script:CtxRest) { return }
        $t = $lvArq.SelectedItems[0].Tag
        $vs = New-Object System.Collections.Generic.List[object]
        if ($t.Lixeira) { $fi = New-Object IO.FileInfo $t.Caminho; $vs.Add([pscustomobject]@{ Caminho = $t.Caminho; Rotulo = 'Como estava quando foi apagado'; SalvoEm = $fi.LastWriteTime; Tamanho = $fi.Length }) }
        foreach ($v in (Get-GVersoes $script:CtxRest $t.Rel)) {
            if ($t.Lixeira -and $v.EhAtual) { continue }
            $vs.Add([pscustomobject]@{ Caminho = $v.Caminho; Rotulo = $(if ($v.EhAtual) { 'Versão atual (igual ao computador)' } else { 'Substituída em ' + $v.Quando.ToString('dd/MM/yyyy HH:mm') }); SalvoEm = $v.SalvoEm; Tamanho = $v.Tamanho })
        }
        foreach ($v in $vs) {
            $it = New-Object Windows.Forms.ListViewItem $v.Rotulo
            [void]$it.SubItems.Add($v.SalvoEm.ToString('dd/MM/yyyy HH:mm')); [void]$it.SubItems.Add((Format-GTamanho $v.Tamanho)); $it.Tag = $v.Caminho
            [void]$lvVer.Items.Add($it)
        }
        if ($lvVer.Items.Count) { $lvVer.Items[0].Selected = $true }
    })
    $versaoEscolhida = {
        if (-not $lvVer.SelectedItems.Count) { Show-Mensagem 'Selecione um arquivo e depois a versão desejada.' 'Warning'; return $null }
        $lvVer.SelectedItems[0].Tag
    }
    $bRestaurar.Add_Click({
        $v = & $versaoEscolhida; if (-not $v) { return }
        $rel = $lvArq.SelectedItems[0].Tag.Rel
        $dest = Get-GCaminhoOrigem $script:CtxRest $rel
        $existe = [IO.File]::Exists($dest)
        $msg = "Restaurar para:`n$(ConvertTo-GCurto $dest)`n`n" + $(if ($existe) { 'O arquivo que está lá agora será substituído (ele continua guardado como versão no backup).' } else { 'O arquivo será recriado nesse local.' })
        if ((Show-Mensagem $msg 'Question' 'YesNo') -ne 'Yes') { return }
        try {
            if ($existe) { $c = Copy-GArquivo $script:CtxRest $rel }   # garante que a versão de agora está no backup
            New-GPastaPai $dest
            if ($existe) { (New-Object IO.FileInfo $dest).IsReadOnly = $false }
            [IO.File]::Copy($v, $dest, $true); [IO.File]::SetLastWriteTime($dest, (Get-Date))
            Show-Mensagem 'Arquivo restaurado.'
        } catch { Show-Mensagem "Não foi possível restaurar: $((Get-GErroBase $_).Message)`n`nSe o arquivo estiver aberto em outro programa, feche-o e tente de novo." 'Warning' }
    })
    $bSalvar.Add_Click({
        $v = & $versaoEscolhida; if (-not $v) { return }
        $d = New-Object Windows.Forms.SaveFileDialog; $d.FileName = [IO.Path]::GetFileName($lvArq.SelectedItems[0].Tag.Rel)
        if ($d.ShowDialog($f) -eq 'OK') { try { [IO.File]::Copy($v, $d.FileName, $true); Show-Mensagem 'Cópia salva.' } catch { Show-Mensagem "Não foi possível salvar: $((Get-GErroBase $_).Message)" 'Warning' } }
    })
    $bAbrir.Add_Click({
        $v = & $versaoEscolhida; if (-not $v) { return }
        $pasta = Join-Path $env:TEMP ('Guardiao-versoes\' + (Get-Date).ToString('yyyyMMdd-HHmmss')); [IO.Directory]::CreateDirectory($pasta) | Out-Null
        $c = Join-Path $pasta ([IO.Path]::GetFileName($lvArq.SelectedItems[0].Tag.Rel))
        [IO.File]::Copy($v, $c, $true); (New-Object IO.FileInfo $c).IsReadOnly = $true
        Start-Process -FilePath $c
    })
    $bMostrar.Add_Click({
        $v = if ($lvVer.SelectedItems.Count) { $lvVer.SelectedItems[0].Tag } elseif ($lvArq.SelectedItems.Count) { $lvArq.SelectedItems[0].Tag.Caminho }
        if ($v) { Start-Process explorer.exe "/select,`"$(ConvertTo-GCurto $v)`"" }
    })
    if ($Captura) { $f.Add_Shown({ & $procurar; if ($lvArq.Items.Count) { $lvArq.Items[0].Selected = $true }; $f.Refresh(); Save-Captura $f 'restaurar'; $f.Close() }) }
    [void]$f.ShowDialog()
}

# ───────── janela principal ─────────
$Janela = New-Object Windows.Forms.Form
$Janela.Text = 'Guardião de Arquivos'; $Janela.Size = New-Object Drawing.Size 1060, 680; $Janela.StartPosition = 'CenterScreen'
$Janela.BackColor = $Cor.Fundo; $Janela.Font = $Fonte.Base; $Janela.Icon = Get-Icone 'EmDia'; $Janela.MinimumSize = New-Object Drawing.Size 820, 520

$tl = New-Object Windows.Forms.TableLayoutPanel; $tl.Dock = 'Fill'; $tl.Padding = New-Object Windows.Forms.Padding 20, 14, 20, 10; $tl.ColumnCount = 1
foreach ($e in @(@('AutoSize', 0), @('AutoSize', 0), @('Percent', 58), @('AutoSize', 0), @('Percent', 42), @('AutoSize', 0))) {
    $rs = New-Object Windows.Forms.RowStyle $e[0]; if ($e[0] -eq 'Percent') { $rs.Height = $e[1] }; [void]$tl.RowStyles.Add($rs)
}
$Janela.Controls.Add($tl)

$cab = New-Object Windows.Forms.TableLayoutPanel; $cab.AutoSize = $true; $cab.ColumnCount = 2; $cab.Dock = 'Fill'; $cab.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 12
$picEscudo = New-Object Windows.Forms.PictureBox; $picEscudo.Size = New-Object Drawing.Size 56, 56; $picEscudo.Margin = New-Object Windows.Forms.Padding 0, 0, 14, 0
$cabTextos = New-Object Windows.Forms.FlowLayoutPanel; $cabTextos.FlowDirection = 'TopDown'; $cabTextos.AutoSize = $true; $cabTextos.WrapContents = $false
$lTitulo = New-Rotulo '' $Fonte.Titulo; $lTitulo.Margin = New-Object Windows.Forms.Padding 0, 2, 0, 0
$lSub = New-Rotulo '' $Fonte.Sub $Cor.Suave; $lSub.Margin = New-Object Windows.Forms.Padding 0; $lSub.MaximumSize = New-Object Drawing.Size 900, 0
$cabTextos.Controls.AddRange(@($lTitulo, $lSub)); $cab.Controls.Add($picEscudo, 0, 0); $cab.Controls.Add($cabTextos, 1, 0)
$tl.Controls.Add($cab)

$barra = New-Object Windows.Forms.FlowLayoutPanel; $barra.AutoSize = $true; $barra.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 10
$bNovo = New-Botao '+ Novo backup' $true; $bEditar = New-Botao 'Editar'; $bRemover = New-Botao 'Remover'; $bSinc = New-Botao 'Sincronizar agora'
$bRest = New-Botao 'Restaurar arquivos…'; $bPausa = New-Botao 'Pausar 1 hora'
$barra.Controls.AddRange(@($bNovo, $bEditar, $bRemover, $bSinc, $bRest, $bPausa)); $tl.Controls.Add($barra)

$lvPerfis = New-Lista
foreach ($c in @(@('Backup', 130), @('Origem', 210), @('Destino', 200), @('Tipos', 110), @('Situação', 205), @('Última conferência', 120))) { [void]$lvPerfis.Columns.Add($c[0], $c[1]) }
$tl.Controls.Add($lvPerfis)
$lAtiv = New-Rotulo 'Atividade recente' $Fonte.Secao; $lAtiv.Margin = New-Object Windows.Forms.Padding 0, 12, 0, 4; $tl.Controls.Add($lAtiv)
$lbAtiv = New-Object Windows.Forms.ListBox; $lbAtiv.Dock = 'Fill'; $lbAtiv.Font = New-Object Drawing.Font('Segoe UI', 9); $lbAtiv.BorderStyle = 'FixedSingle'; $lbAtiv.IntegralHeight = $false
$lbAtiv.HorizontalScrollbar = $true; $tl.Controls.Add($lbAtiv)
$rod = New-Object Windows.Forms.FlowLayoutPanel; $rod.AutoSize = $true; $rod.Margin = New-Object Windows.Forms.Padding 0, 8, 0, 0
$cInicio = New-Object Windows.Forms.CheckBox; $cInicio.Text = 'Iniciar com o Windows'; $cInicio.AutoSize = $true; $cInicio.Checked = $script:Config.IniciarComWindows
$lnkLogs = New-Object Windows.Forms.LinkLabel; $lnkLogs.Text = 'Abrir pasta de registros'; $lnkLogs.AutoSize = $true; $lnkLogs.Margin = New-Object Windows.Forms.Padding 20, 4, 0, 0
$lVersao = New-Rotulo '' $Fonte.Base $Cor.Suave; $lVersao.Margin = New-Object Windows.Forms.Padding 20, 4, 0, 0
$lVersao.Text = 'versão ' + $(try { (Get-Content -LiteralPath "$Programa\versao.txt" -ErrorAction Stop | Select-Object -First 1) } catch { 'dev' })
$cAtualizar = New-Object Windows.Forms.CheckBox; $cAtualizar.Text = 'Atualizar automaticamente'; $cAtualizar.AutoSize = $true; $cAtualizar.Checked = $script:Config.AtualizarAutomaticamente
$cAtualizar.Margin = New-Object Windows.Forms.Padding 16, 3, 0, 0
$rod.Controls.AddRange(@($cInicio, $cAtualizar, $lnkLogs, $lVersao)); $tl.Controls.Add($rod)

function Get-PerfilSelecionado { if ($lvPerfis.SelectedItems.Count) { $id = $lvPerfis.SelectedItems[0].Tag; @($script:Config.Perfis) | Where-Object { $_.Id -eq $id } | Select-Object -First 1 } }

function Update-Lista {
    $sel = if ($lvPerfis.SelectedItems.Count) { $lvPerfis.SelectedItems[0].Tag } else { $null }
    $lvPerfis.BeginUpdate(); $lvPerfis.Items.Clear()
    foreach ($p in @($script:Config.Perfis)) {
        $e = Get-EstadoPerfil $p.Id
        $estado = if ($e) { $e.Estado } else { 'Parado' }
        $situacao = $TextoEstado[$estado] + $(if ($e -and $e.Detalhe) { ' — ' + $e.Detalhe } else { '' })
        $tipos = if (@($p.Extensoes).Count) { $x = @($p.Extensoes); ($x[0..([math]::Min(4, $x.Count - 1))] -join ' ') + $(if ($x.Count -gt 5) { ' …' } else { '' }) } else { 'Todos' }
        $dest = $(if ($p.DestinoRotulo) { $p.DestinoRotulo } else { 'Disco' }) + ' › ' + $p.DestinoPasta
        $it = New-Object Windows.Forms.ListViewItem $p.Nome; $it.UseItemStyleForSubItems = $false; $it.Font = $Fonte.Negrito
        foreach ($v in @($p.Origem, $dest, $tipos)) { [void]$it.SubItems.Add($v) }
        $si = $it.SubItems.Add($situacao); $si.ForeColor = Get-CorEstado $estado
        [void]$it.SubItems.Add($(if ($e -and $e.UltimaVarredura) { Format-Quando $e.UltimaVarredura } else { 'ainda não' }))
        $it.Tag = $p.Id; [void]$lvPerfis.Items.Add($it)
        if ($p.Id -eq $sel) { $it.Selected = $true }
    }
    $lvPerfis.EndUpdate()
    $tem = $lvPerfis.SelectedItems.Count -gt 0
    $bEditar.Enabled = $tem; $bRemover.Enabled = $tem
}

$script:LogTam = -1; $script:LogArq = ''
function Update-Atividade {
    $arq = "$Logs\guardiao_$((Get-Date).ToString('yyyy-MM-dd')).log"
    $tam = if ([IO.File]::Exists($arq)) { (New-Object IO.FileInfo $arq).Length } else { 0 }
    if ($arq -eq $script:LogArq -and $tam -eq $script:LogTam) { return }
    $script:LogArq = $arq; $script:LogTam = $tam
    $linhas = @()
    if ($tam) { try { $linhas = @(Get-Content -LiteralPath $arq -Tail 200 -Encoding UTF8) } catch { } }
    $lbAtiv.BeginUpdate(); $lbAtiv.Items.Clear()
    for ($i = $linhas.Count - 1; $i -ge 0; $i--) { $l = $linhas[$i]; if ($l.Length -gt 11) { [void]$lbAtiv.Items.Add($l.Substring(11)) } }
    if (-not $linhas.Count) { [void]$lbAtiv.Items.Add('Nenhuma atividade hoje ainda.') }
    $lbAtiv.EndUpdate()
}

# ───────── ícone na bandeja ─────────
$Tray = New-Object Windows.Forms.NotifyIcon
$Tray.Icon = Get-Icone 'EmDia'; $Tray.Text = 'Guardião de Arquivos'
$menu = New-Object Windows.Forms.ContextMenuStrip; $menu.Font = $Fonte.Base
function Add-ItemMenu($pai, [string]$texto, [scriptblock]$acao) { $i = New-Object Windows.Forms.ToolStripMenuItem $texto; $i.Add_Click($acao); [void]$pai.Items.Add($i); $i }
$miAbrir = Add-ItemMenu $menu 'Abrir o Guardião' { Show-Janela }; $miAbrir.Font = $Fonte.Negrito
[void](Add-ItemMenu $menu 'Sincronizar agora' { Send-Comando 'sincronizar'; $Tray.ShowBalloonTip(3000, 'Guardião de Arquivos', 'Conferindo todos os backups…', 'Info') })
$miPausar = New-Object Windows.Forms.ToolStripMenuItem 'Pausar'; [void]$menu.Items.Add($miPausar)
[void](Add-ItemMenu $miPausar.DropDown '1 hora' { Send-Comando 'pausar' '' 60 })
[void](Add-ItemMenu $miPausar.DropDown '4 horas' { Send-Comando 'pausar' '' 240 })
[void](Add-ItemMenu $miPausar.DropDown 'Até eu retomar' { Send-Comando 'pausar' '' 0 })
$miRetomar = Add-ItemMenu $menu 'Retomar' { Send-Comando 'retomar' }
[void](Add-ItemMenu $menu 'Restaurar arquivos…' { Show-Restaurar })
[void](Add-ItemMenu $menu 'Procurar atualização agora' { Start-ProcuraAtualizacao })
[void]$menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
[void](Add-ItemMenu $menu 'Sair' {
    $r = Show-Mensagem "Fechar o Guardião?`n`nO backup automático vai parar até você abrir o Guardião de novo ou reiniciar o computador." 'Question' 'YesNo'
    if ($r -eq 'Yes') { Send-Comando 'sair'; Close-App }
})
$Tray.ContextMenuStrip = $menu
$Tray.Add_MouseClick({ if ($_.Button -eq 'Left') { Show-Janela } })
$Tray.Visible = -not $Captura

function Show-Janela {
    $Janela.Show(); if ($Janela.WindowState -eq 'Minimized') { $Janela.WindowState = 'Normal' }
    $Janela.Activate(); $Janela.BringToFront()
}
$script:AvisouBandeja = $false
$script:Saindo = $false
$Janela.Add_FormClosing({
    if (-not $script:Saindo -and $_.CloseReason -eq 'UserClosing') {
        $_.Cancel = $true; $Janela.Hide()
        if (-not $script:AvisouBandeja) { $script:AvisouBandeja = $true; $Tray.ShowBalloonTip(4000, 'O Guardião continua protegendo', 'Ele fica aqui perto do relógio. Clique no escudo para abrir.', 'Info') }
    }
})
function Close-App { $script:Saindo = $true; $Tray.Visible = $false; $Timer.Stop(); [Windows.Forms.Application]::Exit() }

# ───────── ações ─────────
$bNovo.Add_Click({
    $p = Show-Assistente $null
    if ($p) {
        $script:Config.Perfis = @($script:Config.Perfis) + $p; Save-Config; Update-Lista
        $Tray.ShowBalloonTip(4000, "Backup ""$($p.Nome)"" criado", 'A primeira cópia começou. Você pode acompanhar aqui ou fechar a janela.', 'Info')
    }
})
$editar = {
    $atual = Get-PerfilSelecionado; if (-not $atual) { return }
    $p = Show-Assistente $atual
    if ($p) { $script:Config.Perfis = @($script:Config.Perfis | ForEach-Object { if ($_.Id -eq $p.Id) { $p } else { $_ } }); Save-Config; Update-Lista }
}
$bEditar.Add_Click($editar); $lvPerfis.Add_DoubleClick($editar)
$bRemover.Add_Click({
    $p = Get-PerfilSelecionado; if (-not $p) { return }
    $r = Show-Mensagem "Parar de fazer o backup ""$($p.Nome)""?`n`nOs arquivos já copiados NÃO serão apagados: continuam no disco de backup, na pasta $($p.DestinoPasta)." 'Question' 'YesNo'
    if ($r -eq 'Yes') { $script:Config.Perfis = @($script:Config.Perfis | Where-Object { $_.Id -ne $p.Id }); Save-Config; Update-Lista }
})
$bSinc.Add_Click({ $p = Get-PerfilSelecionado; Send-Comando 'sincronizar' $(if ($p) { $p.Id } else { '' }) })
$bRest.Add_Click({ Show-Restaurar })
$bPausa.Add_Click({ if ($script:Estado -and $script:Estado.PausadoAte) { Send-Comando 'retomar' } else { Send-Comando 'pausar' '' 60 } })
$lvPerfis.Add_SelectedIndexChanged({ $tem = $lvPerfis.SelectedItems.Count -gt 0; $bEditar.Enabled = $tem; $bRemover.Enabled = $tem })
$cInicio.Add_CheckedChanged({ try { Set-InicioComWindows $cInicio.Checked } catch { Show-Mensagem "Não foi possível alterar: $($_.Exception.Message)" 'Warning' } })
$cAtualizar.Add_CheckedChanged({ $script:Config.AtualizarAutomaticamente = $cAtualizar.Checked; Save-Config })

# ───────── atualização ─────────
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
$lnkLogs.Add_LinkClicked({ Start-Process explorer.exe "`"$Logs`"" })

# ───────── atualização periódica ─────────
$script:ConfigEm = if ([IO.File]::Exists($ArqConfig)) { [IO.File]::GetLastWriteTimeUtc($ArqConfig) } else { [datetime]::MinValue }
$script:EstadoAnterior = @{}
$script:UltimaTentativaServico = [datetime]::MinValue
$script:Inicio = Get-Date
function Update-Tudo {
    if ($evSair.WaitOne(0)) { Close-App; return }
    if ($evMostrar.WaitOne(0)) { Show-Janela }
    $em = if ([IO.File]::Exists($ArqConfig)) { [IO.File]::GetLastWriteTimeUtc($ArqConfig) } else { [datetime]::MinValue }
    if ($em -ne $script:ConfigEm) { $script:ConfigEm = $em; $script:Config = Read-GConfig $ArqConfig }
    $script:Estado = Read-GEstado $Dados
    $g = Get-EstadoGeral
    if (-not $Captura -and $g.Estado -eq 'SemServico' -and @($script:Config.Perfis).Count -and ((Get-Date) - $script:UltimaTentativaServico).TotalSeconds -gt 60) {
        $script:UltimaTentativaServico = Get-Date
        try { Start-GServico $Programa $Dados } catch { }
    }
    if ($g.Estado -eq 'SemServico' -and ((Get-Date) - $script:Inicio).TotalSeconds -lt 25) { $g = @{ Estado = 'Copiando'; Titulo = 'Iniciando…'; Texto = 'Preparando o backup automático.' } }
    $Tray.Icon = Get-Icone $g.Estado
    $tip = "Guardião — $($g.Titulo)"; if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 63) }; $Tray.Text = $tip
    $Janela.Icon = $Tray.Icon
    $picEscudo.Image = Get-ImagemEscudo $g.Estado; $lTitulo.Text = $g.Titulo; $lTitulo.ForeColor = $(if ($g.Estado -eq 'EmDia') { $Cor.Texto } else { Get-CorEstado $g.Estado }); $lSub.Text = $g.Texto
    $pausado = $script:Estado -and $script:Estado.PausadoAte
    $bPausa.Text = $(if ($pausado) { 'Retomar' } else { 'Pausar 1 hora' }); $miRetomar.Visible = [bool]$pausado; $miPausar.Visible = -not $pausado
    Update-Atualizacao
    # avisos quando o disco sai/volta
    if ($script:Estado) {
        foreach ($e in @($script:Estado.Perfis)) {
            $ant = $script:EstadoAnterior[$e.Id]
            if ($ant -and $ant -ne $e.Estado) {
                if ($e.Estado -eq 'DiscoAusente') { $Tray.ShowBalloonTip(6000, 'Disco de backup desconectado', "$($e.Nome): nada se perde — o backup continua quando o disco for conectado de novo.", 'Warning') }
                elseif ($ant -eq 'DiscoAusente') { $Tray.ShowBalloonTip(5000, 'Disco de backup conectado', "$($e.Nome): conferindo o que mudou enquanto ele estava fora.", 'Info') }
                elseif ($e.Estado -eq 'Erro') { $Tray.ShowBalloonTip(6000, 'Guardião precisa de atenção', "$($e.Nome): $($e.Detalhe)", 'Error') }
            }
            $script:EstadoAnterior[$e.Id] = $e.Estado
        }
    }
    if ($Janela.Visible) { Update-Lista; Update-Atividade }
}
$Timer = New-Object Windows.Forms.Timer; $Timer.Interval = 1500
$Timer.Add_Tick({ try { Update-Tudo } catch { try { [IO.File]::AppendAllText("$Logs\interface-falhas.log", "$(Get-Date -f s)  $($_.Exception.Message)`r`n$($_.ScriptStackTrace)`r`n") } catch { } } })
$Janela.Add_Shown({ Update-Tudo; Update-Lista; Update-Atividade })
$Janela.Add_VisibleChanged({ if ($Janela.Visible) { $script:LogTam = -1; Update-Lista; Update-Atividade } })

# ───────── capturas de tela (testes) ─────────
function Save-Captura($form, [string]$nome) {
    [IO.Directory]::CreateDirectory($Captura) | Out-Null
    $bmp = New-Object Drawing.Bitmap $form.Width, $form.Height
    $form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $form.Width, $form.Height))
    $bmp.Save("$Captura\$nome.png", [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}
if ($Captura) {
    $Janela.Add_Shown({
        Update-Tudo; Update-Lista; Update-Atividade; $Janela.Refresh()
        Save-Captura $Janela 'principal'
        [void](Show-Assistente $null)
        Show-Restaurar
        Close-App
    })
    $Janela.ShowInTaskbar = $false
    $Janela.Show()
    [Windows.Forms.Application]::Run()
    exit 0
}

# ───────── início ─────────
$Timer.Start()
Show-AvisoVersaoNova
Update-Tudo
if (-not $Bandeja) {
    Show-Janela
    if (-not @($script:Config.Perfis).Count) { $Janela.Add_Shown({ $bNovo.PerformClick() }) }
}
[Windows.Forms.Application]::Run()
$Tray.Dispose()
try { $mutex.ReleaseMutex() } catch { }
