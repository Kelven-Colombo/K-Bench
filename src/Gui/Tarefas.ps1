# ============================================================
#  Tarefas da GUI. O trabalho roda fora da janela, num conjunto de
#  runspaces aberto uma vez só (antes, cada ação criava e carregava um
#  runspace novo). Dois tipos:
#   - Tarefa (Start-KTarefaGui): ação do usuário. Uma por vez, trava os
#     botões de ação e mostra o progresso real na barra (e no ícone da
#     barra de tarefas do Windows).
#   - Segundo plano (Start-KSegundoPlano): leituras (lista de programas,
#     ícones, atualizações). Não travam nada e não mexem na barra.
#  O log e o progresso chegam pela fila $KB.LogSink, lida a cada 150 ms.
# ============================================================

# Abre o conjunto já na abertura da janela, sem esperar (o primeiro clique não paga o custo)
function Initialize-KPool {
    if (-not $script:KPool) {
        $iss = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        Get-ChildItem function: | Where-Object { $_.Name -match '^\w+-K' } | ForEach-Object {
            $iss.Commands.Add((New-Object Management.Automation.Runspaces.SessionStateFunctionEntry $_.Name, $_.Definition))
        }
        $iss.Variables.Add((New-Object Management.Automation.Runspaces.SessionStateVariableEntry 'KB', $KB, ''))
        $p = [runspacefactory]::CreateRunspacePool($iss)
        [void]$p.SetMaxRunspaces(8)   # 5 leituras na abertura + a tarefa do usuário sem fila
        $script:KPool = $p
        $script:KPoolAbrindo = $p.BeginOpen($null, $null)
    }
}

function Get-KPool {
    Initialize-KPool
    if ($script:KPoolAbrindo) { $script:KPool.EndOpen($script:KPoolAbrindo); $script:KPoolAbrindo = $null }
    $script:KPool
}

function New-KPowerShell([scriptblock]$Script, [hashtable]$Parametros, [bool]$Fundo) {
    $ps = [powershell]::Create()
    $ps.RunspacePool = Get-KPool
    # O runspace é reaproveitado: zera o progresso da tarefa anterior. Entra no próprio script, logo
    # depois do param(): com um segundo comando (AddStatement) o BeginInvoke no conjunto nunca termina.
    $zera = "`$global:KEtapas = `$null; `$global:KSubPct = -1; `$global:KSubTexto = ''; `$global:KSemProgresso = `$$Fundo"
    $ast = $Script.Ast
    $param = if ($ast.ParamBlock) { $ast.ParamBlock.Extent.Text } else { '' }
    $corpo = if ($ast.EndBlock) { ($ast.EndBlock.Statements | ForEach-Object { $_.Extent.Text }) -join "`r`n" } else { '' }
    [void]$ps.AddScript("$param`r`n$zera`r`n$corpo")
    foreach ($k in $Parametros.Keys) { [void]$ps.AddParameter($k, $Parametros[$k]) }
    $ps
}

function Start-KTarefaGui {
    param(
        [Parameter(Mandatory)][string]$Nome,
        [Parameter(Mandatory)][scriptblock]$Script,
        [hashtable]$Parametros = @{},
        [scriptblock]$AoConcluir,
        [switch]$SemBarra      # medições de energia: a barra animada faria o próprio K-Bench gastar
    )
    if ($script:KTarefa) { return }
    $ps = New-KPowerShell $Script $Parametros $false
    $script:KTarefa = @{ PS = $ps; Nome = $Nome; AoConcluir = $AoConcluir; Handle = $ps.BeginInvoke(); Inicio = Get-Date }
    Set-KGuiOcupado $true "$Nome…" -SemBarra:$SemBarra
}

function Start-KSegundoPlano {
    param([Parameter(Mandatory)][string]$Nome, [Parameter(Mandatory)][scriptblock]$Script, [hashtable]$Parametros = @{}, [scriptblock]$AoConcluir)
    if (-not $script:KFundo) { $script:KFundo = @{} }
    if ($script:KFundo[$Nome]) { return }   # já está carregando
    $ps = New-KPowerShell $Script $Parametros $true
    $script:KFundo[$Nome] = @{ PS = $ps; Nome = $Nome; AoConcluir = $AoConcluir; Handle = $ps.BeginInvoke() }
}

function Test-KSegundoPlano([string]$Nome) { [bool]($script:KFundo -and $script:KFundo[$Nome]) }

# Botões que ficam travados enquanto uma tarefa roda (cada página registra os seus)
function Register-KBotaoAcao([string[]]$Nomes) {
    if (-not $script:KBotoesAcao) { $script:KBotoesAcao = New-Object System.Collections.Generic.List[string] }
    foreach ($n in $Nomes) { if (-not $script:KBotoesAcao.Contains($n)) { $script:KBotoesAcao.Add($n) } }
}

