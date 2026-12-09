# ============================================================
#  Tarefas da GUI. O trabalho roda fora da janela, num conjunto de
#  runspaces aberto uma vez só. Dois tipos:
#   - Tarefa (Start-KTarefaGui): ação do usuário. Várias ao mesmo tempo,
#     separadas por fila: tarefas da mesma fila esperam a anterior
#     (o Windows só roda um instalador por vez; DISM e SFC brigam entre
#     si), filas diferentes rodam juntas. Cada uma tem seu progresso no
#     painel de tarefas; a barra de baixo mostra a média.
#   - Segundo plano (Start-KSegundoPlano): leituras (lista de programas,
#     ícones, atualizações). Não aparecem no painel nem na barra.
#  O log e o progresso chegam pela fila $KB.LogSink, lida a cada 150 ms
#  na janela, que também grava o arquivo de log e o do terminal ao vivo
#  (um escritor só: várias tarefas gravando juntas perdiam linhas).
# ============================================================

# Filas das tarefas que disputam o mesmo recurso do Windows
$script:KFilasTarefa = @{
    Instalador  = 'instalar, atualizar ou desinstalar programas e drivers (o Windows roda um instalador por vez)'
    Sistema     = 'manutenção, reparos, limpeza e ajustes do Windows (DISM, SFC e limpezas brigam entre si)'
    Impressoras = 'impressoras (spooler e drivers de impressão)'
    Medicao     = 'medições de energia (outra tarefa junto distorce a medida)'
}

# Abre o conjunto já na abertura da janela, sem esperar (o primeiro clique não paga o custo)
function Initialize-KPool {
    if (-not $script:KPool) {
        $iss = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        Get-ChildItem function: | Where-Object { $_.Name -match '^\w+-K' } | ForEach-Object {
            $iss.Commands.Add((New-Object Management.Automation.Runspaces.SessionStateFunctionEntry $_.Name, $_.Definition))
        }
        $iss.Variables.Add((New-Object Management.Automation.Runspaces.SessionStateVariableEntry 'KB', $KB, ''))
        $p = [runspacefactory]::CreateRunspacePool($iss)
        [void]$p.SetMaxRunspaces(12)   # leituras da abertura + várias tarefas do usuário juntas
        $script:KPool = $p
        $script:KPoolAbrindo = $p.BeginOpen($null, $null)
    }
}

function Get-KPool {
    Initialize-KPool
    if ($script:KPoolAbrindo) { $script:KPool.EndOpen($script:KPoolAbrindo); $script:KPoolAbrindo = $null }
    $script:KPool
}

function New-KPowerShell([scriptblock]$Script, [hashtable]$Parametros, [bool]$Fundo, [int]$Id = 0) {
    $ps = [powershell]::Create()
    $ps.RunspacePool = Get-KPool
    # O runspace é reaproveitado: zera o progresso da tarefa anterior. Entra no próprio script, logo
    # depois do param(): com um segundo comando (AddStatement) o BeginInvoke no conjunto nunca termina.
    $zera = "`$global:KEtapas = `$null; `$global:KSubPct = -1; `$global:KSubTexto = ''; `$global:KSemProgresso = `$$Fundo; `$global:KTarefaId = $Id"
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
        [string]$Fila,         # vazio = a própria tarefa (não roda duas iguais ao mesmo tempo)
        [switch]$SemBarra      # medições de energia: a barra animada faria o próprio K-Bench gastar
    )
    if (-not $script:KTarefas) { $script:KTarefas = New-Object System.Collections.ArrayList }
    if (-not $Fila) { $Fila = $Nome }
    # A mesma tarefa já esperando na fila: o segundo clique não enfileira outra
    if (@($script:KTarefas | Where-Object { $_.Nome -eq $Nome -and $_.Estado -eq 'Fila' }).Count) { Set-KStatus "$Nome já está na fila"; return }
    $script:KTarefaSeq++
    $t = @{
        Id = $script:KTarefaSeq; Nome = $Nome; Fila = $Fila; Script = $Script; Parametros = $Parametros; AoConcluir = $AoConcluir
        SemBarra = [bool]$SemBarra; Estado = 'Fila'; Pct = -1; Texto = ''; PS = $null; Handle = $null; Inicio = $null
    }
    [void]$script:KTarefas.Add($t)
    $ocupada = @($script:KTarefas | Where-Object { $_.Fila -eq $Fila -and $_.Estado -eq 'Rodando' })
    if ($ocupada) {
        $motivo = $script:KFilasTarefa[$Fila]
        Write-KLog "$Nome na fila: esperando $($ocupada[0].Nome) terminar$(if ($motivo) { " ($motivo)" })" Info
    }
    Start-KProximasTarefas
}

