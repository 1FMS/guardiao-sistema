# Compila e roda os testes numa pasta de caminho curto (o .NET Framework não carrega o adaptador
# de testes se o caminho passar de 260 caracteres). Uso: .\tools\testar.ps1 [-Filtro NomeDoTeste]
param([string]$Filtro = '', [string]$Saida = (Join-Path $env:TEMP 'guardiao-testes'))
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'; $env:DOTNET_NOLOGO = '1'
$dotnet = 'C:\Program Files\dotnet\dotnet.exe'
$proj = Join-Path $PSScriptRoot '..\tests\Guardiao.Tests\Guardiao.Tests.csproj'
& $dotnet build $proj -c Release -o $Saida -v q -nologo | Select-String 'error|êxito|succeeded'
$args2 = @("$Saida\Guardiao.Tests.dll", '--logger', 'console;verbosity=normal')
if ($Filtro) { $args2 += @('--filter', $Filtro) }
& $dotnet test @args2 | Select-String -Pattern 'Aprovado|Com falha|Total|Aprovados|Com falha:|Assert|Esperado|Real|Exception|em Guardiao|at Guardiao|Mensagem' | Select-Object -First 60
