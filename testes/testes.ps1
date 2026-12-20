#requires -Version 5.1
<#
  Testes do Guardião de Arquivos.   Uso:  .\testes\testes.ps1  [-Filtro texto] [-SemServico]
  Usa só pastas temporárias; não mexe nos backups de verdade.
#>
param([string]$Filtro = '', [switch]$SemServico)
$ErrorActionPreference = 'Stop'
$programa = Join-Path (Split-Path $PSScriptRoot) 'programa'
Import-Module (Join-Path $programa 'Guardiao.psm1') -Force -DisableNameChecking

$script:Aprovados = 0; $script:Falhas = New-Object System.Collections.Generic.List[string]
function Teste([string]$nome, [scriptblock]$corpo) {
    if ($Filtro -and $nome -notlike "*$Filtro*") { return }
    try { & $corpo; $script:Aprovados++; Write-Host "  OK      $nome" -ForegroundColor Green }
    catch { $script:Falhas.Add("$nome :: $($_.Exception.Message) (linha $($_.InvocationInfo.ScriptLineNumber))"); Write-Host "  FALHOU  $nome :: $($_.Exception.Message) (linha $($_.InvocationInfo.ScriptLineNumber))" -ForegroundColor Red }
}
function Afirmar($condicao, [string]$msg) { if (-not $condicao) { throw "esperava: $msg" } }
function Igual($esperado, $obtido, [string]$msg) { if ("$esperado" -ne "$obtido") { throw "$msg — esperado <$esperado>, obtido <$obtido>" } }
function Esperar([scriptblock]$cond, [int]$segundos, [string]$msg) {
    $fim = (Get-Date).AddSeconds($segundos)
    while ((Get-Date) -lt $fim) { if (& $cond) { return }; Start-Sleep -Milliseconds 300 }
    throw "tempo esgotado ($segundos s) esperando: $msg"
}

$script:Ambientes = @()
function New-Ambiente([hashtable]$opcoes = @{}) {
    $raiz = Join-Path $env:TEMP ('guardiao-teste-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $origem = "$raiz\origem"; $destino = "$raiz\destino"
    New-Item -ItemType Directory -Force $origem, $destino | Out-Null
    $p = New-GPerfil
    $p.Nome = 'Teste'; $p.Origem = $origem; $p.DestinoPasta = $destino; $p.MaxVersoes = 3; $p.DiasVersoes = 30; $p.DiasLixeira = 30
    foreach ($k in $opcoes.Keys) { $p.$k = $opcoes[$k] }
    $ctx = New-GContexto $p $destino "$raiz\logs"
    $ctx.MargemEspaco = 0
    $script:Ambientes += $raiz
    @{ Raiz = $raiz; Origem = $origem; Destino = $destino; Perfil = $p; Ctx = $ctx }
}
function Escrever([string]$caminho, [string]$texto) {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName((ConvertTo-GLongo $caminho))) | Out-Null
    [IO.File]::WriteAllText((ConvertTo-GLongo $caminho), $texto)
}
function Ler([string]$caminho) { [IO.File]::ReadAllText((ConvertTo-GLongo $caminho)) }
function Existe([string]$caminho) { $l = ConvertTo-GLongo $caminho; [IO.File]::Exists($l) -or [IO.Directory]::Exists($l) }
function Contar([string]$pasta) { $l = ConvertTo-GLongo $pasta; if ([IO.Directory]::Exists($l)) { @([IO.Directory]::GetFiles($l, '*', 'AllDirectories')).Count } else { 0 } }

Write-Host "`nMotor" -ForegroundColor Cyan

Teste 'Filtro: extensões, temporários, pastas de sistema e exclusões' {
    $p = New-GPerfil; $p.Origem = 'C:\'; $p.Extensoes = @('docx', '.PDF'); $p.Exclusoes = @('C:\Users\ana\Dropbox', '*.bak', 'node_modules')
    $f = New-GFiltro $p
    Afirmar (Test-GArquivo $f 'Users\ana\Documents\a.docx') 'docx incluído'
    Afirmar (Test-GArquivo $f 'Users\ana\Documents\A.PDF') 'PDF em maiúsculas incluído'
    Afirmar (-not (Test-GArquivo $f 'Users\ana\Documents\a.xlsx')) 'xlsx fora'
    Afirmar (-not (Test-GArquivo $f 'Users\ana\Documents\~$a.docx')) 'temporário do Word fora'
    Afirmar (-not (Test-GArquivo $f 'Windows\x\a.pdf')) 'Windows fora (disco inteiro)'
    Afirmar (-not (Test-GArquivo $f 'Users\ana\AppData\Local\a.pdf')) 'AppData fora'
    Afirmar (-not (Test-GArquivo $f 'Users\ana\Dropbox\a.docx')) 'exclusão por caminho'
    Afirmar (Test-GArquivo $f 'Users\ana\Documents\Dropbox\a.docx') 'outra pasta com o mesmo nome continua'
    Afirmar (-not (Test-GArquivo $f 'proj\node_modules\a.pdf')) 'exclusão por nome de pasta'
    $p2 = New-GPerfil; $p2.Origem = 'C:\Users\ana\Dropbox'
    $f2 = New-GFiltro $p2
    Afirmar (Test-GArquivo $f2 'Windows\qualquer.xyz') 'origem comum: pasta chamada Windows entra; todos os tipos'
    Afirmar (-not (Test-GArquivo $f2 '.dropbox.cache\x.bin')) 'cache do Dropbox fora'
}

Teste 'Configuração: salvar e ler mantém listas de 1 item' {
    $a = New-Ambiente
    $cfg = New-GConfig; $p = New-GPerfil; $p.Nome = 'Só um'; $p.Extensoes = @('.pdf'); $p.Exclusoes = @('C:\x')
    $cfg.Perfis = @($p)
    Save-GConfig $cfg "$($a.Raiz)\config.json"
    $lido = Read-GConfig "$($a.Raiz)\config.json"
    Save-GConfig $lido "$($a.Raiz)\config.json"     # gravar por cima de um arquivo que já existe
    $lido = Read-GConfig "$($a.Raiz)\config.json"
    Igual 1 @($lido.Perfis).Count 'perfis'
    Igual 'Só um' $lido.Perfis[0].Nome 'nome com acento'
    Igual 1 @($lido.Perfis[0].Extensoes).Count 'extensões'
    Igual '.pdf' $lido.Perfis[0].Extensoes[0] 'extensão'
    Afirmar ((Get-Content "$($a.Raiz)\config.json" -Raw) -match '"Extensoes":\s*\[') 'Extensoes gravada como lista'
    [IO.File]::WriteAllText("$($a.Raiz)\config.json", '{ quebrado')
    Igual 0 @((Read-GConfig "$($a.Raiz)\config.json").Perfis).Count 'arquivo corrompido vira configuração vazia'
    Afirmar (Test-Path "$($a.Raiz)\config.json.corrompido") 'cópia do corrompido guardada'
}

