#requires -Version 5.1
# Remove o Guardião de Arquivos deste computador. Os backups no disco de destino NÃO são apagados.
param([switch]$Silencioso)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Import-Module (Join-Path $PSScriptRoot 'Guardiao.psm1') -Force -DisableNameChecking
$Pasta = Split-Path $PSScriptRoot; $Dados = "$Pasta\dados"; $nome = 'Guardião de Arquivos'

if (-not $Silencioso) {
    $r = [Windows.Forms.MessageBox]::Show("Remover o $nome deste computador?`n`nOs backups já feitos no disco de destino NÃO serão apagados — continuam lá, em pastas normais.", $nome, 'YesNo', 'Question')
    if ($r -ne 'Yes') { exit 0 }
}
try { Send-GComando $Dados 'sair' } catch { }
try { $ev = $null; if ([Threading.EventWaitHandle]::TryOpenExisting((Get-GNomeMutex 'GuardiaoSairInterface' $Dados), [ref]$ev)) { [void]$ev.Set() } } catch { }
$fim = (Get-Date).AddSeconds(25)
while ((Test-GServicoAtivo $Dados) -and (Get-Date) -lt $fim) { Start-Sleep -Milliseconds 500 }

foreach ($q in 'Servico', 'Bandeja', 'Atualizacao') { Unregister-ScheduledTask -TaskName (Get-GNomeTarefa $q) -Confirm:$false -ErrorAction SilentlyContinue }
foreach ($lnk in @(([Environment]::GetFolderPath('Programs') + "\$nome.lnk"), ([Environment]::GetFolderPath('Desktop') + "\$nome.lnk"))) { Remove-Item -LiteralPath $lnk -Force -ErrorAction SilentlyContinue }
Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\GuardiaoDeArquivos' -Recurse -Force -ErrorAction SilentlyContinue
Remove-GIdentidadeApp 'Guardiao.Arquivos'

$apagarDados = $Silencioso -eq $false -and [Windows.Forms.MessageBox]::Show("Apagar também as configurações e os registros do $nome?`n`n(Escolha Não se pretende instalar de novo e manter a lista de backups.)", $nome, 'YesNo', 'Question') -eq 'Yes'
# O script não consegue apagar a própria pasta enquanto roda: um cmd apaga logo depois.
$alvo = if ($apagarDados) { $Pasta } else { $PSScriptRoot }
Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList "/c ping 127.0.0.1 -n 4 > nul & rmdir /s /q `"$alvo`"" -WindowStyle Hidden
if (-not $Silencioso) { [void][Windows.Forms.MessageBox]::Show("$nome removido.", $nome, 'OK', 'Information') }