# Põe pra rodar o que está na fila e cuja fila ficou livre
function Start-KProximasTarefas {
    foreach ($t in @($script:KTarefas | Where-Object Estado -eq 'Fila')) {
        if (@($script:KTarefas | Where-Object { $_.Fila -eq $t.Fila -and $_.Estado -eq 'Rodando' }).Count) { continue }
        $t.PS = New-KPowerShell $t.Script $t.Parametros $false $t.Id
        $t.Handle = $t.PS.BeginInvoke()
        $t.Inicio = Get-Date
        $t.Estado = 'Rodando'
        Open-KTerminalAoVivo
        Write-KAoVivo "──── $($t.Nome) ────"
    }
    Update-KBarraTarefas
}

function Test-KTarefaAtiva([string]$Nome) {
    [bool]@($script:KTarefas | Where-Object { -not $Nome -or $_.Nome -eq $Nome }).Count
}

function Start-KSegundoPlano {
    param([Parameter(Mandatory)][string]$Nome, [Parameter(Mandatory)][scriptblock]$Script, [hashtable]$Parametros = @{}, [scriptblock]$AoConcluir)
    if (-not $script:KFundo) { $script:KFundo = @{} }
    if ($script:KFundo[$Nome]) { return }   # já está carregando
    $ps = New-KPowerShell $Script $Parametros $true
    $script:KFundo[$Nome] = @{ PS = $ps; Nome = $Nome; AoConcluir = $AoConcluir; Handle = $ps.BeginInvoke() }
}

function Test-KSegundoPlano([string]$Nome) { [bool]($script:KFundo -and $script:KFundo[$Nome]) }

# Antes: botões travados enquanto uma tarefa rodava. Com as filas não é mais preciso (fica pras páginas não quebrarem).
function Register-KBotaoAcao([string[]]$Nomes) { }

# ── Barra de baixo, painel de tarefas e ícone na barra do Windows ──
function Update-KBarraTarefas {
    $ui = $script:KUi
    if (-not $ui) { return }
    $ativas = @($script:KTarefas | Where-Object { $_ })
    $rodando = @($ativas | Where-Object Estado -eq 'Rodando')
    $comBarra = @($rodando | Where-Object { -not $_.SemBarra })
    $tb = $ui.Janela.TaskbarItemInfo

    if (-not $comBarra) {
        $ui.PbOcupado.Visibility = 'Collapsed'; $ui.TxtPct.Visibility = 'Collapsed'
        if ($tb) { $tb.ProgressState = 'None' }
    } else {
        $ui.PbOcupado.Visibility = 'Visible'
        $com = @($comBarra | Where-Object { $_.Pct -ge 0 })
        if ($com.Count -eq $comBarra.Count) {
            $pct = 0; foreach ($x in $com) { $pct += [double]$x.Pct }; $pct = $pct / $com.Count
            $ui.PbOcupado.IsIndeterminate = $false; $ui.PbOcupado.Value = $pct
            $ui.TxtPct.Text = "$([int][math]::Floor($pct))%"; $ui.TxtPct.Visibility = 'Visible'
            if ($tb) { $tb.ProgressState = 'Normal'; $tb.ProgressValue = $pct / 100 }
        } else {
            $ui.PbOcupado.IsIndeterminate = $true; $ui.TxtPct.Visibility = 'Collapsed'
            if ($tb) { $tb.ProgressState = 'Indeterminate' }
        }
    }
    if ($rodando.Count -eq 1 -and $ativas.Count -eq 1) {
        $t = $rodando[0]
        $ui.TxtStatus.Text = if ($t.Texto) { $t.Texto } else { "$($t.Nome)…" }
    } elseif ($ativas.Count -gt 1) {
        $ui.TxtStatus.Text = ($rodando | ForEach-Object { "$($_.Nome)$(if ($_.Pct -ge 0) { " $([int]$_.Pct)%" })" }) -join '  ·  '
    }
    $fila = @($ativas | Where-Object Estado -eq 'Fila').Count
    if ($ativas.Count -gt 1 -or $fila) {
        $ui.BtnTarefas.Content = "$($ativas.Count) tarefas$(if ($fila) { " ($fila na fila)" })"
        $ui.BtnTarefas.Visibility = 'Visible'
    } else {
        $ui.BtnTarefas.Visibility = 'Collapsed'
        $ui.PopTarefas.IsOpen = $false
    }
    if ($ui.PopTarefas.IsOpen) { Show-KPainelTarefas }
}

