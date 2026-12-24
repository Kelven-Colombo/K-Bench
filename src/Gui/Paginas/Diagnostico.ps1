# ── Página Diagnóstico ──
# Os achados e, em cada um, os botões do que fazer (regras em src\Diagnostico\Solucoes.ps1).
# Depois de resolver, só a verificação daquele achado roda de novo.

function Test-KAchadoRuim($Achado) { $Achado.Status -in 'Critico', 'Atencao' }

function Show-KAchados([switch]$Cascata) {
    $u = $script:KUi
    $ordem = @{ Critico = 0; Atencao = 1; Info = 2; OK = 3 }
    $u.DgAchados.ItemsSource = @($script:KAchados | Sort-Object { $ordem[$_.Status] })
    Set-KContagem $script:KAchados
    if ($Cascata) {
        Start-KCascata @($u.GrdContagem.Children)
        $u.DgAchados.UpdateLayout()
        Start-KCascata @(Get-KLinhasAchados @($u.DgAchados.ItemsSource | Select-Object -First 9))
    }
}

# As linhas que estão na tela (a tabela só cria as visíveis)
function Get-KLinhasAchados([object[]]$Achados) {
    foreach ($a in $Achados) { $l = $script:KUi.DgAchados.ItemContainerGenerator.ContainerFromItem($a); if ($l) { $l } }
}

# Troca os achados das verificações refeitas; o que foi resolvido sai pro lado antes
function Update-KAchados([string[]]$Etapas, [object[]]$Novos) {
    if (-not $script:KAchados) { return }
    $Novos = @($Novos | Where-Object { $_ -and $_.PSObject.Properties['Solucoes'] })
    $velhos = @($script:KAchados | Where-Object { $_.Etapa -in $Etapas })
    $ruins = @($Novos | Where-Object { Test-KAchadoRuim $_ } | ForEach-Object { "$($_.Id)|$($_.Item)" })
    $resolvidos = @($velhos | Where-Object { (Test-KAchadoRuim $_) -and "$($_.Id)|$($_.Item)" -notin $ruins })
    foreach ($e in $Etapas) { if (-not @($Novos | Where-Object { $_.Etapa -eq $e -and (Test-KAchadoRuim $_) })) { $script:KReconferir.Remove($e) } }
    $script:KAchados = @($script:KAchados | Where-Object { $_.Etapa -notin $Etapas }) + $Novos
    $script:KRelatorioVelho = $true
    if ($resolvidos) { $nomes = ($resolvidos | ForEach-Object Item) -join ', '; Write-KLog "Resolvido: $nomes" OK; Set-KStatus "Resolvido: $nomes" }
    Start-KSaida @(Get-KLinhasAchados $resolvidos) { Show-KAchados }
}

function Start-KReverificar([string[]]$Etapas) {
    Start-KSegundoPlano 'Reverificar' -Parametros @{ Etapas = $Etapas } -Script {
        param($Etapas)
        [pscustomobject]@{ Etapas = $Etapas; Novos = @(foreach ($e in $Etapas) { Invoke-KVerificacao $e }) }
    } -AoConcluir {
        param($res)
        $r = @($res | Where-Object { $_ -and $_.PSObject.Properties['Novos'] })[0]
        if ($r) { Update-KAchados $r.Etapas $r.Novos }
    }
}

# Voltou de onde o botão levou (outra página ou uma tela do Windows): confere o que ficou pendente
function Update-KReconferir {
    if (-not $script:KReconferir.Count -or $script:KUi.PgDiagnostico.Visibility -ne 'Visible') { return }
    if ((Test-KTarefaAtiva 'Diagnóstico') -or (Test-KSegundoPlano 'Reverificar')) { return }
    $agora = Get-Date
    $et = @($script:KReconferir.Keys | Where-Object { ($agora - $script:KReconferir[$_]).TotalSeconds -ge 8 })
    if (-not $et) { return }
    foreach ($e in $et) { $script:KReconferir[$e] = $agora }
    Start-KReverificar $et
}