Teste 'Cópia preserva a data e não copia de novo o que já está igual' {
    $a = New-Ambiente
    Escrever "$($a.Origem)\pasta\doc.docx" 'conteúdo'
    $data = (Get-Date).AddDays(-400); [IO.File]::SetLastWriteTime("$($a.Origem)\pasta\doc.docx", $data)
    Igual 'Copiado' (Copy-GArquivo $a.Ctx 'pasta\doc.docx') 'primeira cópia'
    Igual 'conteúdo' (Ler "$($a.Destino)\Atual\pasta\doc.docx") 'conteúdo'
    Afirmar ([math]::Abs(([IO.File]::GetLastWriteTime("$($a.Destino)\Atual\pasta\doc.docx") - $data).TotalSeconds) -lt 2) 'data preservada'
    Igual 'JaAtualizado' (Copy-GArquivo $a.Ctx 'pasta\doc.docx') 'segunda vez'
    Igual 0 (@(Get-ChildItem $a.Destino -Recurse -Filter '*.guardiao-tmp')).Count 'sem temporários sobrando'
}

Teste 'Versões: guarda as anteriores até o limite' {
    $a = New-Ambiente
    $t = [datetime]'2026-01-01 10:00:00'; $script:relogio = $t
    $a.Ctx.Agora = { $script:relogio }
    for ($i = 1; $i -le 5; $i++) {
        Escrever "$($a.Origem)\a.txt" "versão $i"
        [IO.File]::SetLastWriteTime("$($a.Origem)\a.txt", $t.AddMinutes($i))
        $script:relogio = $t.AddMinutes($i)
        Igual 'Copiado' (Copy-GArquivo $a.Ctx 'a.txt') "cópia $i"
    }
    Igual 'versão 5' (Ler "$($a.Destino)\Atual\a.txt") 'atual'
    $vs = @(Get-GVersoes $a.Ctx 'a.txt')
    Igual 4 $vs.Count 'atual + 3 versões'
    Afirmar $vs[0].EhAtual 'primeira é a atual'
    Igual 'versão 4' (Ler $vs[1].Caminho) 'versão mais recente primeiro'
    Igual 'versão 2' (Ler $vs[3].Caminho) 'a mais antiga guardada'
}

Teste 'Documento antigo editado hoje mantém a versão anterior' {
    $a = New-Ambiente
    Escrever "$($a.Origem)\velho.docx" 'antes'
    [IO.File]::SetLastWriteTime("$($a.Origem)\velho.docx", (Get-Date).AddYears(-2))
    Copy-GArquivo $a.Ctx 'velho.docx' | Out-Null
    Escrever "$($a.Origem)\velho.docx" 'depois'
    Copy-GArquivo $a.Ctx 'velho.docx' | Out-Null
    Clear-GVencidos $a.Ctx
    $vs = @(Get-GVersoes $a.Ctx 'velho.docx')
    Igual 2 $vs.Count 'versão anterior não pode sumir na limpeza'
    Igual 'antes' (Ler $vs[1].Caminho) 'conteúdo anterior'
}

Teste 'Caminhos com mais de 260 caracteres' {
    $a = New-Ambiente
    $rel = (1..8 | ForEach-Object { 'pasta-com-nome-bem-comprido-' + $_ }) -join '\'
    $rel += '\documento.docx'
    Escrever "$($a.Origem)\$rel" 'longo'
    Afirmar (("$($a.Destino)\Atual\$rel").Length -gt 260) 'caminho realmente longo'
    Igual 'Copiado' (Copy-GArquivo $a.Ctx $rel) 'cópia'
    Igual 'longo' (Ler "$($a.Destino)\Atual\$rel") 'conteúdo'
    $novo = $rel.Replace('documento.docx', 'renomeado.docx')
    Afirmar (Rename-GItem $a.Ctx $rel $novo) 'renomear'
    Afirmar (Remove-GItem $a.Ctx $novo) 'apagar'
}

Teste 'Arquivo somente leitura' {
    $a = New-Ambiente
    Escrever "$($a.Origem)\ro.pdf" 'x'
    (Get-Item "$($a.Origem)\ro.pdf").IsReadOnly = $true
    Igual 'Copiado' (Copy-GArquivo $a.Ctx 'ro.pdf') 'cópia'
    (Get-Item "$($a.Origem)\ro.pdf").IsReadOnly = $false
    Escrever "$($a.Origem)\ro.pdf" 'y'
    [IO.File]::SetLastWriteTime("$($a.Origem)\ro.pdf", (Get-Date).AddMinutes(1))   # mesmo tamanho: a data é o que muda
    (Get-Item "$($a.Origem)\ro.pdf").IsReadOnly = $true
    Igual 'Copiado' (Copy-GArquivo $a.Ctx 'ro.pdf') 'atualização'
    Igual 'y' (Ler "$($a.Destino)\Atual\ro.pdf") 'conteúdo novo'
    (Get-Item "$($a.Origem)\ro.pdf").IsReadOnly = $false
}

Teste 'Arquivo aberto e travado: tenta depois' {
    $a = New-Ambiente
    Escrever "$($a.Origem)\aberto.xlsx" 'x'
    $fs = [IO.File]::Open("$($a.Origem)\aberto.xlsx", 'Open', 'ReadWrite', 'None')
    try { Igual 'Bloqueado' (Copy-GArquivo $a.Ctx 'aberto.xlsx') 'travado' } finally { $fs.Dispose() }
    Igual 'Copiado' (Copy-GArquivo $a.Ctx 'aberto.xlsx') 'depois de fechar'
}

Teste 'Renomear e mover levam as versões junto' {
    $a = New-Ambiente
    Escrever "$($a.Origem)\a.docx" '1'; Copy-GArquivo $a.Ctx 'a.docx' | Out-Null
    Escrever "$($a.Origem)\a.docx" '22'; Copy-GArquivo $a.Ctx 'a.docx' | Out-Null
    Afirmar (Rename-GItem $a.Ctx 'a.docx' 'sub\b.docx') 'mover'
    Afirmar (-not (Existe "$($a.Destino)\Atual\a.docx")) 'nome antigo sumiu'
    Igual '22' (Ler "$($a.Destino)\Atual\sub\b.docx") 'novo nome'
    Igual 2 @(Get-GVersoes $a.Ctx 'sub\b.docx').Count 'versão foi junto'
    Escrever "$($a.Origem)\P\x.txt" 'x'; Copy-GArquivo $a.Ctx 'P\x.txt' | Out-Null
    Afirmar (Rename-GItem $a.Ctx 'P' 'Q') 'renomear pasta'
    Igual 'x' (Ler "$($a.Destino)\Atual\Q\x.txt") 'pasta renomeada'
    Afirmar (Rename-GItem $a.Ctx 'Q' 'q') 'só maiúsculas/minúsculas'
    Afirmar ((Get-ChildItem "$($a.Destino)\Atual" -Directory).Name -ccontains 'q') 'nome com minúscula'
}

