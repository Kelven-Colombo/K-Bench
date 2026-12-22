# ── Página Bateria e energia ──

function Update-KListaEnergia {
    param($Situacoes)
    $u = $script:KUi
    $u.PnlEnergia.Children.Clear()
    $script:KInterruptoresEnergia = @()
    $primeira = $true
    # O que falta aplicar vem primeiro
    $falta = { $_.Recomendada -or $_.Situacao -in 'Não pegou', 'Incompleta' }
    foreach ($s in @($Situacoes | Where-Object $falta) + @($Situacoes | Where-Object { -not (& $falta) })) {
        $etq, $cor = switch ($s.Situacao) {
            'Não pegou'             { 'Não pegou: aplique de novo', 'Atencao' }
            'Incompleta'            { 'Falta uma parte: aplique de novo', 'Atencao' }
            'Aplicada pelo K-Bench' { 'Aplicada', 'Ok' }
            'Recomendada'           { if ($s.Recomendada) { 'Recomendada', 'Atencao' } else { 'Opcional', 'Neutro' } }
            'Rode a Análise de 60 s' { 'Rode a Análise de 60 s', 'Neutro' }
            'Ignorada'              { 'Desligada por você', 'Neutro' }
            default                 { 'Já está OK', 'Neutro' }
        }
        $l = New-KLinhaInterruptor $s.Nome $s.Descricao $s ($s.Aplicada -or $s.Recomendada) $etq $cor $primeira -TextoLigar 'Vai aplicar' -TextoDesligar $(if ($s.Aplicada) { 'Vai desfazer' } else { 'Deixar de recomendar' })
        $primeira = $false
        [void]$u.PnlEnergia.Children.Add($l.Linha)
        $script:KInterruptoresEnergia += $l.Interruptor
    }
}

# Cartão da bateria Acer (limite de 80% e calibração pela BIOS). Some em PC que não é Acer.
function Update-KCartaoBateriaAcer {
    $u = $script:KUi
    $s = Get-KLimiteCarga
    if (-not $s -or -not $s.TemLimite) { $u.PnlBateriaAcer.Visibility = 'Collapsed'; return }
    $u.PnlBateriaAcer.Visibility = 'Visible'
    $script:KAtualizandoAcer = $true
    $u.ChkLimite80.IsChecked = $s.LimiteAtivo
    $script:KAtualizandoAcer = $false
    $u.BtnCalibrar.Visibility = if ($s.TemCalibracao) { 'Visible' } else { 'Collapsed' }
    if ($s.Calibrando) {
        $ini = (Get-KEstadoBateriaAcer).Inicio
        $u.BtnCalibrar.Content = 'Encerrar'
        $u.TxtCalibracao.Text = "Calibrando$(if ($ini) { " desde $(([datetime]$ini).ToString('dd/MM HH:mm'))" }). Deixe na tomada; encerre quando a carga voltar a 100% depois de descer."
        $u.ChkLimite80.IsEnabled = $false
    } else {
        $u.BtnCalibrar.Content = 'Calibrar'
        $u.TxtCalibracao.Text = 'Corrige a % que cai rápido demais e a previsão de tempo maluca. Na tomada, leva algumas horas.'
        $u.ChkLimite80.IsEnabled = $true
    }
}

