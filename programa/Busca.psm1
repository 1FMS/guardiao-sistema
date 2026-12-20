#requires -Version 5.1
# Guardião de Arquivos — busca: por nome ou por palavras do texto, arquivos apagados e pastas do backup.
# Sem interface (a interface roda Search-GArquivos numa thread separada). Lê o texto só na hora da busca.

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Guardiao.psm1') -DisableNameChecking
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$script:ExtTexto = @('.docx', '.docm', '.odt', '.txt', '.md', '.csv', '.rtf', '.doc')
$script:LimiteResultados = 300
$script:Latin = '[\u0020-\u007E\u00A0-\u00FF\u2013\u2014\u2018-\u201D]'

# ───────── texto ─────────

# Minúsculas e sem acentos: "Canção" → "cancao".
function ConvertTo-GNormal([string]$t) {
    if (-not $t) { return '' }
    [regex]::Replace($t.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '').ToLowerInvariant()
}

function Read-GXmlZip([string]$caminho, [string]$padraoEntradas) {
    $z = [IO.Compression.ZipFile]::OpenRead($caminho)
    try {
        $sb = New-Object Text.StringBuilder
        foreach ($e in $z.Entries) {
            if ($e.FullName -notmatch $padraoEntradas) { continue }
            $r = New-Object IO.StreamReader ($e.Open()), ([Text.Encoding]::UTF8)
            try { $xml = $r.ReadToEnd() } finally { $r.Dispose() }
            $xml = [regex]::Replace($xml, '</w:p>|</text:p>|</text:h>|<w:br\s*/>|<text:line-break\s*/>', "`n")
            $xml = [regex]::Replace($xml, '<w:tab\s*/>|<text:tab\s*/>|<text:s\s*/>', ' ')
            [void]$sb.Append([Net.WebUtility]::HtmlDecode([regex]::Replace($xml, '<[^>]+>', ''))).Append("`n")
        }
        $sb.ToString()
    } finally { $z.Dispose() }
}

function Read-GTextoSimples([string]$caminho) {
    $b = [IO.File]::ReadAllBytes($caminho)
    if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return [Text.Encoding]::UTF8.GetString($b, 3, $b.Length - 3) }
    if ($b.Length -ge 2 -and $b[0] -eq 0xFF -and $b[1] -eq 0xFE) { return [Text.Encoding]::Unicode.GetString($b, 2, $b.Length - 2) }
    if ($b.Length -ge 2 -and $b[0] -eq 0xFE -and $b[1] -eq 0xFF) { return [Text.Encoding]::BigEndianUnicode.GetString($b, 2, $b.Length - 2) }
    try { (New-Object Text.UTF8Encoding $false, $true).GetString($b) }      # UTF-8 válido
    catch { [Text.Encoding]::Default.GetString($b) }                         # senão, ANSI do Windows
}

