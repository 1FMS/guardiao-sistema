# Guardião de Arquivos — instalação por um comando só. No PowerShell:
#
#   irm https://raw.githubusercontent.com/1FMS/guardiao-sistema/main/instalar-online.ps1 | iex
#
# Baixa a versão publicada mais nova (Releases) do GitHub, ou a branch main se ainda não houver
# nenhuma, e abre o instalador normal (ele pergunta antes de instalar). Não precisa de administrador.

function Install-GuardiaoOnline {
    param([switch]$Silencioso, [string]$Repositorio = '1FMS/guardiao-sistema')
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $temp = Join-Path $env:TEMP ('guardiao-instalacao-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $cab = @{ 'User-Agent' = 'GuardiaoDeArquivos' }
        $versao = ''
        $zipUrl = "https://github.com/$Repositorio/archive/refs/heads/main.zip"
        try {
            $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repositorio/releases/latest" -Headers $cab -TimeoutSec 30 -UseBasicParsing
            $t = "$($rel.tag_name)".TrimStart('v', 'V')
            if ($t -match '^\d+(\.\d+){1,3}$' -and $rel.zipball_url) { $versao = $t; $zipUrl = $rel.zipball_url }
        } catch { }   # nenhuma release publicada ainda: usa a main

        Write-Host "Baixando o Guardião de Arquivos $(if ($versao) { $versao } else { '(main)' })..." -ForegroundColor Cyan
        New-Item -ItemType Directory -Force $temp | Out-Null
        Invoke-WebRequest -Uri $zipUrl -OutFile "$temp\pacote.zip" -Headers $cab -TimeoutSec 300 -UseBasicParsing
        Expand-Archive -LiteralPath "$temp\pacote.zip" -DestinationPath "$temp\pacote" -Force
        $inst = Get-ChildItem -LiteralPath "$temp\pacote" -Recurse -Filter 'instalar.ps1' | Sort-Object { $_.FullName.Length } | Select-Object -First 1
        if (-not $inst -or -not (Test-Path -LiteralPath (Join-Path $inst.DirectoryName 'programa\servico.ps1'))) { throw 'o pacote baixado está incompleto' }

        $argumentos = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($inst.FullName)`"")
        if ($versao) { $argumentos += @('-Versao', $versao) }
        if ($Silencioso) { $argumentos += '-Silencioso' }
        Write-Host 'Abrindo o instalador...' -ForegroundColor Cyan
        # espera só o instalador (com -Wait o PowerShell esperaria também o Guardião que ele abre)
        $p = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $argumentos -PassThru -WindowStyle Hidden
        $p.WaitForExit()
        if ($p.ExitCode -eq 0) { Write-Host 'Pronto. O Guardião fica perto do relógio e no Menu Iniciar.' -ForegroundColor Green }
        else { Write-Host "O instalador terminou com erro ($($p.ExitCode))." -ForegroundColor Red }
    } catch {
        Write-Host "Não foi possível instalar: $($_.Exception.Message)" -ForegroundColor Red
    } finally {
        try { if (Test-Path $temp) { Remove-Item $temp -Recurse -Force } } catch { }
    }
}

Install-GuardiaoOnline