Teste 'Apagar manda para a lixeira (sem sobrescrever)' {
    $a = New-Ambiente
    Escrever "$($a.Origem)\a.pdf" '1'; Copy-GArquivo $a.Ctx 'a.pdf' | Out-Null
    Afirmar (Remove-GItem $a.Ctx 'a.pdf') 'apagar'
    Escrever "$($a.Origem)\a.pdf" '2'; Copy-GArquivo $a.Ctx 'a.pdf' | Out-Null
    Afirmar (Remove-GItem $a.Ctx 'a.pdf') 'apagar de novo'
    $dia = (Get-Date).ToString('yyyy-MM-dd')
    Igual '1' (Ler "$($a.Destino)\Lixeira\$dia\a.pdf") 'primeiro'
    Igual '2' (Ler "$($a.Destino)\Lixeira\$dia\a (2).pdf") 'segundo'
    Afirmar (-not (Remove-GItem $a.Ctx 'nao-existe.pdf')) 'inexistente'
}

Teste 'Conferência: copia o que falta e manda órfãos para a lixeira' {
    $a = New-Ambiente
    1..5 | ForEach-Object { Escrever "$($a.Origem)\d$_\f$_.txt" "$_" }
    Escrever "$($a.Destino)\Atual\orfao.txt" 'velho'
    $r = Invoke-GVarredura $a.Ctx $null
    Igual 5 $r.Copiados 'copiados'
    Igual 1 $r.ParaLixeira 'órfão'
    Afirmar (Existe "$($a.Destino)\Lixeira\$((Get-Date).ToString('yyyy-MM-dd'))\orfao.txt") 'órfão na lixeira'
    $r2 = Invoke-GVarredura $a.Ctx $null
    Igual 0 $r2.Copiados 'nada novo na segunda'
}

Teste 'Trava de segurança: sumiço em massa não esvazia o backup' {
    $a = New-Ambiente
    1..60 | ForEach-Object { Escrever "$($a.Origem)\f$_.txt" "$_" }
    Invoke-GVarredura $a.Ctx $null | Out-Null
    Get-ChildItem $a.Origem -File | Remove-Item
    Escrever "$($a.Origem)\sobrou.txt" 's'
    $r = Invoke-GVarredura $a.Ctx $null
    Afirmar $r.LimpezaSuspensa 'limpeza suspensa'
    Igual 61 (Contar "$($a.Destino)\Atual") 'backup intacto'
}

Teste 'Origem ou destino ausente não estraga nada' {
    $a = New-Ambiente
    Escrever "$($a.Destino)\Atual\x.txt" 'x'
    Remove-Item $a.Origem -Recurse
    $r = Invoke-GVarredura $a.Ctx $null
    Igual 'Pasta de origem não encontrada' $r.Aviso 'aviso'
    Afirmar (Existe "$($a.Destino)\Atual\x.txt") 'backup intacto'
}

Teste 'Limpeza: apaga só o que passou do prazo' {
    $a = New-Ambiente @{ RegraApagados = 'Prazo' }
    $velho = (Get-Date).AddDays(-40).ToString('yyyy-MM-dd'); $novo = (Get-Date).AddDays(-5).ToString('yyyy-MM-dd')
    Escrever "$($a.Destino)\Lixeira\$velho\a.txt" 'v'; Escrever "$($a.Destino)\Lixeira\$novo\b.txt" 'n'
    Escrever "$($a.Destino)\Versões\c.txt\$((Get-Date).AddDays(-40).ToString('yyyy-MM-dd_HH-mm-ss')).txt" 'v'
    Escrever "$($a.Destino)\Versões\c.txt\$((Get-Date).AddDays(-1).ToString('yyyy-MM-dd_HH-mm-ss')).txt" 'n'
    Clear-GVencidos $a.Ctx
    Afirmar (-not (Existe "$($a.Destino)\Lixeira\$velho")) 'lixeira vencida apagada'
    Afirmar (Existe "$($a.Destino)\Lixeira\$novo\b.txt") 'lixeira recente mantida'
    Igual 1 (Contar "$($a.Destino)\Versões") 'só a versão recente'
}

Teste 'Apagados: para sempre não apaga nada antigo' {
    $a = New-Ambiente @{ RegraApagados = 'Sempre' }
    $velho = (Get-Date).AddDays(-800).ToString('yyyy-MM-dd')
    Escrever "$($a.Destino)\Lixeira\$velho\a.txt" 'v'
    Clear-GVencidos $a.Ctx
    Afirmar (Existe "$($a.Destino)\Lixeira\$velho\a.txt") 'apagado há 800 dias continua'
    Igual 'Sempre' (New-GPerfil).RegraApagados 'padrão de backup novo'
}

Teste 'Apagados: perfil antigo sem regra vira Sempre' {
    Igual 'Sempre' (ConvertTo-GPerfil ([pscustomobject]@{ Nome = 'x'; DiasLixeira = 0 })).RegraApagados 'DiasLixeira 0 gravado à mão'
    Igual 'Sempre' (ConvertTo-GPerfil ([pscustomobject]@{ Nome = 'x'; DiasLixeira = 90 })).RegraApagados 'perfil antigo de 90 dias'
    Igual 'Sempre' (ConvertTo-GPerfil ([pscustomobject]@{ Nome = 'x'; RegraApagados = 'Espelho' })).RegraApagados 'valor desconhecido'
    $p = ConvertTo-GPerfil ([pscustomobject]@{ Nome = 'x'; RegraApagados = 'Prazo'; DiasLixeira = 30 })
    Igual 'Prazo' $p.RegraApagados 'prazo escolhido é mantido'
    Igual 30 $p.DiasLixeira 'dias do prazo'
}

Teste 'Versões: 0 dias guarda para sempre, respeitando o limite' {
    $a = New-Ambiente @{ DiasVersoes = 0 }
    Escrever "$($a.Destino)\Versões\c.txt\$((Get-Date).AddDays(-400).ToString('yyyy-MM-dd_HH-mm-ss')).txt" 'v'
    Clear-GVencidos $a.Ctx
    Igual 1 (Contar "$($a.Destino)\Versões") 'versão de 400 dias mantida'
    Igual 0 (New-GPerfil).DiasVersoes 'padrão: para sempre'
    Igual 10 (New-GPerfil).MaxVersoes 'padrão: 10 versões'
}

Teste 'Recuperar: guarda antes o arquivo que está lá, ou não troca nada' {
    $a = New-Ambiente
    $ontem = (Get-Date).AddDays(-1)
    Escrever "$($a.Origem)\Docs\carta.txt" 'NOVA'                       # ainda não foi para o backup
    $lix = Get-GCaminhoLixeira $a.Ctx 'Docs\carta.txt' $ontem; Escrever $lix 'VELHA'
    $a.Ctx.MargemEspaco = 1PB                                           # disco de backup "cheio"
    $erro = $null; try { [void](Restore-GArquivo $a.Ctx 'Docs\carta.txt' $lix) } catch { $erro = $_ }
    Afirmar $erro 'recusa quando não consegue guardar o que está lá'
    Igual 'NOVA' (Ler "$($a.Origem)\Docs\carta.txt") 'o arquivo de lá não foi trocado'
    $a.Ctx.MargemEspaco = 0
    $d = Restore-GArquivo $a.Ctx 'Docs\carta.txt' $lix
    Igual "$($a.Origem)\Docs\carta.txt" $d 'devolve o caminho recuperado'
    Igual 'VELHA' (Ler $d) 'recuperado'
    Igual 'NOVA' (Ler "$($a.Destino)\Atual\Docs\carta.txt") 'o de lá ficou guardado no backup'
    Afirmar (Existe $lix) 'o apagado continua na lixeira (copiar, não mover)'
    $r2 = Restore-GArquivo $a.Ctx 'Novo\nada.txt' $lix
    Igual 'VELHA' (Ler $r2) 'recupera para pasta que não existe mais'
}

