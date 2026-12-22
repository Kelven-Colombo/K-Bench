# ============================================================
#  Leituras ao mesmo tempo e agendador rápido.
#   - New-KSessaoFuncoes: as funções do K-Bench prontas pra outro
#     runspace (o conjunto da janela e o Invoke-KParalelo usam o mesmo).
#   - Invoke-KParalelo: roda várias leituras independentes juntas e
#     devolve na ordem pedida.
#   - Get-KTarefasTerceiros: tarefas agendadas de terceiros pelo COM do
#     Agendador (~0,1 s; o Get-ScheduledTask leva mais de 1 s).
# ============================================================

function New-KSessaoFuncoes {
    $iss = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    foreach ($f in Get-ChildItem function:) {
        if ($f.Name -match '^\w+-K') { $iss.Commands.Add((New-Object Management.Automation.Runspaces.SessionStateFunctionEntry $f.Name, $f.Definition)) }
    }
    $iss.Variables.Add((New-Object Management.Automation.Runspaces.SessionStateVariableEntry 'KB', $KB, ''))
    $iss
}

# -Etapas: [ordered]@{ nome = { leitura } }. Devolve [ordered]@{ nome = @{ Saida = @(...); Erro = 'texto' ou $null } }.
# Só pra leitura: as etapas não podem depender uma da outra nem mexer no mesmo lugar.
function Invoke-KParalelo {
    param([Parameter(Mandatory)][Collections.IDictionary]$Etapas, [int]$Max = 5)
    $pool = [runspacefactory]::CreateRunspacePool((New-KSessaoFuncoes))
    [void]$pool.SetMaxRunspaces([math]::Max(1, [math]::Min($Max, $Etapas.Count)))
    $pool.Open()
    $res = [ordered]@{}
    foreach ($n in $Etapas.Keys) { $res[$n] = @{ Saida = @(); Erro = $null } }
    try {
        $idTarefa = [int]$global:KTarefaId
        $vivas = New-Object System.Collections.ArrayList
        foreach ($n in $Etapas.Keys) {
            $ps = [powershell]::Create()
            $ps.RunspacePool = $pool
            # O progresso é de quem chamou: as etapas ficam caladas
            [void]$ps.AddScript("`$global:KSemProgresso = `$true; `$global:KTarefaId = $idTarefa`r`n$($Etapas[$n])")
            [void]$vivas.Add(@{ Nome = $n; PS = $ps; H = $ps.BeginInvoke() })
        }
        while ($vivas.Count) {
            foreach ($v in @($vivas | Where-Object { $_.H.IsCompleted })) {
                try { $res[$v.Nome].Saida = @($v.PS.EndInvoke($v.H)) }
                catch { $res[$v.Nome].Erro = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message } }
                $v.PS.Dispose()
                $vivas.Remove($v)
                Step-KEtapa $v.Nome
            }
            if ($vivas.Count) { Start-Sleep -Milliseconds 40 }
        }
    } finally { $pool.Close(); $pool.Dispose() }
    $res
}

# Tarefas fora da pasta \Microsoft\, com o mesmo formato de nome/caminho do Get-ScheduledTask.
# Gatilhos: número do tipo (8 = ao ligar, 9 = no logon).
function Get-KTarefasTerceiros {
    try { $s = New-Object -ComObject Schedule.Service; $s.Connect() } catch { return }
    $fila = New-Object System.Collections.Queue
    $fila.Enqueue($s.GetFolder('\'))
    while ($fila.Count) {
        $pasta = $fila.Dequeue()
        foreach ($sub in $pasta.GetFolders(0)) { if ($sub.Path -ne '\Microsoft') { $fila.Enqueue($sub) } }
        foreach ($t in $pasta.GetTasks(1)) {
            try {
                [pscustomobject]@{
                    TaskPath = "$($pasta.Path.TrimEnd('\'))\"; TaskName = $t.Name; Caminho = $t.Path
                    Estado = $(if ($t.Enabled) { 'Ready' } else { 'Disabled' })
                    Acoes = @($t.Definition.Actions | Where-Object { $_.Type -eq 0 } | ForEach-Object { [pscustomobject]@{ Execute = "$($_.Path)"; Arguments = "$($_.Arguments)" } })
                    NAcoes = [int]$t.Definition.Actions.Count
                    Gatilhos = @($t.Definition.Triggers | Where-Object { $_.Enabled } | ForEach-Object { [int]$_.Type })
                }
            } catch {}
        }
    }
}