function Set-KGuiOcupado {
    param([bool]$Ocupado, [string]$Texto, [switch]$SemBarra)
    $ui = $script:KUi
    foreach ($b in $script:KBotoesAcao) { if ($ui[$b]) { $ui[$b].IsEnabled = -not $Ocupado } }
    $script:KPctMax = 0
    $ui.PbOcupado.IsIndeterminate = $true
    $ui.PbOcupado.Value = 0
    $ui.PbOcupado.Visibility = if ($Ocupado -and -not $SemBarra) { 'Visible' } else { 'Collapsed' }
    $ui.TxtPct.Visibility = 'Collapsed'
    $tb = $ui.Janela.TaskbarItemInfo
    if ($tb) { $tb.ProgressState = if ($Ocupado -and -not $SemBarra) { 'Indeterminate' } else { 'None' } }
    if ($Texto) { $ui.TxtStatus.Text = $Texto }
}

# % real (nunca volta pra trás dentro da mesma tarefa)
function Set-KBarraProgresso([double]$Pct) {
    $ui = $script:KUi
    if ($ui.PbOcupado.Visibility -ne 'Visible') { return }
    $script:KPctMax = [math]::Max($script:KPctMax, [math]::Min(100, $Pct))
    $ui.PbOcupado.IsIndeterminate = $false
    $ui.PbOcupado.Value = $script:KPctMax
    $ui.TxtPct.Text = "$([int][math]::Floor($script:KPctMax))%"
    $ui.TxtPct.Visibility = 'Visible'
    $tb = $ui.Janela.TaskbarItemInfo
    if ($tb) { $tb.ProgressState = 'Normal'; $tb.ProgressValue = $script:KPctMax / 100 }
}

function Complete-KExecucao($Exec, [bool]$Fundo) {
    $res = $null
    try { $res = $Exec.PS.EndInvoke($Exec.Handle) } catch { Write-KLog "Erro em $($Exec.Nome): $($_.Exception.Message)" $(if ($Fundo) { 'Aviso' } else { 'Erro' }) }
    foreach ($e in $Exec.PS.Streams.Error) { Write-KLog "$($Exec.Nome): $e" $(if ($Fundo) { 'Detalhe' } else { 'Erro' }) }
    $Exec.PS.Dispose()
    $res
}

function Update-KGui {
    $ui = $script:KUi
    $item = $null
    $sb = New-Object Text.StringBuilder
    while ($KB.LogSink.TryDequeue([ref]$item)) {
        if ($item.Tipo -eq 'Progresso') {
            if (-not $script:KTarefa) { continue }
            if ($item.Texto) { $ui.TxtStatus.Text = $item.Texto }
            if ($null -ne $item.Pct -and $item.Pct -ge 0) { Set-KBarraProgresso $item.Pct }
        }
        else { [void]$sb.AppendLine($item.Texto) }
    }
    if ($sb.Length) { $ui.TxtLog.AppendText($sb.ToString()); $ui.TxtLog.ScrollToEnd() }

    $t = $script:KTarefa
    if ($t -and $t.Handle.IsCompleted) {
        $res = Complete-KExecucao $t $false
        $script:KTarefa = $null
        $seg = [int]((Get-Date) - $t.Inicio).TotalSeconds
        Set-KGuiOcupado $false "Concluído: $($t.Nome)$(if ($seg -ge 5) { " em $(if ($seg -ge 90) { "$([math]::Round($seg / 60)) min" } else { "$seg s" })" })"
        if ($t.AoConcluir) { try { & $t.AoConcluir $res } catch { Write-KLog "Erro ao mostrar o resultado de $($t.Nome): $($_.Exception.Message)" Erro } }
    }

    if ($script:KFundo -and $script:KFundo.Count) {
        foreach ($nome in @($script:KFundo.Keys)) {
            $f = $script:KFundo[$nome]
            if (-not $f.Handle.IsCompleted) { continue }
            $script:KFundo.Remove($nome)
            $res = Complete-KExecucao $f $true
            if ($f.AoConcluir) { try { & $f.AoConcluir $res } catch { Write-KLog "Erro ao mostrar $nome`: $($_.Exception.Message)" Aviso } }
        }
    }
}

# Desenha agora se a página está aberta; senão, quando ela aparecer (montar lista grande escondida só atrasa a janela)
function Invoke-KAoMostrar([string]$Pagina, [scriptblock]$Desenho) {
    if (-not $script:KDesenhoPendente) { $script:KDesenhoPendente = @{} }
    if ($script:KUi[$Pagina].Visibility -eq 'Visible') { $script:KDesenhoPendente.Remove($Pagina); & $Desenho }
    else { $script:KDesenhoPendente[$Pagina] = $Desenho }
}

function Invoke-KDesenhoPendente([string]$Pagina) {
    if (-not $script:KDesenhoPendente) { return }
    $d = $script:KDesenhoPendente[$Pagina]
    if ($d) { $script:KDesenhoPendente.Remove($Pagina); & $d }
}

function Stop-KTarefas {
    if ($script:KTarefa) { try { $script:KTarefa.PS.Stop() } catch {} }
    if ($script:KFundo) { foreach ($f in $script:KFundo.Values) { try { $f.PS.Stop() } catch {} } }
    if ($script:KPool) { try { $script:KPool.Close() } catch {} }
}
