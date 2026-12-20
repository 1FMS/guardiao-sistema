#requires -Version 5.1
# Guardião de Arquivos — motor de backup (cópia segura, versões, lixeira, varredura, discos).
# Usado pelo serviço (servico.ps1), pela interface (guardiao.ps1) e pelos testes.

$ErrorActionPreference = 'Stop'

$script:SufixoTemp    = '.guardiao-tmp'
$script:FormatoVersao = 'yyyy-MM-dd_HH-mm-ss'
$script:NomeAtual     = 'Atual'
$script:NomeVersoes   = 'Versões'
$script:NomeLixeira   = 'Lixeira'
$script:Marcador      = '.guardiao.json'

$script:Grupos = [ordered]@{
    'Documentos (Word, PDF, texto)' = @('.doc', '.docx', '.odt', '.rtf', '.txt', '.pdf', '.md')
    'Planilhas (Excel, CSV)'        = @('.xls', '.xlsx', '.xlsm', '.ods', '.csv')
    'Apresentações (PowerPoint)'    = @('.ppt', '.pptx', '.odp', '.key')
    'Imagens e fotos'               = @('.jpg', '.jpeg', '.png', '.gif', '.bmp', '.tif', '.tiff', '.heic', '.webp', '.raw', '.cr2', '.nef', '.psd', '.cdr', '.ai', '.svg')
    'Vídeos'                        = @('.mp4', '.mov', '.avi', '.mkv', '.wmv', '.m4v', '.3gp')
    'Áudio'                         = @('.mp3', '.wav', '.m4a', '.aac', '.flac', '.ogg', '.wma')
    'Compactados (ZIP, RAR)'        = @('.zip', '.rar', '.7z')
    'E-mails (Outlook)'             = @('.pst', '.ost', '.msg', '.eml')
}

# Sempre ignorados: temporários do Office, metadados de sincronizadores, nosso próprio temporário.
$script:ArquivosSempreIgnorados = @('~$*', '~*.tmp', '*.tmp', 'desktop.ini', 'thumbs.db', '.dropbox', '.dropbox.attr', "*$script:SufixoTemp", '.ds_store')
$script:PastasSempreIgnoradas   = @('.dropbox.cache', '$recycle.bin', 'system volume information', '.~lock*')
# Ignoradas quando a origem é um disco inteiro.
$script:PastasDeSistema = @('windows', 'windows.old', 'program files', 'program files (x86)', 'programdata', 'recovery',
                            'perflogs', '$winreagent', 'onedrivetemp', 'appdata', '$windows.~bt', '$windows.~ws', 'msocache')

function Get-GGrupos { $script:Grupos }

# ───────────────────────── Caminhos ─────────────────────────