# ── O que cada botão faz ──
function Open-KPagina([string]$Nav) { $script:KUi[$Nav].IsChecked = $true }

function Invoke-KSolucaoGui($Sol) {
    $u = $script:KUi
    if ($Sol.Confirma -and (Confirm-KGui $Sol.Confirma $Sol.Texto) -ne 'Yes') { return }
    if ($Sol.Tipo -eq 'Resolver') {
        $fila = switch ($Sol.Acao) { 'InstalarSmart' { 'Instalador' } default { 'Sistema' } }
        Start-KTarefaGui $Sol.Texto -Fila $fila -Parametros @{ Acao = $Sol.Acao; Etapa = $Sol.Etapa } -Script {
            param($Acao, $Etapa)
            $r = @(Invoke-KSolucao $Acao | Where-Object { $_ -and $_.PSObject.Properties['Feito'] })[-1]
            $novos = @(Invoke-KVerificacao $Etapa)
            if ($r.Nota) {
                # Só os achados que têm este mesmo botão ganham a nota
                foreach ($a in $novos) {
                    if ($a.Solucoes.Acao -notcontains $Acao) { continue }
                    $a.Recomendacao = $r.Nota
                    if ($r.Solucoes) { foreach ($s in $r.Solucoes) { $s.Etapa = $Etapa }; $a.Solucoes = $r.Solucoes }
                }
            }
            [pscustomobject]@{ Etapa = $Etapa; Feito = $r.Feito; Novos = $novos }
        } -AoConcluir {
            param($res)
            $r = @($res | Where-Object { $_ -and $_.PSObject.Properties['Novos'] })[0]
            if ($r) { Update-KAchados @($r.Etapa) $r.Novos }
        }
        return
    }
    # Eventos, SMART e afins não mudam por sair e voltar: não precisa conferir de novo
    if ($Sol.Etapa -in 'Espaço', 'Energia', 'Inicialização', 'Segurança', 'Bloatware', 'Drivers', 'Memória') { $script:KReconferir[$Sol.Etapa] = Get-Date }
    switch ($Sol.Acao) {
        'Inicio'        { Show-KInicio }
        'Limpeza'       { Open-KPagina 'NavLimpeza' }
        'Programas'     { $u.RbAppsTodos.IsChecked = $true; $u.TxtBuscaApps.Text = $Sol.Dados; Open-KPagina 'NavProgramas' }
        'AtualizarApps' { $u.TxtBuscaApps.Text = ''; $u.RbAppsAtualizar.IsChecked = $true; Open-KPagina 'NavProgramas' }
        'Drivers'       { Open-KPagina 'NavDrivers'; Start-KListarDrivers $true }
        'Bateria'       { Open-KPagina 'NavBateria'; $u.BtnBateria.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
        'WindowsUpdate' { Start-Process 'ms-settings:windowsupdate' }
        'Armazenamento' { Start-Process 'ms-settings:storagesense' }
        'Defender'      { Start-Process 'windowsdefender://threatsettings' }
        'Confiabilidade' { Start-Process perfmon.exe '/rel' }
        'Reiniciar' {
            if (Test-KTarefaAtiva) { Set-KStatus 'Espere as tarefas terminarem pra reiniciar'; return }
            if ((Confirm-KGui "Reiniciar o PC agora?`n`nSalve o que estiver aberto: os programas serão fechados." 'Reiniciar' 'YesNo' 'Warning') -eq 'Yes') {
                Write-KLog 'Reiniciando o PC' Info
                Start-Process shutdown.exe '/r /t 5' -WindowStyle Hidden
            }
        }
    }
}

# ── Programas que abrem com o Windows ──
function Show-KInicio {
    $u = $script:KUi
    $u.PnlInicioLista.Children.Clear()
    $script:KInterruptoresInicio = @()
    $itens = @(Get-KItensInicializacao | Sort-Object @{ Expression = 'Ligado'; Descending = $true }, Nome)
    $primeira = $true
    foreach ($i in $itens) {
        $l = New-KLinhaInterruptor $i.Nome $i.Comando $i $i.Ligado $(if ($i.Todos) { 'Todos os usuários' } else { 'Só este usuário' }) 'Neutro' $primeira -TextoLigar 'Vai abrir' -TextoDesligar 'Não vai mais abrir'
        $primeira = $false
        [void]$u.PnlInicioLista.Children.Add($l.Linha)
        $script:KInterruptoresInicio += $l.Interruptor
    }
    $u.TxtInicioTitulo.Text = "$(@($itens | Where-Object Ligado).Count) de $($itens.Count) programas abrem com o Windows"
    $u.PnlAchados.Visibility = 'Collapsed'; $u.PnlInicio.Visibility = 'Visible'
    Start-KEntrada $u.PnlInicio -Y 6 -Ms 160
}

function Hide-KInicio {
    $u = $script:KUi
    $u.PnlInicio.Visibility = 'Collapsed'; $u.PnlAchados.Visibility = 'Visible'
    Start-KEntrada $u.PnlAchados -Y 6 -Ms 160
}

function Save-KInicio {
    $mudar = @($script:KInterruptoresInicio | Where-Object { [bool]$_.IsChecked -ne $_.Tag.Ligado })
    if (-not $mudar) { Set-KStatus 'Nada mudou na inicialização'; Hide-KInicio; return }
    Write-KLog 'Inicialização do Windows' Titulo
    $ok = 0
    foreach ($cb in $mudar) { if (Set-KItemInicializacao $cb.Tag ([bool]$cb.IsChecked)) { $ok++ } }
    Set-KStatus $(if ($ok -eq $mudar.Count) { "$ok mudança(s) na inicialização; vale a partir do próximo login" } else { "$($mudar.Count - $ok) item(ns) não mudaram: veja o log" })
    Hide-KInicio
    Start-KReverificar @('Inicialização')
}

function Initialize-KPaginaDiagnostico {
    $ui = $script:KUi
    $script:KReconferir = @{}
    Register-KBotaoAcao 'BtnDiagnostico'
    $ui.BtnDiagnostico.Add_Click({
        if ($script:KUi.PnlInicio.Visibility -eq 'Visible') { Hide-KInicio }
        $script:KUi.DgAchados.ItemsSource = $null
        $script:KAchados = $null; $script:KReconferir.Clear()
        Start-KTarefaGui 'Diagnóstico' -Script {
            $a = Get-KDiagnostico
            [pscustomobject]@{ Achados = $a; Relatorio = (Export-KRelatorioHtml -Achados $a) }
        } -AoConcluir {
            param($res)
            $r = @($res)[0]
            if (-not $r) { return }
            $script:KAchados = @($r.Achados)
            $script:KRelatorio = $r.Relatorio; $script:KRelatorioVelho = $false
            $script:KUi.BtnRelatorio.IsEnabled = [bool]$r.Relatorio
            Show-KAchados -Cascata
        }
    })
    # Resolveu algo depois do diagnóstico: o relatório sai com a situação de agora
    $ui.BtnRelatorio.Add_Click({
        if ($script:KRelatorioVelho -and $script:KAchados) { $script:KRelatorio = Export-KRelatorioHtml -Achados $script:KAchados; $script:KRelatorioVelho = $false }
        if ($script:KRelatorio) { Start-Process $script:KRelatorio }
    })
    # Um ouvinte só pros botões de todas as linhas (a tabela cria e recicla as linhas sozinha)
    $ui.DgAchados.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($s, $e)
        $sol = $e.OriginalSource.DataContext
        if ($sol -and $sol.PSObject.Properties['Acao']) { $e.Handled = $true; Invoke-KSolucaoGui $sol }
    })
    $ui.NavDiagnostico.Add_Checked({ Update-KReconferir })
    $ui.Janela.Add_Activated({ Update-KReconferir })
    $ui.BtnInicioVoltar.Add_Click({ Hide-KInicio })
    $ui.BtnInicioAplicar.Add_Click({ Save-KInicio })
}
