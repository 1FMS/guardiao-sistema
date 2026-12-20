#requires -Version 5.1
<#
  Guardião de Arquivos — atualização automática.
  Procura no GitHub (repositório em repositorio.txt) a versão publicada (release) mais nova, pela tag (ex.: v1.2.0).
  Rascunhos e pré-lançamentos são ignorados.
  Se for mais nova que a instalada, baixa, confere o pacote e roda o instalador sem perguntar
  (ele fecha o Guardião, troca os arquivos e abre de novo; backups e configurações ficam como estão).
  Roda pela tarefa agendada "Guardião de Arquivos - Atualização" (ao entrar no Windows e a cada 6 horas).

  -Forcar     procura mesmo se a atualização automática estiver desligada (botão "Procurar atualização agora")
  -Zip/-Versao  instala a partir de um pacote local (testes)
#>
param(
    [string]$Dados = (Join-Path (Split-Path $PSScriptRoot) 'dados'),
    [switch]$Forcar,
    [string]$Zip = '',
    [string]$Versao = ''
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Guardiao.psm1') -Force -DisableNameChecking
$Dados = $Dados.TrimEnd('\')
$Logs = "$Dados\logs"
$ArqEstado = "$Dados\atualizacao.json"

$mutex = New-Object Threading.Mutex($false, (Get-GNomeMutex 'GuardiaoAtualizacao' $Dados))
try { if (-not $mutex.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }

function Save-Resultado([string]$resultado, [string]$remota = '') {
    $e = [ordered]@{ Verificado = (Get-Date).ToString('o'); Local = (Get-GVersaoLocal $PSScriptRoot); Remota = $remota; Resultado = $resultado; Manual = [bool]$Forcar }
    try { Save-GTextoAtomico $ArqEstado (ConvertTo-Json -InputObject $e) } catch { }
}

$cfg = Read-GConfig "$Dados\config.json"
if (-not $cfg.AtualizarAutomaticamente -and -not $Forcar -and -not $Zip) { exit 0 }

# apaga pacotes de atualizações anteriores
Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'guardiao-atualizacao-*' -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } | ForEach-Object { try { Remove-Item -LiteralPath $_.FullName -Recurse -Force } catch { } }

$local = ConvertTo-GVersao (Get-GVersaoLocal $PSScriptRoot)
if (-not $local) { $local = [version]'0.0.0' }
$temp = Join-Path $env:TEMP ('guardiao-atualizacao-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
try {
    if (-not $Zip) {
        $repo = (Get-Content -LiteralPath "$PSScriptRoot\repositorio.txt" -TotalCount 1).Trim()
        if ($repo -notmatch '^[\w.-]+/[\w.-]+$') { throw "repositorio.txt inválido: '$repo'" }
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $cab = @{ 'User-Agent' = 'GuardiaoDeArquivos'; 'Accept' = 'application/vnd.github+json' }
        $releases = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers $cab -TimeoutSec 30 -UseBasicParsing
        $nova = Select-GVersaoMaisNova $releases
        if (-not $nova) { Save-Resultado 'SemVersoes'; exit 0 }
        if ($nova.Versao -le $local) { Save-Resultado 'EmDia' "$($nova.Versao)"; exit 0 }
        Write-GLog $Logs "Atualização: versão $($nova.Versao) disponível (instalada: $local) — baixando"
        New-Item -ItemType Directory -Force $temp | Out-Null
        $Zip = "$temp\pacote.zip"
        Invoke-WebRequest -Uri $nova.Zip -OutFile $Zip -Headers $cab -TimeoutSec 300 -UseBasicParsing
        $Versao = "$($nova.Versao)"
    }
    if (-not (ConvertTo-GVersao $Versao)) { throw "versão inválida: '$Versao'" }

    # confere o pacote antes de instalar
    New-Item -ItemType Directory -Force $temp | Out-Null
    $pasta = "$temp\pacote"
    Expand-Archive -LiteralPath $Zip -DestinationPath $pasta -Force
    $inst = Get-ChildItem -LiteralPath $pasta -Recurse -Filter 'instalar.ps1' | Sort-Object { $_.FullName.Length } | Select-Object -First 1
    if (-not $inst) { throw 'o pacote não tem instalar.ps1' }
    $raiz = $inst.DirectoryName
    foreach ($f in 'servico.ps1', 'guardiao.ps1', 'Guardiao.psm1', 'Busca.psm1', 'atualizar.ps1') {
        if (-not (Test-Path -LiteralPath "$raiz\programa\$f")) { throw "o pacote está incompleto (falta programa\$f)" }
    }
    foreach ($f in Get-ChildItem -LiteralPath $raiz -Recurse -Filter '*.ps*1') {
        $erros = $null; [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$erros)
        if (@($erros).Count) { throw "o pacote tem erro de sintaxe em $($f.Name) — atualização cancelada" }
    }

    # o instalador fecha o Guardião (inclusive este serviço), troca os arquivos e abre de novo
    Save-Resultado 'Instalando' $Versao
    Write-GLog $Logs "Atualização: instalando a versão $Versao"
    $argumentos = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$($inst.FullName)`" -Silencioso -Versao $Versao -Pasta `"$(Split-Path $PSScriptRoot)`""
    Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $argumentos -WindowStyle Hidden
} catch {
    $msg = (Get-GErroBase $_).Message
    Write-GLog $Logs "Atualização: não foi possível atualizar agora — $msg"
    Save-Resultado "Erro: $msg"
    try { if (Test-Path $temp) { Remove-Item $temp -Recurse -Force } } catch { }
    exit 1
}