function ConvertTo-GLongo([string]$p) {
    if ([string]::IsNullOrEmpty($p) -or $p.StartsWith('\\?\')) { return $p }
    if ($p.StartsWith('\\')) { return '\\?\UNC\' + $p.Substring(2) }
    '\\?\' + $p
}

function ConvertTo-GCurto([string]$p) {
    if ([string]::IsNullOrEmpty($p)) { return $p }
    if ($p.StartsWith('\\?\UNC\')) { return '\\' + $p.Substring(8) }
    if ($p.StartsWith('\\?\')) { return $p.Substring(4) }
    $p
}

function Get-GRelativo([string]$raiz, [string]$caminho) {
    $raiz = (ConvertTo-GCurto $raiz).TrimEnd('\'); $c = (ConvertTo-GCurto $caminho).TrimEnd('\')
    if (-not $c.StartsWith($raiz + '\', [StringComparison]::OrdinalIgnoreCase)) { return $null }
    $c.Substring($raiz.Length + 1)
}

function Get-GCaminhoOrigem($ctx, [string]$rel)  { ConvertTo-GLongo ($ctx.Origem + '\' + $rel) }
function Get-GCaminhoAtual($ctx, [string]$rel)   { ConvertTo-GLongo ($ctx.Base + '\' + $script:NomeAtual + '\' + $rel) }
function Get-GPastaVersoes($ctx, [string]$rel)   { ConvertTo-GLongo ($ctx.Base + '\' + $script:NomeVersoes + '\' + $rel) }
function Get-GRaizAtual($ctx)    { ConvertTo-GLongo ($ctx.Base + '\' + $script:NomeAtual) }
function Get-GRaizVersoes($ctx)  { ConvertTo-GLongo ($ctx.Base + '\' + $script:NomeVersoes) }
function Get-GRaizLixeira($ctx)  { ConvertTo-GLongo ($ctx.Base + '\' + $script:NomeLixeira) }

function Get-GNovaVersao($ctx, [string]$rel, [datetime]$quando) {
    (Get-GPastaVersoes $ctx $rel) + '\' + $quando.ToString($script:FormatoVersao) + [IO.Path]::GetExtension($rel)
}

function Get-GCaminhoLixeira($ctx, [string]$rel, [datetime]$quando) {
    (Get-GRaizLixeira $ctx) + '\' + $quando.ToString('yyyy-MM-dd') + '\' + $rel
}

function Get-GDataVersao([string]$nome) {
    $d = [datetime]::MinValue
    if ($nome.Length -ge 19 -and [datetime]::TryParseExact($nome.Substring(0, 19), $script:FormatoVersao,
            [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$d)) { return $d }
    $null
}

function New-GPastaPai([string]$caminho) {
    $pai = [IO.Path]::GetDirectoryName($caminho)
    if ($pai) { [IO.Directory]::CreateDirectory($pai) | Out-Null }
}

# Caminho livre: "nome.ext" → "nome (2).ext", "nome (3).ext"...
function Get-GCaminhoLivre([string]$caminho) {
    if (-not ([IO.File]::Exists($caminho) -or [IO.Directory]::Exists($caminho))) { return $caminho }
    $pai = [IO.Path]::GetDirectoryName($caminho); $nome = [IO.Path]::GetFileNameWithoutExtension($caminho); $ext = [IO.Path]::GetExtension($caminho)
    for ($i = 2; ; $i++) {
        $c = "$pai\$nome ($i)$ext"
        if (-not ([IO.File]::Exists($c) -or [IO.Directory]::Exists($c))) { return $c }
    }
}

# ───────────────────────── Registro (log) ─────────────────────────

function Write-GLog([string]$pastaLogs, [string]$texto) {
    if (-not $pastaLogs) { return }
    $agora = Get-Date
    $linha = $agora.ToString('yyyy-MM-dd HH:mm:ss') + '  ' + $texto + "`r`n"
    $arq = $pastaLogs + '\guardiao_' + $agora.ToString('yyyy-MM-dd') + '.log'
    for ($i = 0; $i -lt 20; $i++) {
        try { [IO.Directory]::CreateDirectory($pastaLogs) | Out-Null; [IO.File]::AppendAllText($arq, $linha, [Text.Encoding]::UTF8); return }
        catch { Start-Sleep -Milliseconds 25 }
    }
}

function Write-GCtxLog($ctx, [string]$texto) { Write-GLog $ctx.Log ('[' + $ctx.Perfil.Nome + '] ' + $texto) }

function Clear-GLogsAntigos([string]$pastaLogs, [int]$dias = 60) {
    if (-not [IO.Directory]::Exists($pastaLogs)) { return }
    $limite = (Get-Date).AddDays(-$dias)
    foreach ($f in [IO.Directory]::GetFiles($pastaLogs, 'guardiao_*.log')) {
        try { if ([IO.File]::GetLastWriteTime($f) -lt $limite) { [IO.File]::Delete($f) } } catch { }
    }
}

# ───────────────────────── Configuração ─────────────────────────

function New-GPerfil {
    [pscustomobject][ordered]@{
        Id = [guid]::NewGuid().ToString('N'); Nome = ''; Origem = ''
        DestinoVolumeId = ''; DestinoRotulo = ''; DestinoUltimaLetra = ''; DestinoPasta = ''
        Extensoes = @(); Exclusoes = @(); IgnorarSomenteNuvem = $false
        MaxVersoes = 10; DiasVersoes = 0; RegraApagados = 'Sempre'; DiasLixeira = 365; Ativo = $true
    }
}

function New-GConfig {
    [pscustomobject][ordered]@{ IniciarComWindows = $true; AtualizarAutomaticamente = $true; IntervaloVarreduraMinutos = 30
                                AvisarDiscoAusenteDias = 3; TamanhoLetra = 'Normal'; TutorialVisto = $false; Perfis = @() }
}
$script:TamanhosLetra = @('Normal', 'Grande', 'MuitoGrande')

function ConvertTo-GPerfil($o) {
    $p = New-GPerfil
    foreach ($prop in $p.PSObject.Properties.Name) {
        if ($null -ne $o.PSObject.Properties[$prop] -and $null -ne $o.$prop) { $p.$prop = $o.$prop }
    }
    $p.Extensoes = @($p.Extensoes | Where-Object { "$_".Trim() } | ForEach-Object { "$_" })
    $p.Exclusoes = @($p.Exclusoes | Where-Object { "$_".Trim() } | ForEach-Object { "$_" })
    foreach ($n in 'MaxVersoes', 'DiasVersoes', 'DiasLixeira') { $p.$n = [int]$p.$n }
    foreach ($n in 'IgnorarSomenteNuvem', 'Ativo') { $p.$n = [bool]$p.$n }
    # Perfis de antes da 1.2 não têm a regra: passam a guardar os apagados para sempre (nunca "1 dia" por engano).
    if ("$($p.RegraApagados)" -notin 'Sempre', 'Prazo' -or $null -eq $o.PSObject.Properties['RegraApagados']) { $p.RegraApagados = 'Sempre' }
    if ($p.RegraApagados -eq 'Prazo' -and $p.DiasLixeira -le 0) { $p.RegraApagados = 'Sempre'; $p.DiasLixeira = 365 }
    $p
}

function Read-GConfig([string]$arquivo) {
    if (-not [IO.File]::Exists($arquivo)) { return New-GConfig }
    try { $o = [IO.File]::ReadAllText($arquivo, [Text.Encoding]::UTF8) | ConvertFrom-Json }
    catch {
        try { [IO.File]::Copy($arquivo, $arquivo + '.corrompido', $true) } catch { }
        return New-GConfig
    }
    $c = New-GConfig
    if ($null -ne $o.IniciarComWindows) { $c.IniciarComWindows = [bool]$o.IniciarComWindows }
    if ($null -ne $o.AtualizarAutomaticamente) { $c.AtualizarAutomaticamente = [bool]$o.AtualizarAutomaticamente }
    if ($o.IntervaloVarreduraMinutos) { $c.IntervaloVarreduraMinutos = [int]$o.IntervaloVarreduraMinutos }
    if ($null -ne $o.AvisarDiscoAusenteDias) { $c.AvisarDiscoAusenteDias = [math]::Max(0, [int]$o.AvisarDiscoAusenteDias) }
    if ("$($o.TamanhoLetra)" -in $script:TamanhosLetra) { $c.TamanhoLetra = "$($o.TamanhoLetra)" }
    if ($null -ne $o.TutorialVisto) { $c.TutorialVisto = [bool]$o.TutorialVisto }
    $c.Perfis = @($o.Perfis | Where-Object { $_ } | ForEach-Object { ConvertTo-GPerfil $_ })
    $c
}

function Save-GTextoAtomico([string]$arquivo, [string]$texto) {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($arquivo)) | Out-Null
    $tmp = $arquivo + '.' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.tmp'
    [IO.File]::WriteAllText($tmp, $texto, (New-Object Text.UTF8Encoding $false))
    for ($i = 0; ; $i++) {
        try {
            if ([IO.File]::Exists($arquivo)) { [IO.File]::Replace($tmp, $arquivo, [NullString]::Value) } else { [IO.File]::Move($tmp, $arquivo) }
            return
        } catch {
            if ($i -ge 20) { try { [IO.File]::Delete($tmp) } catch { }; throw }
            Start-Sleep -Milliseconds 50
        }
    }
}

function Save-GConfig($cfg, [string]$arquivo) {
    $cfg.Perfis = @($cfg.Perfis | Where-Object { $_ } | ForEach-Object { ConvertTo-GPerfil $_ })
    Save-GTextoAtomico $arquivo (ConvertTo-Json -InputObject $cfg -Depth 6)
}

# ───────────────────────── Filtro ─────────────────────────

function Format-GExtensao([string]$e) {
    if ([string]::IsNullOrWhiteSpace($e)) { return $null }
    $e = $e.Trim().TrimStart('*').ToLowerInvariant()
    if ($e.StartsWith('.')) { $e } else { '.' + $e }
}

function ConvertTo-GRegex([string]$padrao) {
    New-Object regex ('^' + [regex]::Escape($padrao.Trim()).Replace('\*', '.*').Replace('\?', '.') + '$'), 'IgnoreCase, CultureInvariant'
}

function Test-GEhCaminho([string]$e) { $e.Contains(':') -or $e.StartsWith('\\') }

function New-GFiltro($perfil) {
    $ext = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($e in @($perfil.Extensoes)) { $n = Format-GExtensao $e; if ($n) { [void]$ext.Add($n) } }
    $todas = @(@($perfil.Exclusoes) | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
    $caminhos = @($todas | Where-Object { Test-GEhCaminho $_ } | ForEach-Object { $_.TrimEnd('\') + '\' })
    $simples = @($todas | Where-Object { -not (Test-GEhCaminho $_) })
    $origem = "$($perfil.Origem)".TrimEnd('\')
    $ehDisco = $origem -match '^[A-Za-z]:$'
    $pastas = $script:PastasSempreIgnoradas + $(if ($ehDisco) { $script:PastasDeSistema } else { @('appdata') }) + $simples
    @{
        Ext      = $ext
        Arquivos = [regex[]]@(($script:ArquivosSempreIgnorados + $simples) | ForEach-Object { ConvertTo-GRegex $_ })
        Pastas   = [regex[]]@($pastas | ForEach-Object { ConvertTo-GRegex $_ })
        Caminhos = [string[]]$caminhos
        Origem   = $origem
    }
}

function Test-GPasta($f, [string]$nome) {
    foreach ($r in $f.Pastas) { if ($r.IsMatch($nome)) { return $false } }
    $true
}

function Test-GCaminhoExcluido($f, [string]$rel) {
    if ($f.Caminhos.Count -eq 0) { return $false }
    $c = $f.Origem + '\' + $rel + '\'
    foreach ($e in $f.Caminhos) { if ($c.StartsWith($e, [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    $false
}

# Só o nome do arquivo (as pastas já foram conferidas).
function Test-GNomeArquivo($f, [string]$nome) {
    if ($f.Ext.Count -gt 0 -and -not $f.Ext.Contains([IO.Path]::GetExtension($nome))) { return $false }
    foreach ($r in $f.Arquivos) { if ($r.IsMatch($nome)) { return $false } }
    $true
}

# Caminho relativo à origem: o arquivo entra no backup?
function Test-GArquivo($f, [string]$rel) {
    if ([string]::IsNullOrEmpty($rel)) { return $false }
    $partes = $rel.Split('\')
    if (-not (Test-GNomeArquivo $f $partes[-1])) { return $false }
    for ($i = 0; $i -lt $partes.Length - 1; $i++) { if (-not (Test-GPasta $f $partes[$i])) { return $false } }
    -not (Test-GCaminhoExcluido $f $rel)
}

function Test-GCaminhoPasta($f, [string]$rel) {
    if ([string]::IsNullOrEmpty($rel)) { return $true }
    foreach ($p in $rel.Split('\')) { if (-not (Test-GPasta $f $p)) { return $false } }
    -not (Test-GCaminhoExcluido $f $rel)
}

# ───────────────────────── Contexto ─────────────────────────

function New-GContexto($perfil, [string]$base, [string]$pastaLogs) {
    $base = (ConvertTo-GCurto $base).TrimEnd('\')
    # FAT/exFAT (pendrives) guardam a hora com 2 s de precisão; NTFS é exato.
    $tolerancia = 0.01
    if ($base -match '^[A-Za-z]:') { try { if ((New-Object IO.DriveInfo $base.Substring(0, 1)).DriveFormat -match 'FAT') { $tolerancia = 2 } } catch { } }
    @{
        Perfil       = $perfil
        Origem       = "$($perfil.Origem)".TrimEnd('\')
        Base         = $base
        Filtro       = New-GFiltro $perfil
        Log          = $pastaLogs
        MargemEspaco = 200MB
        Tolerancia   = $tolerancia
        Agora        = { Get-Date }
    }
}

function Test-GDestino($ctx) { [IO.Directory]::Exists((ConvertTo-GLongo ($ctx.Base + '\'))) }
function Test-GOrigem($ctx)  { [IO.Directory]::Exists((ConvertTo-GLongo ($ctx.Origem + '\'))) }

function Test-GNoBackup($ctx, [string]$rel) {
    $a = Get-GCaminhoAtual $ctx $rel
    [IO.File]::Exists($a) -or [IO.Directory]::Exists($a)
}

function Test-GSomenteNuvem([IO.FileSystemInfo]$fi) {
    $a = [int]$fi.Attributes
    (($a -band 0x400000) -ne 0) -or (($a -band 0x40000) -ne 0)
}

function Get-GErroBase($err) {
    $e = if ($err -is [System.Management.Automation.ErrorRecord]) { $err.Exception } else { $err }
    while ($e.InnerException) { $e = $e.InnerException }
    $e
}

# ───────────────────────── Cópia e versões ─────────────────────────

function Save-GVersao($ctx, [string]$rel, [string]$atual) {
    if ($ctx.Perfil.MaxVersoes -le 0) { [IO.File]::Delete($atual); return }
    $v = Get-GCaminhoLivre (Get-GNovaVersao $ctx $rel (& $ctx.Agora))
    New-GPastaPai $v
    [IO.File]::Move($atual, $v)
}

function Limit-GVersoes($ctx, [string]$rel) {
    $pasta = Get-GPastaVersoes $ctx $rel
    if (-not [IO.Directory]::Exists($pasta)) { return }
    $arqs = @([IO.Directory]::GetFiles($pasta) | Sort-Object -Descending)
    for ($i = $ctx.Perfil.MaxVersoes; $i -lt $arqs.Count; $i++) { try { [IO.File]::Delete($arqs[$i]) } catch { } }
}

# Resultado: Copiado | JaAtualizado | Ignorado | Bloqueado | Nuvem | SemEspaco | DestinoAusente | Erro
# -JaFiltrado (conferência): o caminho já passou pelo filtro e o disco só é conferido se precisar copiar.
function Copy-GArquivo($ctx, [string]$rel, [switch]$JaFiltrado) {
    if (-not $JaFiltrado -and -not (Test-GArquivo $ctx.Filtro $rel)) { return 'Ignorado' }
    $src = Get-GCaminhoOrigem $ctx $rel
    $fi = New-Object IO.FileInfo $src
    if (-not $fi.Exists) { return 'Ignorado' }
    if ($ctx.Perfil.IgnorarSomenteNuvem -and (Test-GSomenteNuvem $fi)) { return 'Ignorado' }
    if (-not $JaFiltrado -and -not (Test-GDestino $ctx)) { return 'DestinoAusente' }
    $dst = Get-GCaminhoAtual $ctx $rel
    $di = New-Object IO.FileInfo $dst
    if ($di.Exists -and $di.Length -eq $fi.Length -and
        [math]::Abs(($di.LastWriteTimeUtc - $fi.LastWriteTimeUtc).TotalSeconds) -le $ctx.Tolerancia) { return 'JaAtualizado' }
    if ($JaFiltrado -and -not (Test-GDestino $ctx)) { return 'DestinoAusente' }
    $base = ConvertTo-GCurto $ctx.Base
    if ($base -match '^[A-Za-z]:') {
        try {
            $livre = (New-Object IO.DriveInfo $base.Substring(0, 1)).AvailableFreeSpace
            if ($livre -lt ($fi.Length + $ctx.MargemEspaco)) { return 'SemEspaco' }
        } catch { }
    }
    $tmp = $dst + '.' + [guid]::NewGuid().ToString('N').Substring(0, 8) + $script:SufixoTemp
    try {
        New-GPastaPai $dst
        [IO.File]::Copy($src, $tmp, $true)
        $t = New-Object IO.FileInfo $tmp
        if ($t.IsReadOnly) { $t.IsReadOnly = $false }
        [IO.File]::SetLastWriteTimeUtc($tmp, $fi.LastWriteTimeUtc)
        $versao = [IO.File]::Exists($dst)
        if ($versao) { Save-GVersao $ctx $rel $dst }
        [IO.File]::Move($tmp, $dst)
        if ($versao -and $ctx.Perfil.MaxVersoes -gt 0) { Limit-GVersoes $ctx $rel }
        Write-GCtxLog $ctx ($(if ($versao) { 'Atualizado: ' } else { 'Copiado: ' }) + $rel)
        return 'Copiado'
    } catch {
        $e = Get-GErroBase $_
        try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch { }
        $hr = $e.HResult -band 0xFFFF
        if ($hr -eq 32 -or $hr -eq 33) { return 'Bloqueado' }
        if ($hr -ge 358 -and $hr -le 404) { return 'Nuvem' }          # erros do provedor de nuvem (Dropbox/OneDrive)
        if ($hr -eq 112 -or $hr -eq 39) { return 'SemEspaco' }
        if (-not (Test-GDestino $ctx)) { return 'DestinoAusente' }
        if (-not [IO.File]::Exists($src)) { return 'Ignorado' }       # apagado enquanto copiava
        Write-GCtxLog $ctx "ERRO ao copiar $rel : $($e.Message)"
        return 'Erro'
    }
}

# Coloca uma cópia de $de no local original de $rel. Se já existe um arquivo lá, ele é guardado no backup antes;
# se não der para guardá-lo (disco cheio, desconectado, arquivo travado…), nada é trocado e a função lança erro.
function Restore-GArquivo($ctx, [string]$rel, [string]$de) {
    $dest = Get-GCaminhoOrigem $ctx $rel
    if ([IO.File]::Exists((ConvertTo-GLongo $dest))) {
        $r = Copy-GArquivo $ctx $rel -JaFiltrado
        if ($r -notin 'Copiado', 'JaAtualizado') {
            $motivo = switch ($r) { 'SemEspaco' { 'o disco de backup está cheio' } 'DestinoAusente' { 'o disco de backup não está conectado' } 'Bloqueado' { 'o arquivo está aberto em outro programa' } default { "não foi possível copiá-lo ($r)" } }
            throw "Já existe um arquivo com esse nome lá e ele não pôde ser guardado no backup antes: $motivo. Nada foi trocado."
        }
        (New-Object IO.FileInfo (ConvertTo-GLongo $dest)).IsReadOnly = $false
    }
    New-GPastaPai $dest
    [IO.File]::Copy((ConvertTo-GLongo $de), (ConvertTo-GLongo $dest), $true); [IO.File]::SetLastWriteTime((ConvertTo-GLongo $dest), (Get-Date))
    Write-GCtxLog $ctx "Recuperado: $rel"
    ConvertTo-GCurto $dest
}

function Get-GVersoes($ctx, [string]$rel) {
    $lista = New-Object System.Collections.Generic.List[object]
    $a = New-Object IO.FileInfo (Get-GCaminhoAtual $ctx $rel)
    if ($a.Exists) { $lista.Add([pscustomobject]@{ Caminho = $a.FullName; Quando = $a.LastWriteTime; SalvoEm = $a.LastWriteTime; Tamanho = $a.Length; EhAtual = $true }) }
    $pasta = Get-GPastaVersoes $ctx $rel
    if ([IO.Directory]::Exists($pasta)) {
        $vs = foreach ($f in (New-Object IO.DirectoryInfo $pasta).GetFiles()) {
            $q = Get-GDataVersao $f.Name
            if ($q) { [pscustomobject]@{ Caminho = $f.FullName; Quando = $q; SalvoEm = $f.LastWriteTime; Tamanho = $f.Length; EhAtual = $false } }
        }
        foreach ($v in @($vs | Sort-Object Quando -Descending)) { $lista.Add($v) }
    }
    $lista
}

# ───────────────────────── Renomear, mover, apagar ─────────────────────────

function Move-GPasta([string]$de, [string]$para) {
    if ($de.Equals($para, [StringComparison]::OrdinalIgnoreCase)) {
        if ($de -cne $para) { $t = $de + '.guardiao-ren'; [IO.Directory]::Move($de, $t); [IO.Directory]::Move($t, $para) }   # só maiúsculas/minúsculas
        return
    }
    if (-not [IO.Directory]::Exists($para)) { New-GPastaPai $para; [IO.Directory]::Move($de, $para); return }
    # destino já existe: mescla
    foreach ($f in [IO.Directory]::GetFiles($de)) {
        $alvo = $para + '\' + [IO.Path]::GetFileName($f)
        if ([IO.File]::Exists($alvo)) {
            $alvo = $para + '\' + [IO.Path]::GetFileNameWithoutExtension($f) + ' (conflito ' + (Get-Date).ToString('yyyy-MM-dd HH-mm-ss') + ')' + [IO.Path]::GetExtension($f)
            $alvo = Get-GCaminhoLivre $alvo
        }
        [IO.File]::Move($f, $alvo)
    }
    foreach ($d in [IO.Directory]::GetDirectories($de)) { Move-GPasta $d ($para + '\' + [IO.Path]::GetFileName($d)) }
    try { [IO.Directory]::Delete($de, $false) } catch { }
}

# Repete no backup um renomear/mover feito na origem (arquivo ou pasta), levando as versões junto.
function Rename-GItem($ctx, [string]$velho, [string]$novo) {
    if (-not (Test-GDestino $ctx)) { return $false }
    $a = Get-GCaminhoAtual $ctx $velho; $b = Get-GCaminhoAtual $ctx $novo
    $moveu = $false
    try {
        if ([IO.Directory]::Exists($a)) { Move-GPasta $a $b; $moveu = $true }
        elseif ([IO.File]::Exists($a)) {
            New-GPastaPai $b
            if ($a.Equals($b, [StringComparison]::OrdinalIgnoreCase)) { [IO.File]::Move($a, $b) }
            else {
                if ([IO.File]::Exists($b)) { Save-GVersao $ctx $novo $b }
                [IO.File]::Move($a, $b)
            }
            $moveu = $true
        }
        $va = Get-GPastaVersoes $ctx $velho
        if ([IO.Directory]::Exists($va)) { Move-GPasta $va (Get-GPastaVersoes $ctx $novo) }
    } catch {
        Write-GCtxLog $ctx "ERRO ao renomear $velho → $novo : $((Get-GErroBase $_).Message)"
        return $false
    }
    if ($moveu) { Write-GCtxLog $ctx "Renomeado: $velho → $novo" }
    $moveu
}

# Manda para a lixeira do backup (nunca apaga de vez na hora).
function Remove-GItem($ctx, [string]$rel) {
    if (-not (Test-GDestino $ctx)) { return $false }
    $a = Get-GCaminhoAtual $ctx $rel
    $ehPasta = [IO.Directory]::Exists($a)
    if (-not $ehPasta -and -not [IO.File]::Exists($a)) { return $false }
    try {
        $l = Get-GCaminhoLivre (Get-GCaminhoLixeira $ctx $rel (& $ctx.Agora))
        New-GPastaPai $l
        if ($ehPasta) { [IO.Directory]::Move($a, $l) } else { [IO.File]::Move($a, $l) }
    } catch {
        Write-GCtxLog $ctx "ERRO ao mandar $rel para a lixeira: $((Get-GErroBase $_).Message)"
        return $false
    }
    Write-GCtxLog $ctx "Para a lixeira: $rel"
    $true
}

# ───────────────────────── Varredura ─────────────────────────

# Lista (relativa) dos arquivos da origem que entram no backup.
function Get-GArquivosOrigem($ctx, $estado) {
    $lista = New-Object System.Collections.Generic.List[string]
    $f = $ctx.Filtro
    $pilha = New-Object System.Collections.Generic.Stack[object]
    $pilha.Push(@((ConvertTo-GLongo ($ctx.Origem + '\')), '', 0))
    while ($pilha.Count -gt 0) {
        if ($estado -and $estado.Cancelar) { break }
        $item = $pilha.Pop(); $dir = $item[0]; $prefixo = $item[1]; $nivel = $item[2]
        try {
            foreach ($i in (New-Object IO.DirectoryInfo $dir).EnumerateFileSystemInfos()) {
                $rel = $prefixo + $i.Name
                if ($i -is [IO.DirectoryInfo]) {
                    $at = [int]$i.Attributes
                    if (($at -band 0x400) -and ($at -band 0x6)) { continue }   # junção/atalho de sistema (oculto/sistema)
                    if ($nivel -lt 64 -and (Test-GPasta $f $i.Name) -and -not (Test-GCaminhoExcluido $f $rel)) {
                        $pilha.Push(@(($dir.TrimEnd('\') + '\' + $i.Name), ($rel + '\'), ($nivel + 1)))
                    }
                } elseif (Test-GNomeArquivo $f $i.Name) {
                    if ($f.Caminhos.Count -eq 0 -or -not (Test-GCaminhoExcluido $f $rel)) { $lista.Add($rel) }
                }
            }
        } catch { }   # pasta sem permissão ou que sumiu
    }
    , $lista
}

function Get-GArquivosAtual($ctx) {
    $lista = New-Object System.Collections.Generic.List[string]
    $raiz = Get-GRaizAtual $ctx
    if (-not [IO.Directory]::Exists($raiz)) { return , $lista }
    $antigo = (Get-Date).AddDays(-1)
    $pilha = New-Object System.Collections.Generic.Stack[object]
    $pilha.Push(@($raiz, ''))
    while ($pilha.Count -gt 0) {
        $item = $pilha.Pop()
        try {
            foreach ($i in (New-Object IO.DirectoryInfo $item[0]).EnumerateFileSystemInfos()) {
                if ($i -is [IO.DirectoryInfo]) { $pilha.Push(@($i.FullName, ($item[1] + $i.Name + '\'))) }
                elseif ($i.Name.EndsWith($script:SufixoTemp)) {
                    if ($i.LastWriteTime -lt $antigo) { try { $i.Delete() } catch { } }   # sobra de uma cópia interrompida
                } else { $lista.Add($item[1] + $i.Name) }
            }
        } catch { }
    }
    , $lista
}

function Remove-GPastasVazias([string]$raiz) {
    if (-not [IO.Directory]::Exists($raiz)) { return }
    foreach ($d in [IO.Directory]::GetDirectories($raiz)) {
        Remove-GPastasVazias $d
        try { if (-not [IO.Directory]::EnumerateFileSystemEntries($d).GetEnumerator().MoveNext()) { [IO.Directory]::Delete($d, $false) } } catch { }
    }
}

# Apaga de vez o que passou do prazo: dias da lixeira e versões antigas.
function Clear-GVencidos($ctx) {
    $agora = & $ctx.Agora
    $p = $ctx.Perfil
    $lix = Get-GRaizLixeira $ctx
    if ($p.RegraApagados -eq 'Prazo' -and $p.DiasLixeira -gt 0 -and [IO.Directory]::Exists($lix)) {
        foreach ($d in [IO.Directory]::GetDirectories($lix)) {
            $dia = [datetime]::MinValue
            if ([datetime]::TryParseExact([IO.Path]::GetFileName($d), 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$dia) -and
                $dia -lt $agora.Date.AddDays(-$p.DiasLixeira)) {
                try { [IO.Directory]::Delete($d, $true); Write-GCtxLog $ctx "Lixeira de $($dia.ToString('dd/MM/yyyy')) apagada (passou de $($p.DiasLixeira) dias)" } catch { }
            }
        }
    }
    $ver = Get-GRaizVersoes $ctx
    if ($p.DiasVersoes -gt 0 -and [IO.Directory]::Exists($ver)) {
        $limite = $agora.AddDays(-$p.DiasVersoes); $n = 0
        foreach ($f in [IO.Directory]::EnumerateFiles($ver, '*', 'AllDirectories')) {
            $q = Get-GDataVersao ([IO.Path]::GetFileName($f))
            if ($q -and $q -lt $limite) { try { [IO.File]::Delete($f); $n++ } catch { } }
        }
        if ($n) { Write-GCtxLog $ctx "$n versões antigas apagadas (passaram de $($p.DiasVersoes) dias)" }
        Remove-GPastasVazias $ver
    }
}

# Conferência completa: copia o que falta/mudou, manda órfãos para a lixeira (com trava) e limpa vencidos.
# $limpar = $false pula a limpeza dos prazos e das pastas vazias (o serviço limpa uma vez por dia).
function Invoke-GVarredura($ctx, $estado, [bool]$limpar = $true) {
    $r = [ordered]@{ Verificados = 0; Copiados = 0; Erros = 0; ParaLixeira = 0; LimpezaSuspensa = $false; SemEspaco = $false; Aviso = ''; Falhas = @() }
    if (-not (Test-GOrigem $ctx)) { $r.Aviso = 'Pasta de origem não encontrada'; return [pscustomobject]$r }
    if (-not (Test-GDestino $ctx)) { $r.Aviso = 'Disco de backup ausente'; return [pscustomobject]$r }
    if ($estado) { $estado.Progresso = 'listando arquivos…' }
    $lista = Get-GArquivosOrigem $ctx $estado
    $presentes = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $falhas = New-Object System.Collections.Generic.List[string]
    $total = $lista.Count
    foreach ($rel in $lista) {
        if ($estado -and $estado.Cancelar) { $r.Aviso = 'Interrompida'; return [pscustomobject]$r }
        [void]$presentes.Add($rel)
        $r.Verificados++
        if ($estado -and ($r.Verificados % 50 -eq 0)) { $estado.Progresso = "$($r.Verificados) de $total" }
        switch (Copy-GArquivo $ctx $rel -JaFiltrado) {
            'Copiado' { $r.Copiados++ }
            'DestinoAusente' { $r.Aviso = 'Disco de backup desconectado durante a conferência'; return [pscustomobject]$r }
            'SemEspaco' { $r.SemEspaco = $true; $r.Erros++; $falhas.Add($rel) }
            { $_ -in 'Bloqueado', 'Nuvem', 'Erro' } { $r.Erros++; $falhas.Add($rel) }
        }
    }
    $r.Falhas = $falhas.ToArray()
    if ($estado -and $estado.Cancelar) { $r.Aviso = 'Interrompida'; return [pscustomobject]$r }

    # Órfãos: estão no backup mas não existem mais na origem.
    if ($estado) { $estado.Progresso = 'conferindo apagados…' }
    $atuais = Get-GArquivosAtual $ctx
    $orfaos = @($atuais | Where-Object { -not $presentes.Contains($_) -and -not [IO.File]::Exists((Get-GCaminhoOrigem $ctx $_)) })
    if ($orfaos.Count -ge 50 -and $orfaos.Count -gt 0.2 * $atuais.Count) {
        $r.LimpezaSuspensa = $true
        Write-GCtxLog $ctx "AVISO: $($orfaos.Count) de $($atuais.Count) arquivos sumiram da origem de uma vez. Por segurança, nada foi mandado para a lixeira. Se foi de propósito, apague-os do backup manualmente."
    } else {
        foreach ($o in $orfaos) {
            if (-not (Test-GDestino $ctx)) { break }
            if (Remove-GItem $ctx $o) { $r.ParaLixeira++ }
        }
    }
    if ($limpar) {
        Remove-GPastasVazias (Get-GRaizAtual $ctx)
        Clear-GVencidos $ctx
    }
    Write-GCtxLog $ctx ("Conferência concluída: {0} arquivos, {1} copiados, {2} para a lixeira{3}" -f $r.Verificados, $r.Copiados, $r.ParaLixeira,
        $(if ($r.Erros) { ", $($r.Erros) aguardando (abertos, na nuvem ou com erro)" } else { '' }))
    [pscustomobject]$r
}

# ───────────────────────── Discos ─────────────────────────

$script:CacheVolumes = $null; $script:CacheVolumesEm = [datetime]::MinValue
$script:CacheMarcador = @{}

# Pastas de dia da lixeira anteriores a $antesDe (para "Liberar espaço" e para confirmar a redução do prazo).
function Get-GDiasLixeira($ctx, [datetime]$antesDe) {
    $lix = Get-GRaizLixeira $ctx
    if (-not [IO.Directory]::Exists($lix)) { return }
    foreach ($d in [IO.Directory]::GetDirectories($lix)) {
        $dia = [datetime]::MinValue
        if ([datetime]::TryParseExact([IO.Path]::GetFileName($d), 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$dia) -and $dia -lt $antesDe.Date) { $d }
    }
}

function Get-GResumoLixeira($ctx, [datetime]$antesDe) {
    $n = 0; [int64]$bytes = 0
    foreach ($d in @(Get-GDiasLixeira $ctx $antesDe)) {
        try { foreach ($f in (New-Object IO.DirectoryInfo $d).EnumerateFiles('*', 'AllDirectories')) { $n++; $bytes += $f.Length } } catch { }
    }
    @{ Arquivos = $n; Bytes = $bytes }
}

# Apaga de vez (decisão do usuário) o que foi para a lixeira antes de $antesDe. Devolve quantos arquivos saíram.
function Clear-GLixeiraAntesDe($ctx, [datetime]$antesDe) {
    $total = 0
    foreach ($d in @(Get-GDiasLixeira $ctx $antesDe)) {
        $n = 0
        try { $n = @([IO.Directory]::GetFiles($d, '*', 'AllDirectories')).Count; [IO.Directory]::Delete($d, $true); $total += $n }
        catch { Write-GCtxLog $ctx "ERRO ao liberar espaço em $([IO.Path]::GetFileName($d)): $((Get-GErroBase $_).Message)" }
    }
    if ($total) { Write-GCtxLog $ctx "Liberar espaço: $total arquivo(s) apagados antes de $($antesDe.ToString('dd/MM/yyyy')) saíram de vez do backup" }
    $total
}

# Letra ('D:\') → identidade do volume ('\\?\Volume{...}\'), pelo mountvol (não trava como WMI/Get-Volume).
# Sem -SemCache, só roda o mountvol de novo quando as letras de disco mudam (ou a cada 60 s): leve para PC antigo.
function Get-GVolumes([switch]$SemCache) {
    $letras = [Environment]::GetLogicalDrives() -join ','
    if (-not $SemCache -and $script:CacheVolumes -and $letras -eq $script:CacheVolumesLetras -and
        ((Get-Date) - $script:CacheVolumesEm).TotalSeconds -lt 60) { return $script:CacheVolumes }
    $mapa = @{}; $atual = $null
    foreach ($l in (& "$env:SystemRoot\System32\mountvol.exe")) {
        $t = "$l".Trim()
        if ($t -match '^\\\\\?\\Volume\{[0-9a-fA-F-]+\}\\$') { $atual = $t }
        elseif ($atual -and $t -match '^[A-Za-z]:\\$') { $mapa[$t.ToUpper()] = $atual }
        elseif (-not $t) { $atual = $null }
    }
    $script:CacheVolumes = $mapa; $script:CacheVolumesEm = Get-Date; $script:CacheVolumesLetras = $letras
    $mapa
}

function Get-GVolumeId([string]$letra) {
    $l = $letra.Substring(0, 1).ToUpper() + ':\'
    $v = (Get-GVolumes)[$l]
    if (-not $v) { $v = (Get-GVolumes -SemCache)[$l] }
    $v
}

# Discos disponíveis para destino. Cada disco é consultado num processo separado com tempo-limite:
# alguns leitores de cartão/discos virtuais travam quem pergunta o estado deles, e um processo travado pode ser encerrado.
function Get-GDiscos {
    $vols = Get-GVolumes -SemCache
    $script = '$ProgressPreference = "SilentlyContinue"; $d = New-Object IO.DriveInfo $args[0]; if ($d.IsReady -and "$($d.DriveType)" -in "Fixed","Removable") { ' +
              'ConvertTo-Json -Compress -InputObject @{ R = $d.VolumeLabel; T = "$($d.DriveType)"; L = $d.AvailableFreeSpace; S = $d.TotalSize; F = $d.DriveFormat } }'
    $tarefas = foreach ($l in ($vols.Keys | Sort-Object)) {
        $c = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("& { $script } '$l'"))
        $psi = New-Object Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe", "-NoProfile -NonInteractive -EncodedCommand $c"
        $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
        $p = [Diagnostics.Process]::Start($psi)
        $null = $p.StandardError.ReadToEndAsync()
        @{ L = $l; P = $p; Saida = $p.StandardOutput.ReadToEndAsync() }
    }
    $limite = (Get-Date).AddSeconds(5)
    foreach ($t in @($tarefas)) {
        $resta = [math]::Max(0, [int]($limite - (Get-Date)).TotalMilliseconds)
        if ($t.P.WaitForExit($resta)) {
            $txt = "$($t.Saida.Result)".Trim()
            if ($txt) {
                $o = $txt | ConvertFrom-Json
                [pscustomobject]@{ Letra = $t.L; VolumeId = $vols[$t.L]; Rotulo = $o.R; Tipo = $o.T; Livre = [int64]$o.L; Total = [int64]$o.S; Formato = $o.F }
            }
        } else { try { $t.P.Kill() } catch { } }
        $t.P.Dispose()
    }
}

function Format-GTamanho([double]$b) {
    if ($b -ge 1TB) { '{0:N1} TB' -f ($b / 1TB) } elseif ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) }
    elseif ($b -ge 1MB) { '{0:N1} MB' -f ($b / 1MB) } elseif ($b -ge 1KB) { '{0:N0} KB' -f ($b / 1KB) } else { "$b bytes" }
}

function Read-GMarcador([string]$base) {
    $arq = (ConvertTo-GLongo $base.TrimEnd('\')) + '\' + $script:Marcador
    try {
        $fi = New-Object IO.FileInfo $arq
        if (-not $fi.Exists) { return $null }
        $c = $script:CacheMarcador[$arq]
        if ($c -and $c.Em -eq $fi.LastWriteTimeUtc) { return $c.Dados }
        $d = [IO.File]::ReadAllText($arq) | ConvertFrom-Json
        $script:CacheMarcador[$arq] = @{ Em = $fi.LastWriteTimeUtc; Dados = $d }
        $d
    } catch { $null }
}

function Write-GMarcador([string]$base, $perfil) {
    $m = Read-GMarcador $base
    if ($m -and $m.PerfilId -eq $perfil.Id -and $m.VolumeId -eq $perfil.DestinoVolumeId -and $m.Origem -eq $perfil.Origem) { return }
    $d = [ordered]@{ Aviso = 'Pasta de backup do Guardião de Arquivos. Não apague este arquivo.'; PerfilId = $perfil.Id; Nome = $perfil.Nome
                     Origem = $perfil.Origem; VolumeId = $perfil.DestinoVolumeId; Criado = (Get-Date).ToString('s') }
    $arq = (ConvertTo-GLongo $base.TrimEnd('\')) + '\' + $script:Marcador
    try {
        if ([IO.File]::Exists($arq)) { (New-Object IO.FileInfo $arq).Attributes = 'Normal' }
        [IO.File]::WriteAllText($arq, (ConvertTo-Json -InputObject $d), (New-Object Text.UTF8Encoding $false))
        (New-Object IO.FileInfo $arq).Attributes = 'Hidden'
    } catch { }
}

# Onde está o backup deste perfil agora (ex.: 'E:\Guardião\Dropbox'), ou $null se o disco não está conectado.
# O disco é reconhecido pela identidade do volume, não pela letra.
function Resolve-GBase($perfil) {
    if (-not $perfil.DestinoVolumeId) {
        $b = "$($perfil.DestinoPasta)".TrimEnd('\')
        if ($b -and [IO.Directory]::Exists((ConvertTo-GLongo ([IO.Path]::GetPathRoot($b))))) { return $b }
        return $null
    }
    $pasta = "$($perfil.DestinoPasta)".Trim('\')
    if ($perfil.DestinoUltimaLetra) {
        $b = $perfil.DestinoUltimaLetra.Substring(0, 1) + ':\' + $pasta
        $m = Read-GMarcador $b
        if ($m -and $m.VolumeId -eq $perfil.DestinoVolumeId) { return $b.TrimEnd('\') }
    }
    $vols = Get-GVolumes
    $letra = $null
    foreach ($k in $vols.Keys) { if ($vols[$k] -eq $perfil.DestinoVolumeId) { $letra = $k; break } }
    if ($letra) {
        # A lista guardada pode estar velha (cartão trocado no leitor, mesma letra): confirma com a lista de agora.
        $agora = Get-GVolumes -SemCache
        if ($agora[$letra] -ne $perfil.DestinoVolumeId) { $letra = $null; foreach ($k in $agora.Keys) { if ($agora[$k] -eq $perfil.DestinoVolumeId) { $letra = $k; break } } }
    }
    if (-not $letra) { return $null }
    $perfil.DestinoUltimaLetra = $letra
    ($letra + $pasta).TrimEnd('\')
}

# ───────────────────────── Estado e comandos (serviço ↔ interface) ─────────────────────────

function Read-GEstado([string]$dados) {
    $arq = "$dados\estado.json"
    for ($i = 0; $i -lt 3; $i++) {
        try { if ([IO.File]::Exists($arq)) { return [IO.File]::ReadAllText($arq, [Text.Encoding]::UTF8) | ConvertFrom-Json } else { return $null } }
        catch { Start-Sleep -Milliseconds 40 }
    }
    $null
}

function Send-GComando([string]$dados, [string]$acao, [string]$perfil = '', [int]$minutos = 0) {
    $pasta = "$dados\comandos"
    [IO.Directory]::CreateDirectory($pasta) | Out-Null
    $c = [ordered]@{ Acao = $acao; Perfil = $perfil; Minutos = $minutos; Em = (Get-Date).ToString('o') }
    Save-GTextoAtomico ("$pasta\" + (Get-Date).ToString('yyyyMMddHHmmssfff') + '_' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.json') (ConvertTo-Json -InputObject $c)
}

$script:Tarefas = @{ Servico = 'Guardião de Arquivos - Serviço'; Bandeja = 'Guardião de Arquivos - Bandeja'; Atualizacao = 'Guardião de Arquivos - Atualização' }

# ───────── versões e atualização ─────────

function Get-GVersaoLocal([string]$programa) {
    try { (Get-Content -LiteralPath "$programa\versao.txt" -TotalCount 1 -ErrorAction Stop).Trim() } catch { '0.0.0' }
}

# 'v1.2.0' / '1.2' → [version]; $null se não for número de versão
function ConvertTo-GVersao([string]$texto) {
    $t = "$texto".Trim().TrimStart('v', 'V')
    $v = $null
    if ($t -match '^\d+(\.\d+){1,3}$' -and [version]::TryParse($t, [ref]$v)) { return $v }
    $null
}

# Das versões publicadas no GitHub (releases: tag_name, zipball_url, draft, prerelease), a mais nova.
# Rascunhos e "pré-lançamentos" ficam de fora: servem para testar sem atualizar os PCs.
function Select-GVersaoMaisNova($releases) {
    @($releases | Where-Object { $_ -and -not $_.draft -and -not $_.prerelease } | ForEach-Object {
        $tag = if ($_.tag_name) { $_.tag_name } else { $_.name }
        $v = ConvertTo-GVersao $tag
        if ($v -and $_.zipball_url) { [pscustomobject]@{ Versao = $v; Tag = $tag; Zip = $_.zipball_url } }
    } | Sort-Object Versao -Descending) | Select-Object -First 1
}
function Get-GNomeTarefa([string]$qual) { $script:Tarefas[$qual] }

# Linha de comando que roda um script do Guardião sem janela de console.
function Get-GComandoOculto([string]$script, [string]$argumentos = '') {
    @{ Exe = "$env:SystemRoot\System32\conhost.exe"
       Args = "--headless `"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" $argumentos".Trim() }
}

function Test-GServicoAtivo([string]$dados) {
    $m = $null
    if ([Threading.Mutex]::TryOpenExisting((Get-GNomeMutex 'GuardiaoServico' $dados), [ref]$m)) { $m.Dispose(); return $true }
    $false
}

function Start-GServico([string]$programa, [string]$dados) {
    if (Test-GServicoAtivo $dados) { return }
    $t = Get-ScheduledTask -TaskName (Get-GNomeTarefa 'Servico') -ErrorAction SilentlyContinue
    if ($t -and $t.State -ne 'Disabled' -and ($t.Actions[0].Arguments -like "*$programa*")) { Start-ScheduledTask -TaskName $t.TaskName; return }
    $c = Get-GComandoOculto "$programa\servico.ps1" "-Dados `"$dados`""
    Start-Process -FilePath $c.Exe -ArgumentList $c.Args -WindowStyle Hidden
}

# ───────────────────────── Identidade no Windows ─────────────────────────
# Sem isto, a barra de tarefas e os avisos mostram "Windows PowerShell" (o programa que roda o Guardião).
# A chamada ao Windows é montada na memória: não usa Add-Type nem grava DLL, que o Smart App Control bloquearia.
$script:Shell32 = $null
function Get-GShell32 {
    if (-not $script:Shell32) {
        $asm = [AppDomain]::CurrentDomain.DefineDynamicAssembly((New-Object Reflection.AssemblyName 'GuardiaoNativo'), 'Run')
        $tb = $asm.DefineDynamicModule('GuardiaoNativo').DefineType('GuardiaoShell32', 'Public, Class')
        foreach ($d in @(@('SetCurrentProcessExplicitAppUserModelID', [Type[]]@([string])), @('GetCurrentProcessExplicitAppUserModelID', [Type[]]@([IntPtr].MakeByRefType())))) {
            $m = $tb.DefinePInvokeMethod($d[0], 'shell32.dll', 'Public, Static, PinvokeImpl', 'Standard', [int], $d[1], 'Winapi', 'Unicode')
            $m.SetImplementationFlags('PreserveSig')
        }
        $script:Shell32 = $tb.CreateType()
    }
    $script:Shell32
}

# Dá ao processo a identidade $id (a barra de tarefas mostra a janela com o escudo, e não junto do PowerShell)
# e registra nome e ícone para os avisos. Chamar antes de abrir qualquer janela. $true se deu certo.
function Set-GIdentidadeApp([string]$id, [string]$icone) {
    try {
        $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("Software\Classes\AppUserModelId\$id")
        try {
            if ($k.GetValue('DisplayName') -ne 'Guardião de Arquivos') { $k.SetValue('DisplayName', 'Guardião de Arquivos') }
            if ($k.GetValue('IconUri') -ne $icone) { $k.SetValue('IconUri', $icone) }
        } finally { $k.Dispose() }
    } catch { }
    try { (Get-GShell32)::SetCurrentProcessExplicitAppUserModelID($id) -eq 0 } catch { $false }
}
function Get-GIdentidadeApp {
    $p = [IntPtr]::Zero
    if ((Get-GShell32)::GetCurrentProcessExplicitAppUserModelID([ref]$p) -ne 0) { return $null }
    try { [Runtime.InteropServices.Marshal]::PtrToStringUni($p) } finally { [Runtime.InteropServices.Marshal]::FreeCoTaskMem($p) }
}
function Remove-GIdentidadeApp([string]$id) {
    try { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree("Software\Classes\AppUserModelId\$id", $false) } catch { }
}

function Get-GNomeMutex([string]$prefixo, [string]$dados) {
    $md5 = [Security.Cryptography.MD5]::Create()
    $h = [BitConverter]::ToString($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($dados.ToLowerInvariant().TrimEnd('\')))).Replace('-', '').Substring(0, 16)
    "Local\$prefixo.$h"
}

Export-ModuleMember -Function *-G*
