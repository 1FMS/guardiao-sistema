<#
.SYNOPSIS
  Troca os scripts de backup antigos (%USERPROFILE%\SyncD) pelo Guardião, aproveitando
  o que já está copiado em D:\Backup PC (nada é copiado de novo).

  Por padrão só SIMULA e mostra o que faria. Para fazer de verdade:  .\tools\migrar.ps1 -Executar

  Pré-requisito: Guardião instalado (abrir o Guardiao.exe assinado e aceitar "Instalar").
#>
param(
    [switch]$Executar,
    [string]$Antigo = 'D:\Backup PC',
    [string]$Novo = 'D:\Guardião',
    [string]$Dropbox = "$env:USERPROFILE\Dropbox"
)
$ErrorActionPreference = 'Stop'
$modo = if ($Executar) { 'EXECUTANDO' } else { 'SIMULAÇÃO (nada será alterado)' }
Write-Host "=== Migração para o Guardião — $modo ===" -ForegroundColor Cyan

function Passo([string]$texto, [scriptblock]$acao) {
    Write-Host " • $texto"
    if ($Executar) { & $acao }
}

$exe = Join-Path $env:LOCALAPPDATA 'Programs\Guardiao\Guardiao.exe'
if (-not (Test-Path $exe)) {
    if ($Executar) { throw "Guardião não está instalado ($exe). Abra o Guardiao.exe e aceite instalar antes de migrar." }
    Write-Host " ! Guardião ainda não instalado em $exe (necessário antes de -Executar)" -ForegroundColor Yellow
} elseif ((Get-AuthenticodeSignature $exe).Status -ne 'Valid') {
    Write-Host " ! O Guardiao.exe instalado não tem assinatura válida — o Smart App Control pode bloqueá-lo." -ForegroundColor Yellow
}
if (-not (Test-Path 'D:\')) { throw 'Disco D: não encontrado. Conecte o HD de backup.' }

# 1) Parar os scripts antigos (deixa os arquivos deles em %USERPROFILE%\SyncD, só desativa)
foreach ($t in 'Vigia em tempo real - Backup D', 'Sincronizar Dropbox e Word para D') {
    if (Get-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue) {
        Passo "Parar e desativar a tarefa agendada '$t'" { Stop-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue; Disable-ScheduledTask -TaskName $t | Out-Null }
    }
}
$vigias = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object CommandLine -like '*SyncD\watcher.ps1*'
foreach ($v in $vigias) { Passo "Encerrar o vigia antigo (processo $($v.ProcessId))" { Stop-Process -Id $v.ProcessId -Force } }

# 2) Mover o backup existente para a estrutura do Guardião (mesmo disco = instantâneo)
$perfis = @(
    @{ Nome = 'Dropbox';          De = "$Antigo\Dropbox";     Prefixo = 'Dropbox' },
    @{ Nome = 'Documentos do PC'; De = "$Antigo\Arquivos\C";  Prefixo = 'Arquivos\C' }
)
foreach ($p in $perfis) {
    $para = Join-Path $Novo "$($p.Nome)\Atual"
    if (Test-Path -LiteralPath $p.De) {
        $n = (Get-ChildItem -LiteralPath $p.De -Recurse -File -Force -ErrorAction SilentlyContinue).Count
        if (Test-Path -LiteralPath $para) { throw "Já existe $para — migração já feita? Nada foi alterado." }
        Passo "Mover $($p.De)  →  $para  ($n arquivos)" {
            New-Item -ItemType Directory -Force (Split-Path $para) | Out-Null
            Move-Item -LiteralPath $p.De -Destination $para
        }
    }
    # lixeira antiga: D:\Backup PC\_Lixeira\<dia>\<Prefixo>\... → D:\Guardião\<Nome>\Lixeira\<dia>\...
    if (Test-Path "$Antigo\_Lixeira") {
        foreach ($dia in Get-ChildItem "$Antigo\_Lixeira" -Directory) {
            $origemLix = Join-Path $dia.FullName $p.Prefixo
            if (Test-Path -LiteralPath $origemLix) {
                $destLix = Join-Path $Novo "$($p.Nome)\Lixeira\$($dia.Name)"
                Passo "Mover lixeira de $($dia.Name) ($($p.Nome))  →  $destLix" {
                    New-Item -ItemType Directory -Force (Split-Path $destLix) | Out-Null
                    if (Test-Path -LiteralPath $destLix) { Get-ChildItem -LiteralPath $origemLix -Force | Move-Item -Destination $destLix }
                    else { Move-Item -LiteralPath $origemLix -Destination $destLix }
                }
            }
        }
    }
}

# 3) Configuração dos dois backups no Guardião (importada na próxima vez que ele abrir)
# (Win32_Volume/Get-Volume travam neste PC; mountvol e DriveInfo respondem na hora)
$volume = ((& mountvol.exe D:\ /L) | Out-String).Trim()
$rotulo = ([IO.DriveInfo]::new('D')).VolumeLabel
if ($volume -notmatch '^\\\\\?\\Volume\{') { throw "Não foi possível identificar o volume do disco D: ($volume)" }
function Perfil($nome, $origem, $exts, $excl) {
    [ordered]@{
        Ativo = $true; DestinoPasta = "Guardião\$nome"; DestinoRotulo = $rotulo; DestinoUltimaLetra = 'D:\'
        DestinoVolumeId = $volume; DiasLixeira = 90; DiasVersoes = 90; Exclusoes = @($excl); Extensoes = @($exts)
        Id = [guid]::NewGuid().ToString('N'); IgnorarSomenteNuvem = $false; MaxVersoes = 10; Nome = $nome; Origem = $origem
    }
}
$cfg = [ordered]@{
    IniciarComWindows = $true; IntervaloVarreduraMinutos = 30
    # "Documentos do PC" exclui o Dropbox, que já tem o backup próprio (evita duplicar ~2 mil arquivos)
    Perfis = @( (Perfil 'Dropbox' $Dropbox @() @()), (Perfil 'Documentos do PC' 'C:\' @('.doc', '.docx', '.pdf') @($Dropbox)) )
}
$json = $cfg | ConvertTo-Json -Depth 5
$importar = Join-Path (Split-Path $exe) 'importar.json'
Passo "Criar $importar com os backups 'Dropbox' (todos os arquivos) e 'Documentos do PC' (C:, doc/docx/pdf) → disco $rotulo ($volume)" {
    [IO.File]::WriteAllText($importar, $json, (New-Object Text.UTF8Encoding $false))
}
if (-not $Executar) { Write-Host "`n   Conteúdo que seria gravado:" -ForegroundColor DarkGray; Write-Host $json -ForegroundColor DarkGray }

# 4) Abrir o Guardião (ele importa a configuração e confere tudo sem recopiar)
Passo 'Abrir o Guardião na bandeja (ele confere o backup e passa a vigiar)' { Start-Process $exe -ArgumentList '--bandeja' }

# 5) Limpeza: remove só pastas que ficaram VAZIAS em D:\Backup PC (nenhum arquivo é apagado)
Passo "Remover as pastas vazias que sobraram em $Antigo" {
    if (Test-Path $Antigo) {
        Get-ChildItem $Antigo -Recurse -Directory -Force | Sort-Object { $_.FullName.Length } -Descending |
            Where-Object { -not (Get-ChildItem -LiteralPath $_.FullName -Force) } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
        if (-not (Get-ChildItem $Antigo -Force)) { Remove-Item $Antigo -Force }
        else { Write-Host "   (sobrou conteúdo em $Antigo — confira manualmente)" -ForegroundColor Yellow }
    }
}

Write-Host "`n$(if ($Executar) { 'Migração concluída.' } else { 'Fim da simulação. Para fazer de verdade: .\tools\migrar.ps1 -Executar' })" -ForegroundColor Green