# RTF → texto: ignora tabelas de fontes/cores, imagens e destinos {\*...}; converte \'hh e \uN.
function ConvertFrom-GRtf([string]$rtf) {
    $cp = [Text.Encoding]::GetEncoding(1252)
    $ignorar = @('fonttbl', 'colortbl', 'stylesheet', 'info', 'pict', 'object', 'themedata', 'colorschememapping', 'latentstyles',
                 'datastore', 'xmlnstbl', 'listtable', 'listoverridetable', 'rsidtbl', 'generator', 'filetbl', 'revtbl')
    $sb = New-Object Text.StringBuilder
    $pilha = New-Object System.Collections.Generic.Stack[bool]
    $pular = $false; $resto = 0
    foreach ($m in [regex]::Matches($rtf, "\\u-?\d+ ?|\\'[0-9a-fA-F]{2}|\\[a-zA-Z]+-?\d* ?|\\[^a-zA-Z]|[{}]|[^\\{}]+")) {
        $t = $m.Value
        switch -Regex ($t) {
            '^\{$' { $pilha.Push($pular); continue }
            '^\}$' { if ($pilha.Count) { $pular = $pilha.Pop() }; continue }
            '^\\\*$' { $pular = $true; continue }
            '^\\u-?\d' {
                if (-not $pular) { $n = [int]($t.Substring(2).Trim()); if ($n -lt 0) { $n += 65536 }; [void]$sb.Append([char]$n) }
                $resto = 1; continue
            }
            "^\\'" {
                if ($resto -gt 0) { $resto--; continue }
                if (-not $pular) { [void]$sb.Append($cp.GetString([byte[]]@([Convert]::ToByte($t.Substring(2), 16)))) }
                continue
            }
            '^\\[a-zA-Z]' {
                $nome = [regex]::Match($t, '^\\([a-zA-Z]+)').Groups[1].Value
                if ($nome -in $ignorar) { $pular = $true }
                elseif (-not $pular) { if ($nome -in 'par', 'line', 'sect', 'row', 'cell') { [void]$sb.Append("`n") } elseif ($nome -eq 'tab') { [void]$sb.Append(' ') } }
                continue
            }
            '^\\' { if (-not $pular -and $t.Length -eq 2 -and $t[1] -in '\', '{', '}') { [void]$sb.Append($t[1]) }; continue }
            default {
                $txt = $t -replace '[\r\n]', ''
                if ($resto -gt 0 -and $txt.Length) { $txt = $txt.Substring([math]::Min($resto, $txt.Length)); $resto = 0 }
                if (-not $pular) { [void]$sb.Append($txt) }
            }
        }
    }
    $sb.ToString()
}

# Word antigo (.doc, binário): melhor esforço — trechos legíveis em UTF-16 e em ANSI.
function Read-GDocAntigo([string]$caminho) {
    $b = [IO.File]::ReadAllBytes($caminho)
    $partes = New-Object System.Collections.Generic.List[string]
    foreach ($s in @([Text.Encoding]::Unicode.GetString($b), [Text.Encoding]::Unicode.GetString($b, 1, [math]::Max(0, $b.Length - 1)))) {
        foreach ($m in [regex]::Matches($s, "$script:Latin{4,}")) { $partes.Add($m.Value) }
    }
    foreach ($m in [regex]::Matches([Text.Encoding]::GetEncoding(1252).GetString($b), "$script:Latin{6,}")) { $partes.Add($m.Value) }
    $partes -join "`n"
}

# Texto de um documento, ou $null (tipo sem texto, grande demais, corrompido ou protegido).
function Get-GTexto([string]$caminho, [int64]$maxBytes = 30MB) {
    try {
        $l = ConvertTo-GLongo $caminho
        $fi = New-Object IO.FileInfo $l
        if (-not $fi.Exists -or $fi.Length -gt $maxBytes) { return $null }
        switch ($fi.Extension.ToLowerInvariant()) {
            { $_ -in '.docx', '.docm' } { return Read-GXmlZip $l '^word/(document|header\d*|footer\d*)\.xml$' }
            '.odt' { return Read-GXmlZip $l '^content\.xml$' }
            { $_ -in '.txt', '.md', '.csv' } { return Read-GTextoSimples $l }
            '.rtf' { return ConvertFrom-GRtf ([IO.File]::ReadAllText($l, [Text.Encoding]::GetEncoding(1252))) }
            '.doc' { return Read-GDocAntigo $l }
        }
    } catch { }
    $null
}

function Get-GPalavras([string]$termo) { @((ConvertTo-GNormal $termo) -split '\s+' | Where-Object { $_ }) }

# Trecho (~80 caracteres) em volta da primeira palavra encontrada, ou $null se faltar alguma palavra.
function Find-GTrecho([string]$texto, [string]$termo) {
    $palavras = Get-GPalavras $termo
    if (-not $palavras.Count -or -not $texto) { return $null }
    $n = ConvertTo-GNormal $texto
    $pos = [int]::MaxValue
    foreach ($p in $palavras) {
        $i = $n.IndexOf($p, [StringComparison]::Ordinal)
        if ($i -lt 0) { return $null }
        if ($i -lt $pos) { $pos = $i }
    }
    $fonte = if ($n.Length -eq $texto.Length) { $texto } else { $n }   # mesmas posições: mostra o texto original, com acentos
    $ini = [math]::Max(0, $pos - 30); $fim = [math]::Min($fonte.Length, $ini + 80)
    $t = [regex]::Replace($fonte.Substring($ini, $fim - $ini), '\s+', ' ').Trim()
    $(if ($ini -gt 0) { '…' } else { '' }) + $t + $(if ($fim -lt $fonte.Length) { '…' } else { '' })
}

function Test-GNomeTem([string]$nome, [string[]]$palavras) {
    $n = ConvertTo-GNormal $nome
    foreach ($p in $palavras) { if ($n.IndexOf($p, [StringComparison]::Ordinal) -lt 0) { return $false } }
    $true
}

# ───────── onde procurar ─────────

# Raízes de um backup: Atual e cada dia da lixeira (mais recentes primeiro).
function Get-GRaizesBusca($ctx) {
    $atual = Get-GRaizAtual $ctx
    if ([IO.Directory]::Exists($atual)) { @{ Raiz = $atual; Lixeira = $false; Dia = $null } }
    $lix = Get-GRaizLixeira $ctx
    if ([IO.Directory]::Exists($lix)) {
        foreach ($d in ([IO.Directory]::GetDirectories($lix) | Sort-Object -Descending)) {
            $dia = [datetime]::MinValue
            if ([datetime]::TryParseExact([IO.Path]::GetFileName($d), 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$dia)) {
                @{ Raiz = $d; Lixeira = $true; Dia = $dia }
            }
        }
    }
}

function Get-GArquivosDe([string]$raiz) {
    try { foreach ($f in [IO.Directory]::EnumerateFiles($raiz, '*', 'AllDirectories')) { if (-not $f.EndsWith('.guardiao-tmp')) { $f } } } catch { }
}

# Caminho na lixeira → caminho original. Quando o mesmo nome é apagado duas vezes no dia, o motor guarda o segundo
# como "nome (2).ext" ao lado do primeiro: só nesse caso o " (n)" sai. Um "Foto (1).jpg" de verdade fica como está.
function Get-GRelOriginal([string]$raiz, [string]$arq) {
    $rel = Get-GRelativo $raiz $arq
    $m = [regex]::Match($rel, ' \((\d+)\)(?=\.[^.\\]*$|$)')
    if (-not $m.Success -or [int]$m.Groups[1].Value -lt 2) { return $rel }
    $sem = $rel.Remove($m.Index, $m.Length)
    $irmao = (ConvertTo-GLongo $raiz.TrimEnd('\')) + '\' + $sem
    if ([IO.File]::Exists($irmao) -or [IO.Directory]::Exists($irmao)) { $sem } else { $rel }
}

function New-GResultado($alvo, $r, [string]$arq, [string]$trecho) {
    [pscustomobject]@{
        Backup = $alvo.Nome; Rel = $(if ($r.Lixeira) { Get-GRelOriginal $r.Raiz $arq } else { Get-GRelativo $r.Raiz $arq })
        Caminho = $arq; Lixeira = $r.Lixeira; ApagadoEm = $r.Dia; Trecho = $trecho; Ctx = $alvo.Ctx
    }
}

# Procura em todos os backups ($alvos = @{ Nome; Ctx }, só discos conectados) por nome ou por texto.
# $estado (hashtable sincronizada): Cancelar, Lidos, Total, Resultados (ArrayList sincronizada), Fim.
function Search-GArquivos($alvos, [string]$termo, [string]$modo, $estado) {
    try {
        $palavras = Get-GPalavras $termo
        if (-not $palavras.Count) { return }
        if ($modo -eq 'Texto') {
            $fila = New-Object System.Collections.Generic.List[object]
            foreach ($alvo in $alvos) {
                foreach ($r in @(Get-GRaizesBusca $alvo.Ctx)) {
                    foreach ($arq in (Get-GArquivosDe $r.Raiz)) {
                        if ($estado.Cancelar) { return }
                        if ([IO.Path]::GetExtension($arq).ToLowerInvariant() -in $script:ExtTexto) { $fila.Add(@($alvo, $r, $arq)) }
                    }
                }
            }
            $estado.Total = $fila.Count
            foreach ($item in $fila) {
                if ($estado.Cancelar -or $estado.Resultados.Count -ge $script:LimiteResultados) { return }
                $trecho = Find-GTrecho (Get-GTexto $item[2]) $termo
                $estado.Lidos++
                if ($trecho) { [void]$estado.Resultados.Add((New-GResultado $item[0] $item[1] $item[2] $trecho)) }
            }
        } else {
            foreach ($alvo in $alvos) {
                foreach ($r in @(Get-GRaizesBusca $alvo.Ctx)) {
                    foreach ($arq in (Get-GArquivosDe $r.Raiz)) {
                        if ($estado.Cancelar -or $estado.Resultados.Count -ge $script:LimiteResultados) { return }
                        $estado.Lidos++
                        if (Test-GNomeTem ([IO.Path]::GetFileName($arq)) $palavras) { [void]$estado.Resultados.Add((New-GResultado $alvo $r $arq $null)) }
                    }
                }
            }
        }
    } finally { $estado.Fim = $true }
}

# Arquivos apagados (lixeira) de todos os backups, mais recentes primeiro; $termo filtra pelo nome.
function Get-GApagados($alvos, [string]$termo) {
    $palavras = Get-GPalavras $termo
    $lista = foreach ($alvo in $alvos) {
        foreach ($r in @(Get-GRaizesBusca $alvo.Ctx | Where-Object { $_.Lixeira })) {
            foreach ($arq in (Get-GArquivosDe $r.Raiz)) {
                if ($palavras.Count -and -not (Test-GNomeTem ([IO.Path]::GetFileName($arq)) $palavras)) { continue }
                $fi = New-Object IO.FileInfo $arq
                [pscustomobject]@{ Backup = $alvo.Nome; Rel = (Get-GRelOriginal $r.Raiz $arq); Caminho = $arq; ApagadoEm = $r.Dia
                                   Tamanho = $fi.Length; Modificado = $fi.LastWriteTime; Ctx = $alvo.Ctx }
            }
        }
    }
    @($lista | Sort-Object ApagadoEm, Modificado -Descending)
}

# Conteúdo de uma pasta do backup (Atual\<relPasta>): pastas primeiro, em ordem alfabética.
function Get-GPasta($ctx, [string]$relPasta) {
    $relPasta = $relPasta.Trim('\')
    $dir = (Get-GRaizAtual $ctx) + $(if ($relPasta) { '\' + $relPasta } else { '' })
    if (-not [IO.Directory]::Exists($dir)) { return @() }
    $di = New-Object IO.DirectoryInfo $dir
    $pre = if ($relPasta) { $relPasta + '\' } else { '' }
    @(
        foreach ($d in @($di.GetDirectories() | Sort-Object Name)) { [pscustomobject]@{ Nome = $d.Name; Rel = $pre + $d.Name; EhPasta = $true; Tamanho = 0; Modificado = $d.LastWriteTime } }
        foreach ($f in @($di.GetFiles() | Where-Object { -not $_.Name.EndsWith('.guardiao-tmp') } | Sort-Object Name)) {
            [pscustomobject]@{ Nome = $f.Name; Rel = $pre + $f.Name; EhPasta = $false; Tamanho = $f.Length; Modificado = $f.LastWriteTime }
        }
    )
}

Export-ModuleMember -Function *-G*