# Painel (abre no botão "n tarefas"): cada tarefa com a barra dela; as da fila podem ser tiradas
function Show-KPainelTarefas {
    $p = $script:KUi.PnlTarefas
    $ativas = @($script:KTarefas | Where-Object { $_ })
    $chave = ($ativas | ForEach-Object { "$($_.Id)$($_.Estado)" }) -join ','
    if ($script:KPainelChave -ne $chave -or -not $script:KPainelLinhas) {
        $script:KPainelChave = $chave
        $script:KPainelLinhas = @{}
        $p.Children.Clear()
        $t0 = New-Object Windows.Controls.TextBlock
        $t0.Text = 'Tarefas'; $t0.FontWeight = 'SemiBold'; $t0.FontSize = 15; $t0.Margin = '0,0,0,8'
        Set-KCor $t0 Foreground 'Texto'
        [void]$p.Children.Add($t0)
        foreach ($t in $ativas) {
            $g = New-Object Windows.Controls.Grid; $g.Margin = '0,6'
            [void]$g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
            [void]$g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
            $sp = New-Object Windows.Controls.StackPanel
            $n = New-Object Windows.Controls.TextBlock; $n.Text = $t.Nome; $n.FontWeight = 'SemiBold'; Set-KCor $n Foreground 'Texto'
            $d = New-Object Windows.Controls.TextBlock; $d.FontSize = 12; $d.TextTrimming = 'CharacterEllipsis'; Set-KCor $d Foreground 'Texto2'
            $pb = New-Object Windows.Controls.ProgressBar; $pb.Height = 6; $pb.Margin = '0,5,0,0'; $pb.Maximum = 100
            [void]$sp.Children.Add($n); [void]$sp.Children.Add($d); [void]$sp.Children.Add($pb)
            [void]$g.Children.Add($sp)
            if ($t.Estado -eq 'Fila') {
                $pb.Visibility = 'Collapsed'
                $bt = New-Object Windows.Controls.Button
                $bt.Style = $script:KUi.Janela.FindResource('BtnMini'); $bt.Content = 'Tirar da fila'; $bt.Tag = $t.Id; $bt.VerticalAlignment = 'Center'
                $bt.Add_Click({ param($s) Remove-KTarefaFila $s.Tag })
                [Windows.Controls.Grid]::SetColumn($bt, 1)
                [void]$g.Children.Add($bt)
            }
            [void]$p.Children.Add($g)
            $script:KPainelLinhas[$t.Id] = @{ Texto = $d; Barra = $pb }
        }
    }
    foreach ($t in $ativas) {
        $l = $script:KPainelLinhas[$t.Id]
        if (-not $l) { continue }
        if ($t.Estado -eq 'Fila') {
            $antes = @($script:KTarefas | Where-Object { $_.Fila -eq $t.Fila -and $_.Estado -eq 'Rodando' } | ForEach-Object Nome) -join ', '
            $l.Texto.Text = "Na fila: espera $antes"
            continue
        }
        $seg = [int]((Get-Date) - $t.Inicio).TotalSeconds
        $l.Texto.Text = "$(if ($t.Texto) { $t.Texto } else { 'rodando' })  ·  $(Format-KDuracao $seg)"
        if ($t.Pct -ge 0) { $l.Barra.IsIndeterminate = $false; $l.Barra.Value = $t.Pct } else { $l.Barra.IsIndeterminate = $true }
    }
}

