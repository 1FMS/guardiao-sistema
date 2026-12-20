#requires -Version 5.1
<#
  Troca os scripts de backup antigos (SyncD: vigia + varredura com robocopy) pelo Guardião,
  aproveitando o que já foi copiado em <disco>\Backup PC — nada é copiado de novo, só movido no mesmo disco.

  Por padrão só SIMULA e mostra o que faria.   Para fazer de verdade:  .\migrar-scripts-antigos.ps1 -Executar
  Pré-requisito: Guardião instalado (Instalar.cmd).
#>
param(
    [switch]$Executar,
    [string]$Disco = 'D:',
    [string]$Dropbox = "$env:USERPROFILE\Dropbox",
    [string]$Guardiao = "$env:USERPROFILE\Guardiao"
)
$ErrorActionPreference = 'Stop'
Import-Module "$Guardiao\programa\Guardiao.psm1" -Force -DisableNameChecking
$Antigo = "$Disco\Backup PC"; $Novo = "$Disco\Guardião"; $Dados = "$Guardiao\dados"
Write-Host "=== Migração para o Guardião — $(if ($Executar) { 'EXECUTANDO' } else { 'SIMULAÇÃO (nada será alterado)' }) ===" -ForegroundColor Cyan
function Passo([string]$texto, [scriptblock]$acao) { Write-Host " • $texto"; if ($Executar) { & $acao } }

if (-not (Test-Path "$Disco\")) { throw "Disco $Disco não encontrado. Conecte o HD de backup." }
$volume = Get-GVolumeId $Disco
$rotulo = (New-Object IO.DriveInfo $Disco.Substring(0, 1)).VolumeLabel
if (-not $volume) { throw "Não foi possível identificar o volume do disco $Disco" }

# 1) desliga os scripts antigos (os arquivos deles ficam onde estão)
foreach ($t in 'Vigia em tempo real - Backup D', 'Sincronizar Dropbox e Word para D') {
    $tarefa = Get-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue
    if ($tarefa -and $tarefa.State -ne 'Disabled') { Passo "Desativar a tarefa agendada antiga '$t'" { Disable-ScheduledTask -TaskName $t | Out-Null } }
}
$antigos = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'SyncD\\(watcher|sync)\.ps1' })
foreach ($v in $antigos) {
    if ($v.CommandLine -match 'sync\.ps1') {
        Passo "Esperar a varredura antiga em andamento terminar (processo $($v.ProcessId))" { Wait-Process -Id $v.ProcessId -Timeout 600 -ErrorAction SilentlyContinue }
    } else { Passo "Encerrar o vigia antigo (processo $($v.ProcessId))" { Stop-Process -Id $v.ProcessId -Force } }
}

# 2) move o backup existente para a estrutura do Guardião (mesmo disco = instantâneo)
$perfis = @(
    @{ Nome = 'Dropbox'; De = "$Antigo\Dropbox"; Prefixo = 'Dropbox'; Origem = $Dropbox; Ext = @(); Excl = @() },
    @{ Nome = 'Documentos do PC'; De = "$Antigo\Arquivos\C"; Prefixo = 'Arquivos\C'; Origem = 'C:\'; Ext = @('.doc', '.docx', '.pdf'); Excl = @($Dropbox) }
)
foreach ($p in $perfis) {
    $para = "$Novo\$($p.Nome)\Atual"
    if (Test-Path -LiteralPath $p.De) {
        if (Test-Path -LiteralPath $para) { throw "Já existe $para — a migração já foi feita? Nada foi alterado a partir daqui." }
        $n = @(Get-ChildItem -LiteralPath $p.De -Recurse -File -Force -ErrorAction SilentlyContinue).Count
        Passo "Mover $($p.De)  →  $para  ($n arquivos)" {
            New-Item -ItemType Directory -Force (Split-Path $para) | Out-Null
            Move-Item -LiteralPath $p.De -Destination $para
            (Get-Item -LiteralPath $para -Force).Attributes = 'Directory'   # tira oculto/sistema herdado da raiz do C:
        }
    }
    if (Test-Path -LiteralPath "$Antigo\_Lixeira") {
        foreach ($dia in Get-ChildItem -LiteralPath "$Antigo\_Lixeira" -Directory) {
            $de = Join-Path $dia.FullName $p.Prefixo
            if (Test-Path -LiteralPath $de) {
                $destLix = "$Novo\$($p.Nome)\Lixeira\$($dia.Name)"
                Passo "Mover lixeira de $($dia.Name) ($($p.Nome))  →  $destLix" {
                    New-Item -ItemType Directory -Force $destLix | Out-Null
                    Get-ChildItem -LiteralPath $de -Force | ForEach-Object { Move-Item -LiteralPath $_.FullName -Destination (Get-GCaminhoLivre (Join-Path $destLix $_.Name)) }
                }
            }
        }
    }
}

# 3) cria os dois backups no Guardião (mantém os que já existirem)
$cfg = Read-GConfig "$Dados\config.json"
foreach ($p in $perfis) {
    if (@($cfg.Perfis | Where-Object { $_.Nome -eq $p.Nome }).Count) { Write-Host " • Backup '$($p.Nome)' já existe no Guardião — mantido"; continue }
    $n = New-GPerfil
    $n.Nome = $p.Nome; $n.Origem = $p.Origem; $n.Extensoes = $p.Ext; $n.Exclusoes = $p.Excl
    $n.DestinoVolumeId = $volume; $n.DestinoRotulo = $rotulo; $n.DestinoUltimaLetra = "$Disco\"; $n.DestinoPasta = "Guardião\$($p.Nome)"
    $cfg.Perfis = @($cfg.Perfis) + $n
    Passo "Criar o backup '$($p.Nome)': $($p.Origem) → $Disco\Guardião\$($p.Nome)  ($(if ($p.Ext.Count) { $p.Ext -join ' ' } else { 'todos os arquivos' }))" { }
}
Passo "Gravar a configuração em $Dados\config.json (o Guardião passa a usar em segundos)" { Save-GConfig $cfg "$Dados\config.json"; Send-GComando $Dados 'recarregar' }

# 4) limpa só pastas que ficaram VAZIAS em <disco>\Backup PC (nenhum arquivo é apagado)
Passo "Remover as pastas vazias que sobraram em $Antigo" {
    if (Test-Path -LiteralPath $Antigo) {
        Get-ChildItem -LiteralPath $Antigo -Recurse -Directory -Force | Sort-Object { $_.FullName.Length } -Descending |
            Where-Object { -not (Get-ChildItem -LiteralPath $_.FullName -Force) } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
        if (-not (Get-ChildItem -LiteralPath $Antigo -Force)) { Remove-Item -LiteralPath $Antigo -Force }
        else { Write-Host "   (sobrou conteúdo em $Antigo — confira manualmente)" -ForegroundColor Yellow }
    }
}
Write-Host "`n$(if ($Executar) { 'Migração concluída.' } else { 'Fim da simulação. Para fazer de verdade: -Executar' })" -ForegroundColor Green
