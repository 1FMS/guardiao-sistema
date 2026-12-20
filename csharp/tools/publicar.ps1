<#
.SYNOPSIS
  Gera a versão para distribuir do Guardião: dist\Guardiao.exe (assinado, se houver certificado) + ZIP.

.EXEMPLOS
  # Sem assinatura (só para testes; o Smart App Control do Windows 11 vai bloquear):
  .\tools\publicar.ps1

  # Com certificado instalado no Windows (Certificados do usuário > Pessoal), pela impressão digital:
  .\tools\publicar.ps1 -Certificado 0123456789ABCDEF0123456789ABCDEF01234567

  # Com arquivo .pfx (a senha é pedida na hora, nunca fica gravada):
  .\tools\publicar.ps1 -Pfx C:\certificados\meu-certificado.pfx
#>
param(
    [string]$Certificado = '',
    [string]$Pfx = '',
    [string]$CarimboDeTempo = 'http://timestamp.digicert.com'
)
$ErrorActionPreference = 'Stop'
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'; $env:DOTNET_NOLOGO = '1'
$raiz = Resolve-Path (Join-Path $PSScriptRoot '..')
$dist = Join-Path $raiz 'dist'
$dotnet = 'C:\Program Files\dotnet\dotnet.exe'

Write-Host '1/4 Rodando os testes...' -ForegroundColor Cyan
$saidaTestes = & (Join-Path $PSScriptRoot 'testar.ps1') | Out-String
if ($saidaTestes -notmatch 'Aprovados:\s*\d+' -or $saidaTestes -match 'Com falha:\s*[1-9]') { Write-Host $saidaTestes; throw 'Testes falharam — publicação cancelada.' }
Write-Host ($saidaTestes -split "`n" | Select-String 'Total de testes|Aprovados') -Separator "`n"

Write-Host '2/4 Compilando...' -ForegroundColor Cyan
Remove-Item $dist -Recurse -Force -ErrorAction SilentlyContinue
$obj = Join-Path $env:TEMP 'guardiao-publicar'
& $dotnet build (Join-Path $raiz 'src\Guardiao.App\Guardiao.App.csproj') -c Release -o $obj -v q -nologo | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Falha na compilação.' }
New-Item -ItemType Directory -Force $dist | Out-Null
Copy-Item (Join-Path $obj 'Guardiao.exe') $dist
$exe = Join-Path $dist 'Guardiao.exe'

Write-Host '3/4 Assinatura digital...' -ForegroundColor Cyan
$cert = $null
if ($Certificado) { $cert = Get-ChildItem Cert:\CurrentUser\My, Cert:\LocalMachine\My | Where-Object Thumbprint -eq $Certificado | Select-Object -First 1 }
elseif ($Pfx) { $cert = Get-PfxCertificate -FilePath $Pfx }
if ($cert) {
    $r = Set-AuthenticodeSignature -FilePath $exe -Certificate $cert -HashAlgorithm SHA256 -TimestampServer $CarimboDeTempo
    if ($r.Status -ne 'Valid') { throw "Assinatura falhou: $($r.Status) $($r.StatusMessage)" }
    Write-Host "   Assinado por: $($cert.Subject)" -ForegroundColor Green
} else {
    Write-Host '   SEM ASSINATURA: o Smart App Control do Windows 11 vai bloquear este .exe em outros PCs.' -ForegroundColor Yellow
}

Write-Host '4/4 Empacotando...' -ForegroundColor Cyan
$versao = (Get-Item $exe).VersionInfo.ProductVersion
Copy-Item (Join-Path $raiz 'docs\manual.md') (Join-Path $dist 'LEIA-ME.txt')
$zip = Join-Path $dist "Guardiao-$versao.zip"
Compress-Archive -Path $exe, (Join-Path $dist 'LEIA-ME.txt') -DestinationPath $zip -Force
Get-ChildItem $dist | Select-Object Name, @{n='Tamanho';e={'{0:N0} KB' -f ($_.Length/1KB)}} | Format-Table -AutoSize
$assin = Get-AuthenticodeSignature $exe
Write-Host "Assinatura do Guardiao.exe: $($assin.Status)"