function Remove-KTarefaFila([int]$Id) {
    $t = $script:KTarefas | Where-Object { $_.Id -eq $Id -and $_.Estado -eq 'Fila' } | Select-Object -First 1
    if (-not $t) { return }
    $script:KTarefas.Remove($t)
    Write-KLog "$($t.Nome): tirada da fila" Info
    Update-KBarraTarefas
}

function Format-KDuracao([int]$Seg) { if ($Seg -ge 90) { "$([math]::Round($Seg / 60)) min" } else { "$Seg s" } }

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
    $arq = New-Object System.Collections.Generic.List[string]
    $vivo = New-Object System.Collections.Generic.List[string]
    $varias = @($script:KTarefas | Where-Object Estado -eq 'Rodando').Count -gt 1
    $nomes = @{}; foreach ($t in @($script:KTarefas)) { $nomes[[int]$t.Id] = $t.Nome }
    while ($KB.LogSink.TryDequeue([ref]$item)) {
        $tag = if ($varias -and $item.Tarefa -and $nomes[[int]$item.Tarefa]) { "[$($nomes[[int]$item.Tarefa])] " } else { '' }
        switch ($item.Tipo) {
            'Progresso' {
                $t = $script:KTarefas | Where-Object { $_.Id -eq $item.Tarefa } | Select-Object -First 1
                if (-not $t) { continue }
                if ($item.Texto) { $t.Texto = $item.Texto }
                if ($null -ne $item.Pct -and $item.Pct -ge 0) { $t.Pct = [math]::Max([double]$t.Pct, [math]::Min(100, [double]$item.Pct)) }   # não volta pra trás
            }
            'Console' { $vivo.Add($(if ($tag) { "$tag   $($item.Texto.TrimStart())" } else { $item.Texto })) }   # saída crua dos programas: só no terminal
            default {
                [void]$sb.AppendLine($item.Texto)
                $arq.Add($item.Texto)
                $vivo.Add($(if ($tag -and $item.Texto.Trim()) { $tag + $item.Texto.TrimStart() } else { $item.Texto }))
            }
        }
    }
    if ($sb.Length) { $ui.TxtLog.AppendText($sb.ToString()); $ui.TxtLog.ScrollToEnd() }
    if ($arq.Count -and $KB.LogFile) { try { [IO.File]::AppendAllLines($KB.LogFile, $arq, [Text.Encoding]::UTF8) } catch {} }
    if ($vivo.Count) { Write-KAoVivo $vivo }

    $mudou = $false
    foreach ($t in @($script:KTarefas | Where-Object { $_.Estado -eq 'Rodando' -and $_.Handle.IsCompleted })) {
        $res = Complete-KExecucao $t $false
        $script:KTarefas.Remove($t)
        $mudou = $true
        $seg = [int]((Get-Date) - $t.Inicio).TotalSeconds
        Write-KAoVivo "──── $($t.Nome): concluído em $(Format-KDuracao $seg) ────"
        if ($t.AoConcluir) { try { & $t.AoConcluir $res } catch { Write-KLog "Erro ao mostrar o resultado de $($t.Nome): $($_.Exception.Message)" Erro } }
        if (-not @($script:KTarefas).Count) { $ui.TxtStatus.Text = "Concluído: $($t.Nome)$(if ($seg -ge 5) { " em $(Format-KDuracao $seg)" })" }
    }
    if ($mudou) { Start-KProximasTarefas }
    elseif (@($script:KTarefas).Count) { Update-KBarraTarefas }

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

# ── Terminal ao vivo: uma janela do PowerShell que acompanha tudo (log + saída do winget/DISM/SFC) ──
function Get-KArquivoAoVivo { Join-Path $KB.LogDir 'ao-vivo.log' }

function Write-KAoVivo([string[]]$Linhas) {
    if (-not $script:KAoVivoArq) { return }
    try { [IO.File]::AppendAllLines($script:KAoVivoArq, $Linhas, [Text.Encoding]::UTF8) } catch {}
}