Teste 'Liberar espaço: resumo e apagar antes da data' {
    $a = New-Ambiente @{ RegraApagados = 'Sempre' }
    $antigo = (Get-Date).AddDays(-400).ToString('yyyy-MM-dd'); $recente = (Get-Date).AddDays(-10).ToString('yyyy-MM-dd')
    Escrever "$($a.Destino)\Lixeira\$antigo\x\a.txt" '12345'; Escrever "$($a.Destino)\Lixeira\$antigo\b.txt" '67890'
    Escrever "$($a.Destino)\Lixeira\$recente\c.txt" 'c'
    $r = Get-GResumoLixeira $a.Ctx (Get-Date).AddDays(-365)
    Igual 2 $r.Arquivos 'arquivos antes da data'
    Igual 10 $r.Bytes 'bytes antes da data'
    Igual 2 (Clear-GLixeiraAntesDe $a.Ctx (Get-Date).AddDays(-365)) 'apagados de vez'
    Afirmar (-not (Existe "$($a.Destino)\Lixeira\$antigo")) 'dia antigo saiu'
    Afirmar (Existe "$($a.Destino)\Lixeira\$recente\c.txt") 'dia recente ficou'
}

Teste 'Configuração: opções novas com padrão' {
    $a = New-Ambiente
    $c = New-GConfig
    Igual 3 $c.AvisarDiscoAusenteDias 'aviso de disco'
    Igual 'Normal' $c.TamanhoLetra 'tamanho da letra'
    Igual $false $c.TutorialVisto 'tutorial'
    $c.AvisarDiscoAusenteDias = 5; $c.TamanhoLetra = 'Grande'; $c.TutorialVisto = $true
    Save-GConfig $c "$($a.Raiz)\config.json"
    $l = Read-GConfig "$($a.Raiz)\config.json"
    Igual 5 $l.AvisarDiscoAusenteDias 'aviso lido'; Igual 'Grande' $l.TamanhoLetra 'letra lida'; Igual $true $l.TutorialVisto 'tutorial lido'
    [IO.File]::WriteAllText("$($a.Raiz)\config.json", '{"TamanhoLetra":"Enorme","AvisarDiscoAusenteDias":0}')
    $l = Read-GConfig "$($a.Raiz)\config.json"
    Igual 'Normal' $l.TamanhoLetra 'valor inválido vira Normal'; Igual 0 $l.AvisarDiscoAusenteDias '0 desliga'
}

Teste 'Volumes: não roda mountvol de novo se os discos não mudaram' {
    [void](Get-GVolumes -SemCache)
    $t = & (Get-Module Guardiao) { $script:CacheVolumesEm }
    Start-Sleep -Seconds 6
    [void](Get-GVolumes)
    Igual $t (& (Get-Module Guardiao) { $script:CacheVolumesEm }) 'cache mantido (mesmas letras de disco)'
}

Teste 'Conferência sem limpeza não apaga vencidos' {
    $a = New-Ambiente @{ RegraApagados = 'Prazo'; DiasLixeira = 30 }
    $velho = (Get-Date).AddDays(-40).ToString('yyyy-MM-dd')
    Escrever "$($a.Destino)\Lixeira\$velho\a.txt" 'v'
    Escrever "$($a.Origem)\x.txt" 'x'
    $r = Invoke-GVarredura $a.Ctx $null $false
    Igual 1 $r.Copiados 'copiou normalmente'
    Afirmar (Existe "$($a.Destino)\Lixeira\$velho\a.txt") 'sem limpeza: vencido continua'
    [void](Invoke-GVarredura $a.Ctx $null $true)
    Afirmar (-not (Existe "$($a.Destino)\Lixeira\$velho")) 'com limpeza: vencido sai'
}

Teste 'Conferência respeita exclusão por caminho' {
    $a = New-Ambiente
    $a.Perfil.Exclusoes = @("$($a.Origem)\Fora"); $a.Ctx = New-GContexto $a.Perfil $a.Destino "$($a.Raiz)\logs"; $a.Ctx.MargemEspaco = 0
    Escrever "$($a.Origem)\Fora\x.txt" 'x'; Escrever "$($a.Origem)\Dentro\y.txt" 'y'
    $r = Invoke-GVarredura $a.Ctx $null
    Igual 1 $r.Copiados 'só o de dentro'
    Afirmar (-not (Existe "$($a.Destino)\Atual\Fora")) 'pasta excluída fora do backup'
}

Teste 'Disco reconhecido pela identidade, não pela letra' {
    $a = New-Ambiente
    $volC = Get-GVolumeId 'C:'
    Afirmar ($volC -match '^\\\\\?\\Volume\{') 'identidade do C:'
    $p = New-GPerfil; $p.Id = 'teste-volume'; $p.DestinoVolumeId = $volC; $p.DestinoUltimaLetra = 'Z:\'; $p.DestinoPasta = $a.Destino.Substring(3)
    Igual $a.Destino (Resolve-GBase $p) 'achou mesmo com a letra errada'
    Igual 'C:\' $p.DestinoUltimaLetra 'letra atualizada'
    Write-GMarcador $a.Destino $p
    Igual $a.Destino (Resolve-GBase $p) 'pelo marcador'
    $p.DestinoVolumeId = '\\?\Volume{00000000-0000-0000-0000-000000000000}\'
    Igual '' "$(Resolve-GBase $p)" 'disco ausente'
}

