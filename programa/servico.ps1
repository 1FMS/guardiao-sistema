#requires -Version 5.1
<#
  Guardião de Arquivos — serviço em segundo plano (sem janela).
  • Vigia as pastas em tempo real e repete no backup: criar, salvar, renomear, mover, apagar.
  • Confere o disco de backup a cada 3 s (reconhece pela identidade do volume, não pela letra).
  • Faz uma conferência completa ao ligar, ao reconectar o disco e a cada N minutos.
  • Conversa com a interface por arquivos em <dados>: estado.json (saída) e comandos\*.json (entrada).
#>
param(
    [string]$Dados = (Join-Path (Split-Path $PSScriptRoot) 'dados'),
    [double]$EsperaCopia = 4,
    [double]$EsperaApagar = 15,
    [double]$EsperaNovaTentativa = 30,
    [int]$MaxTentativas = 20,
    [double]$IntervaloMinutos = 0      # 0 = usa o da configuração
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Guardiao.psm1') -Force -DisableNameChecking

$Dados = $Dados.TrimEnd('\')
[IO.Directory]::CreateDirectory($Dados) | Out-Null
$Logs = "$Dados\logs"
$ArqConfig = "$Dados\config.json"
$ArqPausa = "$Dados\pausa.json"
$ArqDiscosVistos = "$Dados\discos-vistos.json"

$mutex = New-Object Threading.Mutex($false, (Get-GNomeMutex 'GuardiaoServico' $Dados))
try { if (-not $mutex.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }
try { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' } catch { }

Write-GLog $Logs "Serviço iniciado (processo $PID)"
Clear-GLogsAntigos $Logs

$Perfis = [ordered]@{}           # Id → controle
$ConfigEm = [datetime]::MinValue
$Config = $null
$PausadoAte = $null
$Sair = $false

# Quando cada disco de backup esteve conectado pela última vez (para avisar de disco esquecido).
$DiscosVistos = @{}
$DiscosVistosEm = @{}   # Id → quando foi gravado (no máximo a cada 10 min por perfil)
try { $o = [IO.File]::ReadAllText($ArqDiscosVistos) | ConvertFrom-Json; foreach ($pr in $o.PSObject.Properties) { $DiscosVistos[$pr.Name] = "$($pr.Value)" } } catch { }

function Set-DiscoVisto([string]$id, [bool]$forcar = $false) {
    $agora = Get-Date
    $ult = $script:DiscosVistosEm[$id]
    if (-not $forcar -and $ult -and ($agora - $ult).TotalMinutes -lt 10) { return }
    $script:DiscosVistos[$id] = $agora.ToString('o'); $script:DiscosVistosEm[$id] = $agora
    try { Save-GTextoAtomico $ArqDiscosVistos (ConvertTo-Json -InputObject $script:DiscosVistos) } catch { }
}

if ([IO.File]::Exists($ArqPausa)) {
    try { $PausadoAte = [datetime]::Parse((Get-Content -LiteralPath $ArqPausa -Raw | ConvertFrom-Json).Ate) } catch { }
}

function New-Controle($perfil) {
    @{ Perfil = $perfil; Json = (ConvertTo-Json -InputObject $perfil -Compress -Depth 4); Ctx = $null; Base = $null
       Estado = 'Parado'; Detalhe = ''; Vigias = @(); Fontes = @(); Pendentes = @{}; Varredura = $null
       PedirVarredura = $false; ProximaVarredura = [datetime]::MaxValue; UltimaVarredura = $null; UltimoResultado = $null
       UltimaLimpeza = [datetime]::MinValue; UltimaCopia = $null }
}

# ───────── vigias (FileSystemWatcher) ─────────

function Start-Vigias($c) {
    $origem = $c.Ctx.Origem + '\'
    $raizes = @()
    if ($c.Ctx.Origem -match '^[A-Za-z]:$') {
        # disco inteiro: a raiz sem subpastas + cada pasta de 1º nível que não é do sistema
        $raizes += , @($origem, $false)
        foreach ($d in [IO.Directory]::GetDirectories($origem)) {
            $n = [IO.Path]::GetFileName($d)
            $at = [int](New-Object IO.DirectoryInfo $d).Attributes
            if (($at -band 0x400) -and ($at -band 0x6)) { continue }
            try { [void][IO.Directory]::EnumerateFileSystemEntries($d).GetEnumerator().MoveNext() } catch { continue }   # pasta protegida do sistema
            if ((Test-GPasta $c.Ctx.Filtro $n) -and -not (Test-GCaminhoExcluido $c.Ctx.Filtro $n)) { $raizes += , @($d, $true) }
        }
    } else { $raizes += , @($origem, $true) }
    $i = 0
    foreach ($r in $raizes) {
        try {
            $w = New-Object IO.FileSystemWatcher
            $w.Path = $r[0]; $w.IncludeSubdirectories = $r[1]; $w.InternalBufferSize = 65536
            $w.NotifyFilter = [IO.NotifyFilters]'FileName, DirectoryName, LastWrite, Size'
            foreach ($ev in 'Created', 'Changed', 'Deleted', 'Renamed', 'Error') {
                $id = "G|$($c.Perfil.Id)|$i|$ev"
                Register-ObjectEvent -InputObject $w -EventName $ev -SourceIdentifier $id -MessageData $c.Perfil.Id | Out-Null
                $c.Fontes += $id
            }
            $w.EnableRaisingEvents = $true
            $c.Vigias += $w; $i++
        } catch { Write-GCtxLog $c.Ctx "Não foi possível vigiar $($r[0]): $((Get-GErroBase $_).Message)" }
    }
}

function Stop-Vigias($c) {
    foreach ($w in $c.Vigias) { try { $w.EnableRaisingEvents = $false; $w.Dispose() } catch { } }
    foreach ($id in $c.Fontes) { try { Unregister-Event -SourceIdentifier $id -ErrorAction SilentlyContinue } catch { } }
    Get-Event | Where-Object { $_.MessageData -eq $c.Perfil.Id } | Remove-Event -ErrorAction SilentlyContinue
    $c.Vigias = @(); $c.Fontes = @(); $c.Pendentes = @{}
}

function Stop-Varredura($c, [int]$espera = 0) {
    $v = $c.Varredura
    if (-not $v) { return }
    $v.Estado.Cancelar = $true
    if ($espera -gt 0) { [void]$v.H.AsyncWaitHandle.WaitOne($espera) }
    if ($v.H.IsCompleted) { try { $v.PS.Dispose() } catch { } }
    $c.Varredura = $null
}

function Stop-Perfil($c, [string]$estado, [string]$detalhe) {
    if ($c.Vigias.Count) { Stop-Vigias $c }
    Stop-Varredura $c
    $c.Ctx = $null; $c.Base = $null
    $c.Estado = $estado; $c.Detalhe = $detalhe
}

function Add-Pendente($c, [string]$rel, [string]$tipo, [double]$espera, [int]$tent = 0) {
    $c.Pendentes[$rel.ToLowerInvariant()] = @{ Rel = $rel; Tipo = $tipo; Quando = (Get-Date).AddSeconds($espera); Tent = $tent }
}

function Add-PendentesDaPasta($c, [string]$relPasta) {
    $f = $c.Ctx.Filtro
    if (-not (Test-GCaminhoPasta $f $relPasta)) { return }
    $raiz = Get-GCaminhoOrigem $c.Ctx $relPasta
    try {
        foreach ($arq in [IO.Directory]::EnumerateFiles($raiz, '*', 'AllDirectories')) {
            $rel = Get-GRelativo $c.Ctx.Origem $arq
            if ($rel -and (Test-GArquivo $f $rel)) { Add-Pendente $c $rel 'copiar' $EsperaCopia }
        }
    } catch { }
}

function Receive-Evento($ev) {
    $c = $Perfis[$ev.MessageData]
    if (-not $c -or -not $c.Ctx) { return }
    $a = $ev.SourceEventArgs
    if ($a -is [IO.ErrorEventArgs]) {
        Write-GCtxLog $c.Ctx 'Muitas alterações de uma vez: o vigia perdeu algumas — uma conferência completa vai cobrir.'
        $c.PedirVarredura = $true
        return
    }
    $ctx = $c.Ctx; $f = $ctx.Filtro
    $rel = Get-GRelativo $ctx.Origem $a.FullPath
    if (-not $rel) { return }
    switch ("$($a.ChangeType)") {
        { $_ -in 'Created', 'Changed' } {
            if ([IO.Directory]::Exists($a.FullPath)) { if ($_ -eq 'Created') { Add-PendentesDaPasta $c $rel } }
            elseif (Test-GArquivo $f $rel) { Add-Pendente $c $rel 'copiar' $EsperaCopia }
        }
        'Deleted' { if (Test-GNoBackup $ctx $rel) { Add-Pendente $c $rel 'apagar' $EsperaApagar } }
        'Renamed' {
            $velho = Get-GRelativo $ctx.Origem $a.OldFullPath
            if (-not $velho) { Add-PendentesDaPasta $c $rel; return }
            if ([IO.Directory]::Exists($a.FullPath)) {
                $vIn = Test-GCaminhoPasta $f $velho; $nIn = Test-GCaminhoPasta $f $rel
                if ($vIn -and $nIn) { [void](Rename-GItem $ctx $velho $rel); Add-PendentesDaPasta $c $rel }
                elseif ($vIn) { Add-Pendente $c $velho 'apagar' $EsperaApagar }
                elseif ($nIn) { Add-PendentesDaPasta $c $rel }
            } else {
                $vIn = Test-GArquivo $f $velho; $nIn = Test-GArquivo $f $rel
                if ($vIn -and $nIn) {
                    $c.Pendentes.Remove($velho.ToLowerInvariant())
                    [void](Rename-GItem $ctx $velho $rel)
                    Add-Pendente $c $rel 'copiar' $EsperaCopia
                }
                elseif ($vIn -and (Test-GNoBackup $ctx $velho)) { Add-Pendente $c $velho 'apagar' $EsperaApagar }   # ex.: Word salvando (doc → ~WRL.tmp)
                elseif ($nIn) { Add-Pendente $c $rel 'copiar' $EsperaCopia }      # ex.: Word salvando (~WRD.tmp → doc)
            }
        }
    }
}

$PorQuando = [Comparison[object]] { param($x, $y) $x.Quando.CompareTo($y.Quando) }
function Invoke-Pendentes($c) {
    if (-not $c.Ctx -or $c.Pendentes.Count -eq 0) { return }
    $agora = Get-Date
    $prontos = New-Object System.Collections.Generic.List[object]
    foreach ($p in $c.Pendentes.Values) { if ($p.Quando -le $agora) { $prontos.Add($p) } }
    if ($prontos.Count -eq 0) { return }
    $prontos.Sort($PorQuando)
    foreach ($p in $prontos) {
        $c.Pendentes.Remove($p.Rel.ToLowerInvariant())
        if ($p.Tipo -eq 'apagar') {
            $o = Get-GCaminhoOrigem $c.Ctx $p.Rel
            if (-not ([IO.File]::Exists($o) -or [IO.Directory]::Exists($o)) -and (Test-GNoBackup $c.Ctx $p.Rel)) { [void](Remove-GItem $c.Ctx $p.Rel) }
            continue
        }
        $r = Copy-GArquivo $c.Ctx $p.Rel
        if ($r -eq 'Copiado') { $c.UltimaCopia = Get-Date }
        if ($r -in 'Bloqueado', 'Nuvem', 'Erro', 'SemEspaco') {
            if ($r -eq 'SemEspaco') { $c.Estado = 'Erro'; $c.Detalhe = 'Disco de backup cheio' }
            if ($p.Tent + 1 -lt $MaxTentativas) { Add-Pendente $c $p.Rel 'copiar' $EsperaNovaTentativa ($p.Tent + 1) }
            else { Write-GCtxLog $c.Ctx "Desisti por agora de $($p.Rel) ($r) — a próxima conferência tenta de novo." }
        }
        if (((Get-Date) - $agora).TotalSeconds -gt 2) { break }   # não segura o laço: o resto vai na próxima volta
    }
}

# ───────── conferência completa (em segundo plano, numa thread separada) ─────────

function Start-Varredura($c) {
    $estado = [hashtable]::Synchronized(@{ Cancelar = $false; Progresso = 'iniciando…'; Resultado = $null; Erro = $null })
    $limpar = $c.UltimaLimpeza -ne (Get-Date).Date     # prazos e pastas vazias: uma vez por dia
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($modulo, $perfilJson, $base, $logs, $estado, $limpar)
        try {
            [Threading.Thread]::CurrentThread.Priority = 'Lowest'
            Import-Module $modulo -DisableNameChecking
            $perfil = ConvertTo-GPerfil ($perfilJson | ConvertFrom-Json)
            $ctx = New-GContexto $perfil $base $logs
            $estado.Resultado = Invoke-GVarredura $ctx $estado $limpar
        } catch { $estado.Erro = "$($_.Exception.Message)" }
    }).AddArgument((Join-Path $PSScriptRoot 'Guardiao.psm1')).AddArgument($c.Json).AddArgument($c.Base).AddArgument($Logs).AddArgument($estado).AddArgument($limpar)
    $c.Varredura = @{ PS = $ps; H = $ps.BeginInvoke(); Estado = $estado; Inicio = Get-Date; Limpar = $limpar }
    $c.PedirVarredura = $false
}

function Complete-Varredura($c) {
    $v = $c.Varredura
    if (-not $v -or -not $v.H.IsCompleted) { return }
    try { $v.PS.EndInvoke($v.H) | Out-Null } catch { }
    $v.PS.Dispose()
    $c.Varredura = $null
    $c.UltimaVarredura = Get-Date
    $c.ProximaVarredura = (Get-Date).AddMinutes($(if ($IntervaloMinutos -gt 0) { $IntervaloMinutos } else { [math]::Max(5, $Config.IntervaloVarreduraMinutos) }))
    $r = $v.Estado.Resultado
    $c.UltimoResultado = $r
    if ($v.Estado.Erro) { $c.Estado = 'Erro'; $c.Detalhe = "Falha na conferência: $($v.Estado.Erro)"; Write-GCtxLog $c.Ctx $c.Detalhe; return }
    if ($v.Limpar -and $r -and -not $r.Aviso) { $c.UltimaLimpeza = (Get-Date).Date }
    if ($r -and $r.Copiados) { $c.UltimaCopia = Get-Date }
    if ($r -and $r.Falhas -and $c.Ctx) {   # arquivos abertos/na nuvem: tenta de novo daqui a pouco
        foreach ($rel in $r.Falhas) { Add-Pendente $c $rel 'copiar' $EsperaNovaTentativa 1 }
    }
}

# ───────── disco / origem / pausa ─────────

function Test-CopiaNova($c) {
    foreach ($p in $c.Pendentes.Values) { if ($p.Tent -eq 0 -and $p.Tipo -eq 'copiar') { return $true } }
    $false
}

function Update-Perfil($c) {
    $p = $c.Perfil
    if (-not $p.Ativo) { if ($c.Estado -ne 'Parado') { Stop-Perfil $c 'Parado' 'Desativado' }; return }
    if ($PausadoAte -and (Get-Date) -lt $PausadoAte) {
        if ($c.Estado -ne 'Pausado') { Stop-Perfil $c 'Pausado' '' }
        $c.Detalhe = if ($PausadoAte -eq [datetime]::MaxValue) { 'Pausado até você retomar' } else { 'Pausado até ' + $PausadoAte.ToString('HH:mm') }
        return
    }
    $base = Resolve-GBase $p
    if ($base) { Set-DiscoVisto $p.Id }
    if (-not $base) {
        if ($c.Estado -ne 'DiscoAusente') {
            if ($c.Ctx) { Set-DiscoVisto $p.Id $true }
            if ($c.Ctx) { Write-GCtxLog $c.Ctx 'Disco de backup desconectado — aguardando ele voltar.' }
            Stop-Perfil $c 'DiscoAusente' ("Conecte o disco '" + $(if ($p.DestinoRotulo) { $p.DestinoRotulo } else { $p.DestinoUltimaLetra }) + "'")
        }
        return
    }
    if (-not [IO.Directory]::Exists((ConvertTo-GLongo ($p.Origem.TrimEnd('\') + '\')))) {
        if ($c.Estado -ne 'OrigemAusente') { Stop-Perfil $c 'OrigemAusente' "Pasta não encontrada: $($p.Origem)" }
        return
    }
    if ($c.Ctx -and $c.Base -ne $base) { Stop-Perfil $c 'Parado' '' }   # disco voltou com outra letra
    if (-not $c.Ctx) {
        $anterior = $c.Estado
        [IO.Directory]::CreateDirectory((ConvertTo-GLongo "$base\Atual")) | Out-Null
        Write-GMarcador $base $p
        $c.Base = $base
        $c.Ctx = New-GContexto $p $base $Logs
        Start-Vigias $c
        if ($anterior -eq 'DiscoAusente') { Write-GCtxLog $c.Ctx "Disco de backup conectado ($base) — conferindo o que mudou." }
        $c.PedirVarredura = $true
        $c.Detalhe = ''
    }
    if ($c.Varredura) { $c.Estado = 'Copiando'; $c.Detalhe = 'Conferindo: ' + $c.Varredura.Estado.Progresso }
    elseif ($c.PedirVarredura) { $c.Estado = 'Copiando'; $c.Detalhe = 'Conferindo: iniciando…' }   # não diz "em dia" antes de conferir
    elseif (Test-CopiaNova $c) { $c.Estado = 'Copiando'; $c.Detalhe = 'Copiando alterações' }
    elseif ($c.Estado -eq 'Erro' -and $c.Detalhe -like '*cheio*' -and $c.Pendentes.Count) { }
    else {
        $c.Estado = 'EmDia'
        $r = $c.UltimoResultado
        $c.Detalhe = if ($r -and $r.LimpezaSuspensa) { 'Atenção: muitos arquivos sumiram da origem — limpeza suspensa (veja o registro)' }
                     elseif ($c.Pendentes.Count) { "$($c.Pendentes.Count) arquivo(s) aguardando (abertos ou baixando da nuvem)" }
                     else { '' }
    }
}

# ───────── configuração, comandos, estado ─────────

function Sync-Config {
    $em = if ([IO.File]::Exists($ArqConfig)) { [IO.File]::GetLastWriteTimeUtc($ArqConfig) } else { [datetime]::MinValue }
    if ($em -eq $script:ConfigEm -and $script:Config) { return }
    $script:ConfigEm = $em
    $script:Config = Read-GConfig $ArqConfig
    $novos = [ordered]@{}
    foreach ($p in $Config.Perfis) {
        $json = ConvertTo-Json -InputObject $p -Compress -Depth 4
        $c = $Perfis[$p.Id]
        if ($c -and $c.Json -eq $json) { $novos[$p.Id] = $c; continue }
        if ($c) { Stop-Perfil $c 'Parado' '' }
        $novos[$p.Id] = New-Controle $p
        Write-GLog $Logs "[$($p.Nome)] Configuração carregada: $($p.Origem) → $($p.DestinoPasta)"
    }
    foreach ($id in @($Perfis.Keys)) { if (-not $novos.Contains($id)) { Stop-Perfil $Perfis[$id] 'Parado' ''; Write-GLog $Logs "[$($Perfis[$id].Perfil.Nome)] Backup removido da lista" } }
    $script:Perfis = $novos
}

function Receive-Comandos {
    $pasta = "$Dados\comandos"
    if (-not [IO.Directory]::Exists($pasta)) { return }
    foreach ($arq in [IO.Directory]::GetFiles($pasta, '*.json') | Sort-Object) {
        try { $cmd = [IO.File]::ReadAllText($arq) | ConvertFrom-Json } catch { $cmd = $null }
        try { [IO.File]::Delete($arq) } catch { }
        if (-not $cmd) { continue }
        switch ($cmd.Acao) {
            'sincronizar' { foreach ($c in $Perfis.Values) { if (-not $cmd.Perfil -or $cmd.Perfil -eq $c.Perfil.Id) { $c.PedirVarredura = $true } } }
            'pausar' {
                $script:PausadoAte = if ($cmd.Minutos -gt 0) { (Get-Date).AddMinutes($cmd.Minutos) } else { [datetime]::MaxValue }
                Save-GTextoAtomico $ArqPausa (ConvertTo-Json -InputObject @{ Ate = $PausadoAte.ToString('o') })
                Write-GLog $Logs $(if ($cmd.Minutos -gt 0) { "Backup pausado por $($cmd.Minutos) minutos" } else { 'Backup pausado até retomar' })
            }
            'retomar' {
                $script:PausadoAte = $null
                try { [IO.File]::Delete($ArqPausa) } catch { }
                Write-GLog $Logs 'Backup retomado'
            }
            'recarregar' { $script:ConfigEm = [datetime]::MinValue }
            'sair' { $script:Sair = $true }
        }
    }
}

# Grava estado.json só quando algo mudou, mais um sinal de vida a cada 15 s (menos escrita no disco).
$EstadoChave = ''; $EstadoGravadoEm = [datetime]::MinValue
function Write-Estado {
    $lista = foreach ($c in $Perfis.Values) {
        [ordered]@{
            Id = $c.Perfil.Id; Nome = $c.Perfil.Nome; Estado = $c.Estado; Detalhe = $c.Detalhe
            Base = $c.Base; Pendentes = $c.Pendentes.Count
            UltimaVarredura = $(if ($c.UltimaVarredura) { $c.UltimaVarredura.ToString('o') } else { '' })
            DiscoVistoEm = "$($DiscosVistos[$c.Perfil.Id])"
            Arquivos = $(if ($c.UltimoResultado) { [int]$c.UltimoResultado.Verificados } else { 0 })
            UltimaCopia = $(if ($c.UltimaCopia) { $c.UltimaCopia.ToString('o') } else { '' })
        }
    }
    $e = [ordered]@{
        Atualizado = ''; Pid = $PID
        PausadoAte = $(if ($PausadoAte) { $PausadoAte.ToString('o') } else { '' })
        Perfis = @($lista)
    }
    $chave = ConvertTo-Json -InputObject $e -Depth 4 -Compress
    $agora = Get-Date
    if ($chave -eq $script:EstadoChave -and ($agora - $script:EstadoGravadoEm).TotalSeconds -lt 15) { return }
    $e.Atualizado = $agora.ToString('o')
    try { Save-GTextoAtomico "$Dados\estado.json" (ConvertTo-Json -InputObject $e -Depth 4); $script:EstadoChave = $chave; $script:EstadoGravadoEm = $agora } catch { }
}

# ───────── laço principal ─────────

$ultimaVerificacao = [datetime]::MinValue
$ultimoEstado = [datetime]::MinValue
try {
    while (-not $Sair) {
        try {
            [void](Wait-Event -Timeout 1)
            foreach ($ev in @(Get-Event)) {
                Remove-Event -EventIdentifier $ev.EventIdentifier -ErrorAction SilentlyContinue
                if ("$($ev.SourceIdentifier)".StartsWith('G|')) { try { Receive-Evento $ev } catch { Write-GLog $Logs "ERRO no vigia: $((Get-GErroBase $_).Message)" } }
            }
            $agora = Get-Date
            if (($agora - $ultimaVerificacao).TotalSeconds -ge 3) {
                $ultimaVerificacao = $agora
                Receive-Comandos
                Sync-Config
                if ($PausadoAte -and $agora -ge $PausadoAte) { $PausadoAte = $null; try { [IO.File]::Delete($ArqPausa) } catch { }; Write-GLog $Logs 'Pausa terminou — backup retomado' }
                foreach ($c in @($Perfis.Values)) { try { Update-Perfil $c } catch { $c.Estado = 'Erro'; $c.Detalhe = (Get-GErroBase $_).Message; Write-GLog $Logs "[$($c.Perfil.Nome)] ERRO: $($c.Detalhe)" } }
            }
            foreach ($c in @($Perfis.Values)) {
                if (-not $c.Ctx) { continue }
                Complete-Varredura $c
                if (-not $c.Varredura -and ($c.PedirVarredura -or $agora -ge $c.ProximaVarredura)) { Start-Varredura $c }
                Invoke-Pendentes $c
            }
            if (($agora - $ultimoEstado).TotalSeconds -ge 2) { $ultimoEstado = $agora; Write-Estado }
        } catch {
            Write-GLog $Logs "ERRO interno: $((Get-GErroBase $_).Message)"
            Start-Sleep -Seconds 2
        }
    }
} finally {
    foreach ($c in @($Perfis.Values)) { Stop-Vigias $c; Stop-Varredura $c 5000 }
    Write-GLog $Logs 'Serviço encerrado'
    try { [IO.File]::Delete("$Dados\estado.json") } catch { }
    try { $mutex.ReleaseMutex() } catch { }
}