function Initialize-KTerminalAoVivo {
    $script:KAoVivoArq = Get-KArquivoAoVivo
    try { [IO.File]::WriteAllText($script:KAoVivoArq, "K-Bench $($KB.Versao) · $(Get-Date -Format 'dd/MM/yyyy HH:mm')`r`n", [Text.Encoding]::UTF8) } catch {}
    $marca = Join-Path $KB.Raiz 'estado\terminal.txt'
    $ui = $script:KUi
    $ui.ChkTerminal.IsChecked = -not ((Test-Path $marca) -and (Get-Content $marca -Raw -ErrorAction SilentlyContinue) -match 'nao')
    $ui.ChkTerminal.Add_Click({
        $m = Join-Path $KB.Raiz 'estado\terminal.txt'
        try { New-Item -ItemType Directory (Split-Path $m) -Force | Out-Null; Set-Content $m $(if ($script:KUi.ChkTerminal.IsChecked) { 'sim' } else { 'nao' }) } catch {}
        if ($script:KUi.ChkTerminal.IsChecked) { Open-KTerminalAoVivo -Agora } else { Close-KTerminalAoVivo }
    })
    $ui.BtnTarefas.Add_Click({ $script:KPainelLinhas = $null; Show-KPainelTarefas; $script:KUi.PopTarefas.IsOpen = $true })
}

# Abre quando uma tarefa começa (ou na hora, ao ligar a opção). Se o usuário fechou, abre de novo na próxima.
function Open-KTerminalAoVivo([switch]$Agora) {
    $ui = $script:KUi
    if (-not $ui -or -not $ui.ChkTerminal.IsChecked -or -not $script:KAoVivoArq) { return }
    if ($script:KTerminal -and -not $script:KTerminal.HasExited) { return }
    $scr = Join-Path $KB.Raiz 'estado\ao-vivo.ps1'
    $cod = @'
param([string]$Arq)
$Host.UI.RawUI.WindowTitle = 'K-Bench · ao vivo'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
Write-Host 'K-Bench ao vivo: tudo que está rodando aparece aqui. Pode fechar esta janela; ela volta na próxima tarefa.' -ForegroundColor DarkGray
Get-Content -LiteralPath $Arq -Wait -Tail 80 -Encoding UTF8 | ForEach-Object {
    $c = if ($_ -match '\[OK\]') { 'Green' } elseif ($_ -match '\[!\]') { 'Yellow' } elseif ($_ -match '\[X\]') { 'Red' }
         elseif ($_ -match '^(\[[^\]]+\] )?(===\[|────)') { 'Cyan' } elseif ($_ -match '^(\[[^\]]+\] )?\s{4,}') { 'Gray' } else { 'White' }
    Write-Host $_ -ForegroundColor $c
}
'@
    try {
        New-Item -ItemType Directory (Split-Path $scr) -Force | Out-Null
        [IO.File]::WriteAllText($scr, $cod, (New-Object Text.UTF8Encoding $true))
        $arg = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$scr`"", '-Arq', "`"$($script:KAoVivoArq)`"")
        if ($Agora) {
            # O usuário ligou a opção: abre na frente
            $script:KTerminal = Start-Process powershell.exe -ArgumentList $arg -PassThru
        } else {
            # Aberto por uma tarefa: fica minimizado na barra de tarefas, sem cobrir a janela.
            # Pelo conhost, porque o Terminal do Windows (padrão no 11) ignora o "minimizado".
            $script:KTerminal = Start-Process "$env:SystemRoot\System32\conhost.exe" -ArgumentList (@('powershell.exe') + $arg) -WindowStyle Minimized -PassThru
            try { [void]$ui.Janela.Activate() } catch {}
        }
    } catch { Write-KLog "Não deu pra abrir o terminal ao vivo: $($_.Exception.Message)" Aviso }
}

function Close-KTerminalAoVivo {
    if ($script:KTerminal -and -not $script:KTerminal.HasExited) {
        # Aberto pelo conhost: o PowerShell é filho dele e não fecha sozinho
        try { Get-CimInstance Win32_Process -Filter "ParentProcessId=$($script:KTerminal.Id)" -ErrorAction Stop | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } } catch {}
        try { $script:KTerminal.Kill() } catch {}
    }
    $script:KTerminal = $null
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
    foreach ($t in @($script:KTarefas | Where-Object Estado -eq 'Rodando')) { try { $t.PS.Stop() } catch {} }
    if ($script:KFundo) { foreach ($f in $script:KFundo.Values) { try { $f.PS.Stop() } catch {} } }
    if ($script:KPool) { try { $script:KPool.Close() } catch {} }
    Close-KTerminalAoVivo
}