Teste 'Disco: lista de discos guardada e desatualizada não engana' {
    # Cartão trocado no leitor: a letra é a mesma, mas o disco é outro. A lista guardada ainda aponta o disco antigo.
    $falso = '\\?\Volume{11111111-1111-1111-1111-111111111111}\'
    & (Get-Module Guardiao) { param($f) $script:CacheVolumes = @{ 'C:\' = $f }; $script:CacheVolumesEm = Get-Date; $script:CacheVolumesLetras = [Environment]::GetLogicalDrives() -join ',' } $falso
    $p = New-GPerfil; $p.Id = 'teste-cache'; $p.DestinoVolumeId = $falso; $p.DestinoUltimaLetra = ''; $p.DestinoPasta = 'guardiao-nao-existe'
    Igual '' "$(Resolve-GBase $p)" 'o disco que não está conectado não é confundido com o que está na mesma letra'
}

Write-Host "`nBusca" -ForegroundColor Cyan
Import-Module (Join-Path $programa 'Busca.psm1') -Force -DisableNameChecking -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
function New-Zip([string]$caminho, [hashtable]$entradas) {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($caminho)) | Out-Null
    $z = [IO.Compression.ZipFile]::Open($caminho, 'Create')
    try { foreach ($k in $entradas.Keys) { $w = New-Object IO.StreamWriter ($z.CreateEntry($k).Open()), (New-Object Text.UTF8Encoding $false); $w.Write($entradas[$k]); $w.Dispose() } }
    finally { $z.Dispose() }
}
function New-Docx([string]$caminho, [string]$texto) {
    New-Zip $caminho @{ 'word/document.xml' = "<?xml version=`"1.0`"?><w:document xmlns:w=`"x`"><w:body><w:p><w:r><w:t>$texto</w:t></w:r></w:p></w:body></w:document>" }
}
function New-AlvoBusca($a, [string]$nome) { @{ Nome = $nome; Ctx = $a.Ctx } }
function New-EstadoBusca { [hashtable]::Synchronized(@{ Cancelar = $false; Lidos = 0; Total = 0; Resultados = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); Fim = $false }) }

Teste 'Busca: normaliza acentos e maiúsculas' {
    Igual 'cancao agua' (ConvertTo-GNormal 'Canção ÁGUA') 'normalizado'
}

Teste 'Busca: lê texto de docx, odt, txt, rtf e doc' {
    $a = New-Ambiente; $d = $a.Raiz
    New-Docx "$d\a.docx" 'Aluguel do Apartamento'
    Afirmar ((Get-GTexto "$d\a.docx") -match 'Aluguel do Apartamento') 'docx'
    New-Zip "$d\b.odt" @{ 'content.xml' = '<office:document-content><text:p>aluguel &amp; condomínio</text:p></office:document-content>' }
    Afirmar ((Get-GTexto "$d\b.odt") -match 'aluguel & condomínio') 'odt com entidade'
    [IO.File]::WriteAllText("$d\c.txt", 'pão de queijo', [Text.Encoding]::Default)
    Afirmar ((Get-GTexto "$d\c.txt") -match 'pão de queijo') 'txt ANSI'
    [IO.File]::WriteAllText("$d\c8.txt", 'maçã', (New-Object Text.UTF8Encoding $false))
    Afirmar ((Get-GTexto "$d\c8.txt") -match 'maçã') 'txt UTF-8 sem BOM'
    [IO.File]::WriteAllText("$d\d.rtf", "{\rtf1\ansi{\fonttbl{\f0 Arial;}}{\*\generator Word;}cl\'e1usula \b aluguel\b0 \u231?a}", [Text.Encoding]::ASCII)
    $rtf = Get-GTexto "$d\d.rtf"
    Afirmar ($rtf -match 'cláusula aluguel') "rtf: <$rtf>"
    Afirmar ($rtf -match 'ça') 'rtf \u'
    Afirmar ($rtf -notmatch 'Arial|generator') 'rtf sem tabela de fontes'
    $r = New-Object Random 7; $lixo = New-Object byte[] 3000; $r.NextBytes($lixo)
    $doc = [byte[]]($lixo + [Text.Encoding]::Unicode.GetBytes('reajuste anual do contrato') + $lixo)
    [IO.File]::WriteAllBytes("$d\e.doc", $doc)
    Afirmar ((Get-GTexto "$d\e.doc") -match 'reajuste anual') 'doc antigo (UTF-16)'
    [IO.File]::WriteAllText("$d\f.docx", 'não sou zip')
    Afirmar ($null -eq (Get-GTexto "$d\f.docx")) 'docx inválido → nada, sem erro'
    Afirmar ($null -eq (Get-GTexto "$d\c.txt" 3)) 'maior que o limite → nada'
    Afirmar ($null -eq (Get-GTexto "$d\foto.jpg")) 'tipo sem texto → nada'
}

Teste 'Busca: trecho exige todas as palavras' {
    $t = Find-GTrecho 'O valor do aluguel do apartamento será reajustado em março.' 'apartamento ALUGUEL'
    Afirmar ($t -match 'aluguel do apartamento') "trecho: <$t>"
    Afirmar ($null -eq (Find-GTrecho 'O valor do aluguel do apartamento' 'aluguel casa')) 'falta uma palavra'
    Afirmar ((Find-GTrecho 'Reajuste em março' 'marco') -match 'março') 'sem acento acha com acento'
    $longo = ('palavra ' * 100) + 'alvo ' + ('fim ' * 100)
    $t = Find-GTrecho $longo 'alvo'
    Afirmar ($t.Length -le 100 -and $t.StartsWith('…') -and $t.EndsWith('…')) "trecho curto com reticências: <$t>"
}

Teste 'Busca: por nome em dois backups e na lixeira' {
    $a = New-Ambiente; $b = New-Ambiente
    Escrever "$($a.Destino)\Atual\Pasta\Contrato Canção.docx" 'x'
    $dia = (Get-Date).AddDays(-3).ToString('yyyy-MM-dd')
    Escrever "$($b.Destino)\Lixeira\$dia\velho\contrato b.pdf" 'y'
    Escrever "$($b.Destino)\Atual\outro.txt" 'z'
    $e = New-EstadoBusca
    Search-GArquivos @((New-AlvoBusca $a 'Documentos'), (New-AlvoBusca $b 'Dropbox')) 'CONTRATO cancao' 'Nome' $e
    Igual 1 $e.Resultados.Count 'só o que tem as duas palavras no nome'
    $e = New-EstadoBusca
    Search-GArquivos @((New-AlvoBusca $a 'Documentos'), (New-AlvoBusca $b 'Dropbox')) 'CONTRATO' 'Nome' $e
    Igual 2 $e.Resultados.Count 'dois resultados'
    Afirmar $e.Fim 'terminou'
    $lix = @($e.Resultados | Where-Object { $_.Lixeira })[0]
    Igual 'Dropbox' $lix.Backup 'backup do apagado'
    Igual 'velho\contrato b.pdf' $lix.Rel 'caminho original'
    Igual (Get-Date).AddDays(-3).Date $lix.ApagadoEm 'data em que foi apagado'
    Igual 'Pasta\Contrato Canção.docx' @($e.Resultados | Where-Object { -not $_.Lixeira })[0].Rel 'atual'
}

Teste 'Busca: por texto com trecho' {
    $a = New-Ambiente
    New-Docx "$($a.Destino)\Atual\Casa\recibo.docx" 'recibo do aluguel de março'
    New-Docx "$($a.Destino)\Atual\Casa\outro.docx" 'nada a ver'
    $e = New-EstadoBusca
    Search-GArquivos @(New-AlvoBusca $a 'Documentos') 'aluguel marco' 'Texto' $e
    Igual 1 $e.Resultados.Count 'um resultado'
    Afirmar ($e.Resultados[0].Trecho -match 'aluguel') 'trecho'
    Igual 2 $e.Lidos 'leu os dois'
}

Teste 'Busca: Cancelar interrompe e disco ausente não quebra' {
    $a = New-Ambiente
    Escrever "$($a.Destino)\Atual\contrato.txt" 'x'
    $e = New-EstadoBusca; $e.Cancelar = $true
    Search-GArquivos @(New-AlvoBusca $a 'Documentos') 'contrato' 'Nome' $e
    Igual 0 $e.Resultados.Count 'cancelado antes'
    Afirmar $e.Fim 'termina mesmo cancelado'
    $sem = New-Ambiente; $sem.Ctx.Base = "$($sem.Raiz)\nao-existe"
    $e = New-EstadoBusca
    Search-GArquivos @((New-AlvoBusca $sem 'Sumido'), (New-AlvoBusca $a 'Documentos')) 'contrato' 'Nome' $e
    Igual 1 $e.Resultados.Count 'o outro backup continua'
}

Teste 'Busca: um erro aparece como erro, antes do fim' {
    $a = New-Ambiente
    $lix = "$($a.Destino)\Lixeira"; [IO.Directory]::CreateDirectory($lix) | Out-Null
    $eu = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls $lix /deny "*${eu}:(RD)" | Out-Null   # a lixeira existe, mas não pode ser lida
    try {
        $e = New-EstadoBusca
        $lancou = $false
        try { Search-GArquivos @(New-AlvoBusca $a 'Documentos') 'contrato' 'Nome' $e } catch { $lancou = $true }
        Afirmar (-not $lancou) 'a busca não quebra quem chamou'
        Afirmar ("$($e.Erro)") "o motivo fica registrado: <$($e.Erro)>"
        Afirmar $e.Fim 'termina'
    } finally { & icacls $lix /remove:d "*$eu" | Out-Null }
}

Teste 'Busca: resultado diz quantas versões estão guardadas' {
    $a = New-Ambiente
    $rel = 'Casa\recibo.txt'
    Escrever (Get-GCaminhoAtual $a.Ctx $rel) 'agora'
    Escrever "$(Get-GPastaVersoes $a.Ctx $rel)\$((Get-Date).AddDays(-2).ToString('yyyy-MM-dd_HH-mm-ss')).txt" 'antes'
    Escrever "$(Get-GPastaVersoes $a.Ctx $rel)\$((Get-Date).AddDays(-5).ToString('yyyy-MM-dd_HH-mm-ss')).txt" 'bem antes'
    $e = New-EstadoBusca
    Search-GArquivos @(New-AlvoBusca $a 'Documentos') 'recibo' 'Nome' $e
    Igual 3 $e.Resultados[0].Versoes 'a de agora e duas anteriores'
}

Teste 'Busca: arquivo recuperado sai da lista de apagados' {
    $a = New-Ambiente
    $lix = Get-GCaminhoLixeira $a.Ctx 'Cartas\carta.txt' (Get-Date).AddDays(-1)
    Escrever $lix 'texto da carta'
    Escrever (Get-GCaminhoLixeira $a.Ctx 'Cartas\outra.txt' (Get-Date).AddDays(-1)) 'apagada de verdade'
    Igual 2 @(Get-GApagados @(New-AlvoBusca $a 'Documentos') '').Count 'dois apagados'
    [void](Restore-GArquivo $a.Ctx 'Cartas\carta.txt' $lix)
    $l = @(Get-GApagados @(New-AlvoBusca $a 'Documentos') '')
    Igual 1 $l.Count 'o recuperado não aparece mais como apagado'
    Igual 'Cartas\outra.txt' $l[0].Rel 'o outro continua'
    Escrever "$($a.Origem)\Cartas\carta.txt" 'outro texto, mesmo nome'
    Igual 2 @(Get-GApagados @(New-AlvoBusca $a 'Documentos') '').Count 'se lá tem outro arquivo com o mesmo nome, o apagado volta a aparecer'
}

Teste 'Busca: apagados e pastas' {
    $a = New-Ambiente
    $d1 = (Get-Date).AddDays(-1).ToString('yyyy-MM-dd'); $d9 = (Get-Date).AddDays(-9).ToString('yyyy-MM-dd')
    Escrever "$($a.Destino)\Lixeira\$d9\antigo.txt" 'a'
    Escrever "$($a.Destino)\Lixeira\$d1\Docs\carta.docx" 'b'
    Escrever "$($a.Destino)\Lixeira\$d1\Docs\carta (2).docx" 'b2'
    Escrever "$($a.Destino)\Lixeira\$d1\Fotos\Foto (1).jpg" 'f'
    $l = @(Get-GApagados @(New-AlvoBusca $a 'Documentos') '')
    Igual 4 $l.Count 'quatro apagados'
    Igual 'antigo.txt' $l[3].Rel 'mais recente primeiro'
    Igual 2 @($l | Where-Object { $_.Rel -eq 'Docs\carta.docx' }).Count 'o (2) de um nome repetido volta ao nome original'
    Igual 1 @($l | Where-Object { $_.Rel -eq 'Fotos\Foto (1).jpg' }).Count 'um (1) de verdade no nome fica como está'
    Igual 1 @(Get-GApagados @(New-AlvoBusca $a 'Documentos') 'ANTIGO').Count 'filtra pelo nome'
    Escrever "$($a.Destino)\Atual\b.txt" 'b'; Escrever "$($a.Destino)\Atual\Zeta\c.txt" 'c'
    $p = @(Get-GPasta $a.Ctx '')
    Igual 'Zeta' $p[0].Nome 'pasta primeiro'
    Afirmar $p[0].EhPasta 'é pasta'
    Igual 'Zeta\c.txt' @(Get-GPasta $a.Ctx 'Zeta')[0].Rel 'dentro da pasta'
}

Write-Host "`nInterface" -ForegroundColor Cyan
Teste 'Interface: sem erros de sintaxe' {
    foreach ($f in 'guardiao.ps1', 'servico.ps1', 'Guardiao.psm1', 'Busca.psm1', 'atualizar.ps1') {
        $erros = $null
        [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $programa $f), [ref]$null, [ref]$erros)
        Igual 0 @($erros).Count "erros de sintaxe em $f $(@($erros | ForEach-Object { "linha $($_.Extent.StartLineNumber): $($_.Message)" }) -join '; ')"
    }
}
Teste 'Interface: todas as telas abrem e desenham sem erro' {
    $a = New-Ambiente
    $dados = "$($a.Raiz)\dados"; [IO.Directory]::CreateDirectory($dados) | Out-Null
    $a.Perfil.Nome = 'Documentos'; $a.Perfil.DestinoRotulo = 'HD Externo'
    $ausente = New-GPerfil; $ausente.Nome = 'Fotos'; $ausente.Origem = $a.Origem; $ausente.DestinoPasta = "$($a.Raiz)\disco-desconectado\Fotos"
    $cfg = New-GConfig; $cfg.Perfis = @($a.Perfil, $ausente); $cfg.TutorialVisto = $true
    Save-GConfig $cfg "$dados\config.json"
    $rel = 'Casa\Contrato de aluguel.docx'
    New-Docx (Get-GCaminhoAtual $a.Ctx $rel) 'O valor do aluguel será reajustado.'
    New-Docx "$(Get-GPastaVersoes $a.Ctx $rel)\$((Get-Date).AddDays(-3).ToString('yyyy-MM-dd_HH-mm-ss')).docx" 'Rascunho do aluguel.'
    New-Docx (Get-GCaminhoLixeira $a.Ctx 'Cartas\Carta do aluguel.docx' (Get-Date).AddDays(-2)) 'Carta sobre o aluguel.'
    New-Docx (Get-GCaminhoLixeira $a.Ctx 'Contas\Antiga.docx' (Get-Date).AddDays(-60)) 'Conta antiga.'
    $estado = [ordered]@{ Atualizado = (Get-Date).AddMinutes(30).ToString('o'); Pid = 0; PausadoAte = ''; Perfis = @(
        [ordered]@{ Id = $a.Perfil.Id; Nome = 'Documentos'; Estado = 'EmDia'; Detalhe = ''; UltimaVarredura = (Get-Date).ToString('o'); DiscoVistoEm = (Get-Date).ToString('o'); Arquivos = 1; UltimaCopia = (Get-Date).AddMinutes(-5).ToString('o') }
        [ordered]@{ Id = $ausente.Id; Nome = 'Fotos'; Estado = 'DiscoAusente'; Detalhe = 'Disco de backup desconectado'; UltimaVarredura = ''; DiscoVistoEm = (Get-Date).AddDays(-4).ToString('o'); Arquivos = 0; UltimaCopia = '' }) }
    [IO.File]::WriteAllText("$dados\estado.json", (ConvertTo-Json $estado -Depth 4))
    $telas = "$($a.Raiz)\telas"
    $p = Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$programa\guardiao.ps1`"", '-Dados', "`"$dados`"", '-Captura', "`"$telas`"")
    if (-not $p.WaitForExit(240000)) { $p.Kill(); throw 'a interface não terminou as capturas em 4 minutos' }
    $falhas = "$dados\logs\interface-falhas.log"
    Afirmar (-not (Test-Path $falhas)) "nenhum erro na interface: $(if (Test-Path $falhas) { (Get-Content $falhas -TotalCount 3) -join ' ' })"
    Igual 0 $p.ExitCode 'código de saída'
    foreach ($n in 'inicio', 'configuracoes', 'procurar', 'apagados', 'confirmar', 'tutorial-1', 'assistente-1', 'assistente-2', 'assistente-3', 'assistente-4') { Afirmar (Test-Path "$telas\$n.png") "imagem $n.png" }
    $v = @(Get-Content "$telas\verificacoes.txt" -Encoding UTF8)
    Igual 4 @($v | Where-Object { $_ -like 'ok:*' }).Count "verificações na janela: $($v -join ' / ')"
}

