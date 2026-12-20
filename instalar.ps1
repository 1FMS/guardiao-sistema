#requires -Version 5.1
<#
  Instala (ou atualiza) o Guardião de Arquivos para o usuário atual. Não precisa de administrador.
    • Programa em  %USERPROFILE%\Guardiao\programa     • Configurações e registros em  %USERPROFILE%\Guardiao\dados
    • Inicia com o Windows (Agendador de Tarefas), atalho no Menu Iniciar e na Área de Trabalho,
      e aparece em Configurações > Aplicativos para desinstalar.
  Uso: dois cliques em Instalar.cmd   (ou  .\instalar.ps1 [-Silencioso] [-SemAbrir])
#>
param([switch]$Silencioso, [switch]$SemAbrir, [string]$Pasta = "$env:USERPROFILE\Guardiao", [string]$Versao = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$fonte = Join-Path $PSScriptRoot 'programa'
Import-Module (Join-Path $fonte 'Guardiao.psm1') -Force -DisableNameChecking

$Prog = "$Pasta\programa"; $Dados = "$Pasta\dados"
$nome = 'Guardião de Arquivos'
# A versão vem da tag do GitHub (atualização automática) ou do versao.txt do pacote.
$versao = if ($Versao) { $Versao } else { (Get-Content (Join-Path $fonte 'versao.txt') -TotalCount 1).Trim() }
function Avisar([string]$t, [string]$icone = 'Information') { if (-not $Silencioso) { [void][Windows.Forms.MessageBox]::Show($t, $nome, 'OK', $icone) }; Write-Host $t }

try {
    $atualizando = Test-Path "$Prog\servico.ps1"
    if (-not $Silencioso) {
        $msg = if ($atualizando) { "Atualizar o $nome para a versão $versao?`n`nSeus backups e configurações são mantidos." }
               else { "Instalar o $nome neste computador?`n`n• Abre sozinho junto com o Windows (ícone perto do relógio)`n• Atalho no Menu Iniciar e na Área de Trabalho`n• Pode ser removido em Configurações > Aplicativos`n`nNão precisa de administrador." }
        if ([Windows.Forms.MessageBox]::Show($msg, $nome, 'YesNo', 'Question') -ne 'Yes') { exit 0 }
    }

    # 1) fecha o que estiver rodando (atualização)
    if ($atualizando) {
        try { Send-GComando $Dados 'sair' } catch { }
        try { $ev = $null; if ([Threading.EventWaitHandle]::TryOpenExisting((Get-GNomeMutex 'GuardiaoSairInterface' $Dados), [ref]$ev)) { [void]$ev.Set() } } catch { }
        $fim = (Get-Date).AddSeconds(25)
        while ((Test-GServicoAtivo $Dados) -and (Get-Date) -lt $fim) { Start-Sleep -Milliseconds 500 }
        Start-Sleep -Seconds 2
    }

    # 2) copia o programa
    New-Item -ItemType Directory -Force $Prog, $Dados | Out-Null
    if ((Resolve-Path $fonte).Path.TrimEnd('\') -ne (Resolve-Path $Prog).Path.TrimEnd('\')) {
        Get-ChildItem $fonte -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $Prog -Force }
    }
    [IO.File]::WriteAllText("$Prog\versao.txt", "$versao`r`n", [Text.Encoding]::ASCII)
    Copy-Item (Join-Path $PSScriptRoot 'docs\manual.md') "$Pasta\Manual do Guardião.txt" -Force -ErrorAction SilentlyContinue

    # 3) início automático (Agendador de Tarefas, só para este usuário)
    $usuario = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $principal = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Limited
    $cfgTarefa = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
                   -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    $c = Get-GComandoOculto "$Prog\servico.ps1" "-Dados `"$Dados`""
    $gatilho = New-ScheduledTaskTrigger -AtLogOn -User $usuario
    Register-ScheduledTask -TaskName (Get-GNomeTarefa 'Servico') -Description 'Guardião de Arquivos: backup em tempo real (sem janela).' `
        -Action (New-ScheduledTaskAction -Execute $c.Exe -Argument $c.Args) -Trigger $gatilho -Principal $principal -Settings $cfgTarefa -Force | Out-Null
    $c = Get-GComandoOculto "$Prog\guardiao.ps1" "-Dados `"$Dados`" -Bandeja"
    $gatilho = New-ScheduledTaskTrigger -AtLogOn -User $usuario; $gatilho.Delay = 'PT15S'
    $cfgBandeja = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName (Get-GNomeTarefa 'Bandeja') -Description 'Guardião de Arquivos: ícone perto do relógio.' `
        -Action (New-ScheduledTaskAction -Execute $c.Exe -Argument $c.Args) -Trigger $gatilho -Principal $principal -Settings $cfgBandeja -Force | Out-Null
    # atualização automática: ao entrar no Windows (depois de 3 min) e a cada 6 horas
    $c = Get-GComandoOculto "$Prog\atualizar.ps1" "-Dados `"$Dados`""
    $gLogon = New-ScheduledTaskTrigger -AtLogOn -User $usuario; $gLogon.Delay = 'PT3M'
    $gPeriodico = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30) -RepetitionInterval (New-TimeSpan -Hours 6)
    $cfgAtual = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -RunOnlyIfNetworkAvailable `
                  -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName (Get-GNomeTarefa 'Atualizacao') -Description 'Guardião de Arquivos: procura versão nova no GitHub e atualiza.' `
        -Action (New-ScheduledTaskAction -Execute $c.Exe -Argument $c.Args) -Trigger @($gLogon, $gPeriodico) -Principal $principal -Settings $cfgAtual -Force | Out-Null
    $cfg = Read-GConfig "$Dados\config.json"
    if (-not $cfg.IniciarComWindows) { foreach ($q in 'Servico', 'Bandeja') { Disable-ScheduledTask -TaskName (Get-GNomeTarefa $q) | Out-Null } }

    # 4) atalhos
    $abrir = Get-GComandoOculto "$Prog\guardiao.ps1" "-Dados `"$Dados`""
    $shell = New-Object -ComObject WScript.Shell
    foreach ($lnk in @(([Environment]::GetFolderPath('Programs') + "\$nome.lnk"), ([Environment]::GetFolderPath('Desktop') + "\$nome.lnk"))) {
        $s = $shell.CreateShortcut($lnk)
        $s.TargetPath = $abrir.Exe; $s.Arguments = $abrir.Args; $s.WorkingDirectory = $Prog
        $s.IconLocation = "$Prog\guardiao.ico,0"; $s.Description = 'Backup sincronizado em tempo real'; $s.WindowStyle = 7
        $s.Save()
    }

    # 5) Configurações > Aplicativos (desinstalar)
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\GuardiaoDeArquivos'
    New-Item -Path $k -Force | Out-Null
    $tamanho = [int]((Get-ChildItem $Prog -File | Measure-Object Length -Sum).Sum / 1KB)
    $valores = @{ DisplayName = $nome; DisplayVersion = $versao; Publisher = $nome; DisplayIcon = "$Prog\guardiao.ico"; InstallLocation = $Pasta
                  UninstallString = "`"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Prog\desinstalar.ps1`"" }
    foreach ($n in $valores.Keys) { New-ItemProperty -Path $k -Name $n -Value $valores[$n] -PropertyType String -Force | Out-Null }
    foreach ($n in 'NoModify', 'NoRepair') { New-ItemProperty -Path $k -Name $n -Value 1 -PropertyType DWord -Force | Out-Null }
    New-ItemProperty -Path $k -Name EstimatedSize -Value $tamanho -PropertyType DWord -Force | Out-Null

    # 6) inicia
    Start-GServico $Prog $Dados
    if (-not $SemAbrir) { $a = if ($Silencioso) { "$($abrir.Args) -Bandeja" } else { $abrir.Args }; Start-Process -FilePath $abrir.Exe -ArgumentList $a }
    Write-Host "$nome $versao instalado em $Pasta" -ForegroundColor Green
    if ($atualizando) { Avisar "$nome atualizado para a versão $versao." }
} catch {
    $erro = $_.Exception.Message
    if ($atualizando) {
        # atualização falhou no meio: registra e religa o backup com o que estiver instalado
        try { Write-GLog "$Dados\logs" "Atualização: a instalação da versão $versao falhou — $erro" } catch { }
        try { Start-GServico $Prog $Dados } catch { }
        if ($Silencioso -and -not $SemAbrir) { try { $abrir = Get-GComandoOculto "$Prog\guardiao.ps1" "-Dados `"$Dados`" -Bandeja"; Start-Process -FilePath $abrir.Exe -ArgumentList $abrir.Args } catch { } }
    }
    Avisar "Não foi possível instalar: $erro" 'Error'
    exit 1
}
