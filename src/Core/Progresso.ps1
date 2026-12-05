# ============================================================
#  Progresso real: etapas aninhadas + o % que os programas
#  (DISM, SFC, winget) mostram dentro de cada etapa.
#
#    Start-KEtapas 3 'Instalando'      abre um nível com 3 etapas
#    Step-KEtapa 'Google Chrome'       entra na próxima etapa
#    Write-KProgresso 'WINGET' '45%' 45   % dentro da etapa atual
#    Stop-KEtapas                      fecha o nível
#
#  Ex.: etapa 2 de 4 com o winget em 50% = (1 + 0,5) / 4 = 37,5%.
#  O estado fica em $global: do runspace de cada tarefa.
# ============================================================

function Start-KEtapas([int]$Total, [string]$Nome) {
    if (-not $global:KEtapas) { $global:KEtapas = New-Object System.Collections.ArrayList }
    [void]$global:KEtapas.Add(@{ Total = [math]::Max(1, $Total); Atual = 0; Nome = $Nome; Texto = '' })
    $global:KSubPct = -1; $global:KSubTexto = ''
}

function Step-KEtapa([string]$Texto) {
    if (-not $global:KEtapas -or -not $global:KEtapas.Count) { return }
    $n = $global:KEtapas[$global:KEtapas.Count - 1]
    $n.Atual = [math]::Min($n.Atual + 1, $n.Total)
    $n.Texto = $Texto
    $global:KSubPct = -1; $global:KSubTexto = ''
    Send-KProgresso
}

function Stop-KEtapas {
    if ($global:KEtapas -and $global:KEtapas.Count) { $global:KEtapas.RemoveAt($global:KEtapas.Count - 1) }
    $global:KSubPct = -1; $global:KSubTexto = ''
    if (-not $global:KEtapas.Count -and -not $KB.LogSink -and -not $KB.Silencioso) { Write-Progress -Activity 'K-Bench' -Completed }
}

# Progresso dentro da etapa atual (barra do DISM, % do SFC, download do winget...). Pct -1 = sem número.
function Write-KProgresso {
    param([string]$Atividade, [string]$Texto, [double]$Pct = -1)
    $global:KSubTexto = (@($Atividade, $Texto) | Where-Object { $_ }) -join '  '
    if ($Pct -ge 0) { $global:KSubPct = [math]::Min(100, $Pct) }
    Send-KProgresso
}

# % geral de 0 a 100, ou -1 quando não dá pra saber (barra fica "andando")
function Get-KPctGeral {
    $niveis = @($global:KEtapas | Where-Object { $_ })
    $frac = if ($global:KSubPct -ge 0) { $global:KSubPct / 100 } else { 0 }
    if (-not $niveis) { return $(if ($global:KSubPct -ge 0) { $global:KSubPct } else { -1 }) }
    for ($i = $niveis.Count - 1; $i -ge 0; $i--) {
        $n = $niveis[$i]
        if ($n.Atual -lt 1) { $frac = 0; continue }   # nível aberto, nenhuma etapa começou
        $frac = (($n.Atual - 1) + $frac) / $n.Total
    }
    [math]::Round($frac * 100, 1)
}

function Get-KTextoProgresso {
    $partes = foreach ($n in @($global:KEtapas | Where-Object { $_ -and $_.Atual -ge 1 })) {
        $t = (@($n.Nome, $n.Texto) | Where-Object { $_ }) -join ': '
        if ($n.Total -gt 1) { "$t ($($n.Atual) de $($n.Total))" } else { $t }
    }
    $partes = @($partes) + @($global:KSubTexto | Where-Object { $_ })
    ($partes | Where-Object { $_ }) -join '  ·  '
}

function Send-KProgresso {
    if ($global:KSemProgresso) { return }   # carga em segundo plano: não mexe na barra
    $pct = Get-KPctGeral
    $texto = Get-KTextoProgresso
    if ($KB.LogSink) {
        $KB.LogSink.Enqueue([pscustomobject]@{ Tipo = 'Progresso'; Nivel = 'Info'; Texto = $texto; Pct = $pct; Tarefa = $global:KTarefaId })
    } elseif (-not $KB.Silencioso) {
        if ($pct -ge 0) { Write-Progress -Activity 'K-Bench' -Status $texto -PercentComplete $pct }
        else { Write-Progress -Activity 'K-Bench' -Status $texto }
    }
}

# Tira o % de uma linha de progresso: "45%", "[====  45.2% ]" ou "12 MB / 50 MB"
function Get-KPctLinha([string]$Linha) {
    $inv = [Globalization.CultureInfo]::InvariantCulture
    if ($Linha -match '(\d{1,3}(?:[.,]\d+)?)\s?%') { return [double]::Parse(($Matches[1] -replace ',', '.'), $inv) }
    if ($Linha -match '([\d.,]+)\s?([KMG])i?B\s*/\s*([\d.,]+)\s?([KMG])i?B') {
        $mult = @{ K = 1KB; M = 1MB; G = 1GB }
        $a = [double]::Parse(($Matches[1] -replace ',', '.'), $inv) * $mult[$Matches[2]]
        $b = [double]::Parse(($Matches[3] -replace ',', '.'), $inv) * $mult[$Matches[4]]
        if ($b -gt 0) { return [math]::Min(100, $a / $b * 100) }
    }
    -1
}