function Initialize-KPaginaBateria {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnBateria', 'BtnEnergia', 'BtnAplicarEnergia', 'BtnRelBateria', 'BtnConsumo', 'BtnCalibrar', 'ChkLimite80'
    $ui.NavBateria.Add_Checked({
        if (-not $script:KAcerLido) { $script:KAcerLido = $true; try { Update-KCartaoBateriaAcer } catch {} }
    })
    $ui.BtnBateria.Add_Click({
        $script:KUi.DgBateria.ItemsSource = $null
        Start-KTarefaGui 'Análise de bateria e energia' -Script {
            Start-KEtapas 2 'Bateria'
            Step-KEtapa 'Lendo bateria e configurações'
            $a = Get-KDiagnosticoBateria
            Step-KEtapa 'Conferindo correções'
            $c = @(Get-KSituacaoCorrecoes)
            Stop-KEtapas
            [pscustomobject]@{ Achados = $a; Correcoes = $c }
        } -AoConcluir {
            param($res)
            $r = @($res)[0]
            if (-not $r) { return }
            $u = $script:KUi
            $ordem = @{ Critico = 0; Atencao = 1; Info = 2; OK = 3 }
            $u.DgBateria.ItemsSource = @($r.Achados | Sort-Object { $ordem[$_.Status] })
            $nc = @($r.Achados | Where-Object Status -eq 'Critico').Count
            $na = @($r.Achados | Where-Object Status -eq 'Atencao').Count
            $nr = @($r.Correcoes | Where-Object Recomendada).Count
            $u.TxtResumoBat.Text = "$nc crítico(s), $na de atenção  ·  $nr correção(ões) recomendada(s)"
            Update-KListaEnergia $r.Correcoes
        }
    })
    $ui.BtnAplicarEnergia.Add_Click({
        $aplicar = @(); $desfazer = @(); $ignorar = @()
        foreach ($cb in $script:KInterruptoresEnergia) {
            $s = $cb.Tag
            if ($cb.IsChecked -and (-not $s.Aplicada -or $s.Situacao -in 'Não pegou', 'Incompleta')) { $aplicar += $s.Id }
            if (-not $cb.IsChecked -and $s.Aplicada) { $desfazer += $s.Id }
            # Recomendada e desligada de propósito: para de recomendar (volta se ligar de novo)
            if (-not $cb.IsChecked -and $s.Recomendada -and -not $s.Aplicada) { $ignorar += $s.Id }
        }
        foreach ($i in $ignorar) { Set-KCorrecaoIgnorada $i; Write-KLog "$i`: desligada por você, não será mais recomendada" Info }
        if (-not ($aplicar + $desfazer)) {
            if ($ignorar) { Update-KListaEnergia @(Get-KSituacaoCorrecoes) }
            Set-KStatus $(if ($ignorar) { 'Preferências salvas' } else { 'Nenhuma alteração pra aplicar' })
            return
        }
        Start-KTarefaGui 'Correções de energia' -Fila Sistema -Parametros @{ Aplicar = $aplicar; Desfazer = $desfazer } -Script {
            param($Aplicar, $Desfazer)
            Write-KLog 'Correções de energia' Titulo
            Start-KEtapas ($Desfazer.Count + $Aplicar.Count) 'Energia'
            foreach ($i in $Desfazer) { Step-KEtapa "Desfazendo $i"; Undo-KCorrecaoEnergia $i }
            if ($Aplicar) { New-KPontoRestauracao 'K-Bench - correções de energia' | Out-Null }
            foreach ($i in $Aplicar) { Step-KEtapa "Aplicando $i"; Invoke-KCorrecaoEnergia $i }
            Stop-KEtapas
            @(Get-KSituacaoCorrecoes)
        } -AoConcluir {
            param($res)
            if ($res) { Update-KListaEnergia @($res) }
        }
    })
    # A barra animada faz o próprio K-Bench pedir timer rápido e aparecer na medição: fica escondida (-SemBarra)
    $ui.BtnEnergia.Add_Click({
        Start-KTarefaGui 'Análise de energia (60 s)' -Fila Medicao -SemBarra -Script {
            [pscustomobject]@{ Arquivo = (Invoke-KAnaliseEnergia -Segundos 60 | Where-Object { $_ -is [string] } | Select-Object -First 1); Correcoes = @(Get-KSituacaoCorrecoes) }
        } -AoConcluir {
            param($res)
            $r = @($res)[0]
            if ($r.Arquivo -and (Test-Path $r.Arquivo)) { Start-Process $r.Arquivo }
            if ($r.Correcoes) { Update-KListaEnergia $r.Correcoes }
        }
        Set-KStatus 'Analisando energia por 60 s… deixe o notebook parado (de preferência na bateria)'
    })
    $ui.BtnConsumo.Add_Click({
        $l = Get-KLeituraBateria
        if (-not $l) { Set-KStatus 'Este PC não tem bateria'; return }
        if ($l.NaTomada) { Set-KStatus 'Tire o carregador antes do teste de consumo'; return }
        $script:KUi.DgBateria.ItemsSource = $null
        Start-KTarefaGui 'Teste de consumo' -Fila Medicao -SemBarra -Script { @(Invoke-KTesteConsumo) } -AoConcluir {
            param($res)
            $a = @($res | Where-Object { $_ -and $_.PSObject.Properties['Status'] })
            if ($a) {
                $script:KUi.DgBateria.ItemsSource = $a
                $script:KUi.TxtResumoBat.Text = 'Teste de consumo: ' + (($a | ForEach-Object { "$($_.Item) $(($_.Detalhe -split ' W')[0]) W" }) -join '  ·  ')
            }
        }
    })
    $ui.ChkLimite80.Add_Click({
        if ($script:KAtualizandoAcer) { return }
        Set-KLimiteCarga ([bool]$script:KUi.ChkLimite80.IsChecked) | Out-Null
        Update-KCartaoBateriaAcer
    })
    $ui.BtnCalibrar.Add_Click({
        $s = Get-KLimiteCarga
        if ($s.Calibrando) { Stop-KCalibracaoBateria | Out-Null; Update-KCartaoBateriaAcer; return }
        $msg = "A BIOS vai carregar a bateria até 100%, descarregar e carregar de novo, com o carregador ligado o tempo todo. Leva algumas horas.`n`n" +
               "Durante a calibração o limite de 80% fica desligado (volta sozinho ao encerrar).`nNão desligue o carregador até terminar.`n`nComeçar?"
        if ((Confirm-KGui $msg 'Calibrar bateria') -eq 'Yes') { Start-KCalibracaoBateria | Out-Null; Update-KCartaoBateriaAcer }
    })
    $ui.BtnRelBateria.Add_Click({
        Start-KTarefaGui 'Relatório de bateria' -Script { Export-KRelatorioBateriaWindows } -AoConcluir {
            param($res)
            $arq = @($res) | Select-Object -First 1
            if ($arq) { Start-Process $arq } else { Write-KLog 'Não foi possível gerar o relatório de bateria' Erro }
        }
    })
}