Teste 'Interface: aparece como Guardião, não como PowerShell' {
    # num processo separado: a identidade vale para o processo inteiro
    $ico = Join-Path $programa 'guardiao.ico'
    $cmd = "Import-Module '$programa\Guardiao.psm1' -DisableNameChecking; [void](Set-GIdentidadeApp 'Guardiao.Teste' '$ico'); Get-GIdentidadeApp"
    try {
        $id = & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command $cmd
        Igual 'Guardiao.Teste' "$id".Trim() 'identidade do processo no Windows (barra de tarefas)'
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Classes\AppUserModelId\Guardiao.Teste')
        Afirmar $k 'nome e ícone registrados para os avisos'
        Igual 'Guardião de Arquivos' $k.GetValue('DisplayName') 'nome nos avisos'
        Igual $ico $k.GetValue('IconUri') 'ícone nos avisos'
        $k.Dispose()
    } finally { Remove-GIdentidadeApp 'Guardiao.Teste' }
    Afirmar (-not [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Classes\AppUserModelId\Guardiao.Teste')) 'desinstalar remove o registro'
}

Write-Host "`nAtualização automática" -ForegroundColor Cyan
Teste 'Atualização: escolhe a versão publicada mais nova' {
    Igual '1.2.0' (ConvertTo-GVersao 'v1.2.0') 'tag com v'
    Igual '1.10' (ConvertTo-GVersao '1.10') 'sem v'
    Afirmar ($null -eq (ConvertTo-GVersao 'teste')) 'tag que não é versão'
    Afirmar ($null -eq (ConvertTo-GVersao 'v1.2.0-beta')) 'tag com sufixo'
    $rel = @(
        [pscustomobject]@{ tag_name = 'v1.9.0'; zipball_url = 'z190'; draft = $false; prerelease = $false },
        [pscustomobject]@{ tag_name = 'v1.10.0'; zipball_url = 'z1100'; draft = $false; prerelease = $false },
        [pscustomobject]@{ tag_name = 'v2.0.0'; zipball_url = 'z200'; draft = $false; prerelease = $true },
        [pscustomobject]@{ tag_name = 'v3.0.0'; zipball_url = 'z300'; draft = $true; prerelease = $false },
        [pscustomobject]@{ tag_name = 'nightly'; zipball_url = 'zn'; draft = $false; prerelease = $false })
    $n = Select-GVersaoMaisNova $rel
    Igual '1.10.0' $n.Versao '1.10 é mais nova que 1.9 (comparação numérica); pré-lançamento e rascunho ignorados'
    Igual 'z1100' $n.Zip 'pacote certo'
    Afirmar ($null -eq (Select-GVersaoMaisNova @())) 'sem versões'
    Afirmar ((Select-GVersaoMaisNova $rel[0]).Versao -lt [version]'1.10.0') 'versão local maior não atualiza'
}

Teste 'Atualização: configuração liga/desliga e pacote ruim não é instalado' {
    $a = New-Ambiente; $dados = "$($a.Raiz)\dados"
    $c = New-GConfig; Afirmar $c.AtualizarAutomaticamente 'ligada por padrão'
    $c.AtualizarAutomaticamente = $false; Save-GConfig $c "$dados\config.json"
    Afirmar (-not (Read-GConfig "$dados\config.json").AtualizarAutomaticamente) 'desligada é lembrada'
    $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $atualizar = Join-Path $programa 'atualizar.ps1'
    # desligada: não faz nada (nem procura)
    & $ps -NoProfile -ExecutionPolicy Bypass -File $atualizar -Dados $dados; Igual 0 $LASTEXITCODE 'desligada sai sem erro'
    Afirmar (-not (Existe "$dados\atualizacao.json")) 'desligada não procura'
    # pacote sem os arquivos do programa
    Escrever "$($a.Raiz)\pct1\x\instalar.ps1" "'oi'"
    Compress-Archive -Path "$($a.Raiz)\pct1\*" -DestinationPath "$($a.Raiz)\incompleto.zip"
    & $ps -NoProfile -ExecutionPolicy Bypass -File $atualizar -Dados $dados -Zip "$($a.Raiz)\incompleto.zip" -Versao 9.0.0
    Igual 1 $LASTEXITCODE 'pacote incompleto recusado'
    Afirmar ((Ler "$dados\atualizacao.json") -match 'incompleto') 'motivo registrado'
    # pacote com erro de sintaxe
    foreach ($f in 'servico.ps1', 'guardiao.ps1', 'Guardiao.psm1', 'Busca.psm1', 'atualizar.ps1') { Escrever "$($a.Raiz)\pct2\x\programa\$f" "'ok'" }
    Escrever "$($a.Raiz)\pct2\x\instalar.ps1" "Write-Host 'INSTALOU'; if ("
    Compress-Archive -Path "$($a.Raiz)\pct2\*" -DestinationPath "$($a.Raiz)\sintaxe.zip"
    & $ps -NoProfile -ExecutionPolicy Bypass -File $atualizar -Dados $dados -Zip "$($a.Raiz)\sintaxe.zip" -Versao 9.0.0
    Igual 1 $LASTEXITCODE 'pacote com erro recusado'
    Afirmar ((Ler "$dados\atualizacao.json") -match 'sintaxe') 'motivo registrado'
    Afirmar ((Ler "$dados\logs\guardiao_$((Get-Date).ToString('yyyy-MM-dd')).log") -match 'não foi possível atualizar') 'aviso no registro'
}

if (-not $SemServico) {
    Write-Host "`nServiço (rodando de verdade em segundo plano)" -ForegroundColor Cyan
    Teste 'Serviço: tempo real, Word, renomear, apagar, desconectar/reconectar, pausa' {
        $a = New-Ambiente
        $dados = "$($a.Raiz)\dados"
        $volC = Get-GVolumeId 'C:'
        $p = New-GPerfil; $p.Nome = 'Integração'; $p.Origem = $a.Origem; $p.DestinoVolumeId = $volC; $p.DestinoRotulo = 'Teste'
        $p.DestinoUltimaLetra = 'C:\'; $p.DestinoPasta = $a.Destino.Substring(3) + '\Guardião\Integração'
        $base = "$($a.Destino)\Guardião\Integração"
        Escrever "$($a.Origem)\inicial.docx" 'já existia'
        $cfg = New-GConfig; $cfg.Perfis = @($p); Save-GConfig $cfg "$dados\config.json"
        $args = "-NoProfile -ExecutionPolicy Bypass -File `"$programa\servico.ps1`" -Dados `"$dados`" -EsperaCopia 1 -EsperaApagar 4 -EsperaNovaTentativa 2"
        $proc = Start-Process powershell.exe -ArgumentList $args -WindowStyle Hidden -PassThru
        function Estado { $e = Read-GEstado $dados; if ($e) { @($e.Perfis)[0] } }
        try {
            Esperar { (Estado).Estado -eq 'EmDia' -and (Existe "$base\Atual\inicial.docx") } 40 'primeira conferência'
            Afirmar (Existe "$base\.guardiao.json") 'marcador no destino'
            Afirmar ((Estado).DiscoVistoEm) 'disco visto registrado no estado'
            Igual 1 (Estado).Arquivos 'quantos arquivos estão guardados'
            Afirmar ((Estado).UltimaCopia) 'quando foi a última cópia'
            Afirmar (Existe "$dados\discos-vistos.json") 'arquivo de discos vistos'
            $t1 = [IO.File]::GetLastWriteTimeUtc("$dados\estado.json")
            Start-Sleep -Seconds 5
            Igual $t1.Ticks ([IO.File]::GetLastWriteTimeUtc("$dados\estado.json")).Ticks 'estado não regravado sem mudança'

            Escrever "$($a.Origem)\novo\doc.docx" 'v1'
            Esperar { (Existe "$base\Atual\novo\doc.docx") } 20 'arquivo novo copiado em tempo real'

            # Salvamento estilo Word: renomeia o original para ~WRL.tmp, grava ~WRD.tmp e renomeia para o nome final
            Rename-Item "$($a.Origem)\novo\doc.docx" '~WRL0001.tmp'
            Escrever "$($a.Origem)\novo\~WRD0002.tmp" 'v2'
            Rename-Item "$($a.Origem)\novo\~WRD0002.tmp" 'doc.docx'
            Remove-Item "$($a.Origem)\novo\~WRL0001.tmp"
            Esperar { (Ler "$base\Atual\novo\doc.docx") -eq 'v2' } 20 'salvamento do Word atualizou'
            Start-Sleep -Seconds 6
            Igual 0 (Contar "$base\Lixeira") 'salvamento do Word não manda nada para a lixeira'
            Igual 1 (Contar "$base\Versões") 'versão anterior guardada'

            Rename-Item "$($a.Origem)\novo" 'renomeada'
            Esperar { (Existe "$base\Atual\renomeada\doc.docx") -and -not (Existe "$base\Atual\novo") } 20 'pasta renomeada no backup'

            Remove-Item "$($a.Origem)\inicial.docx"
            Esperar { -not (Existe "$base\Atual\inicial.docx") } 20 'apagado saiu do Atual'
            Afirmar (Contar "$base\Lixeira") 'apagado foi para a lixeira'

            # Desconectar: a identidade do disco deixa de bater
            $p.DestinoVolumeId = '\\?\Volume{00000000-0000-0000-0000-000000000000}\'; $cfg.Perfis = @($p); Save-GConfig $cfg "$dados\config.json"
            Esperar { (Estado).Estado -eq 'DiscoAusente' } 20 'estado Disco ausente'
            Escrever "$($a.Origem)\durante.pdf" 'feito com o disco fora'
            Start-Sleep -Seconds 3
            Afirmar (-not (Existe "$base\Atual\durante.pdf")) 'nada copiado com o disco fora'
            $p.DestinoVolumeId = $volC; $cfg.Perfis = @($p); Save-GConfig $cfg "$dados\config.json"
            Esperar { (Existe "$base\Atual\durante.pdf") } 30 'ao reconectar, copia o que mudou'

            Send-GComando $dados 'pausar' '' 0
            Esperar { (Estado).Estado -eq 'Pausado' } 15 'pausado'
            Escrever "$($a.Origem)\pausado.txt" 'p'
            Start-Sleep -Seconds 3
            Afirmar (-not (Existe "$base\Atual\pausado.txt")) 'pausado não copia'
            Send-GComando $dados 'retomar'
            Esperar { (Existe "$base\Atual\pausado.txt") } 30 'retomar confere e copia'

            Send-GComando $dados 'sair'
            Afirmar ($proc.WaitForExit(20000)) 'serviço encerra com o comando sair'
            $log = Get-Content "$dados\logs\*.log" -Raw
            Afirmar ($log -notmatch 'ERRO') "sem erros no registro:`n$(($log -split "`n" | Select-String 'ERRO') -join "`n")"
        } finally { if (-not $proc.HasExited) { $proc.Kill() } }
    }
}

foreach ($r in $script:Ambientes) { try { [IO.Directory]::Delete((ConvertTo-GLongo $r), $true) } catch { } }
Write-Host ''
Write-Host "Aprovados: $($script:Aprovados)   Com falha: $($script:Falhas.Count)" -ForegroundColor $(if ($script:Falhas.Count) { 'Red' } else { 'Green' })
if ($script:Falhas.Count) { exit 1 } else { exit 0 }
