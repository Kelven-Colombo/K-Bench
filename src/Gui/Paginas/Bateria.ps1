# ── Página Bateria e energia ──

function Update-KListaEnergia {
    param($Situacoes)
    $u = $script:KUi
    $u.PnlEnergia.Children.Clear()
    $script:KInterruptoresEnergia = @()
    $script:KEnergiaLida = $true
    # Dois cenários e o que vale nos dois; em cada um, o que falta aplicar vem primeiro
    $falta = { $_.Recomendada -or $_.Situacao -in 'Não pegou', 'Incompleta' }
    $naTomada = [Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -ne 'Offline'
    $grupos = @(@('Tomada', 'NA TOMADA: DESEMPENHO MÁXIMO', $naTomada), @('Bateria', 'NA BATERIA: ECONOMIA', (-not $naTomada)), @('Geral', 'NOS DOIS', $false), @('Preferencia', 'PREFERÊNCIAS', $false))
    foreach ($g in $grupos) {
      $doGrupo = @($Situacoes | Where-Object { $_.Cenario -eq $g[0] -and $_.Situacao -ne 'Não se aplica' })
      if (-not $doGrupo) { continue }
      $pronto = @($doGrupo | Where-Object { -not (& $falta) -and $_.Situacao -notin 'Ignorada', 'Rode a Análise de 60 s', 'Recomendada' }).Count
      $lista = Add-KGrupoEnergia $g[1] $(if ($g[0] -eq 'Preferencia') { 'só se você quiser, nada é ligado sozinho' } else { "$pronto de $($doGrupo.Count) prontos$(if ($g[2]) { '  ·  valendo agora' })" })
      $primeira = $true
      foreach ($s in @($doGrupo | Where-Object $falta) + @($doGrupo | Where-Object { -not (& $falta) })) {
        $etq, $cor = switch ($s.Situacao) {
            'Não pegou'             { 'Não pegou: aplique de novo', 'Atencao' }
            'Incompleta'            { 'Falta uma parte: aplique de novo', 'Atencao' }
            'Aplicada pelo K-Bench' { 'Aplicada', 'Ok' }
            'Recomendada'           { if ($s.Recomendada) { 'Recomendada', 'Atencao' } else { 'Opcional', 'Neutro' } }
            'Rode a Análise de 60 s' { 'Rode a Análise de 60 s', 'Neutro' }
            'Opcional'              { 'Opcional', 'Neutro' }
            'Ignorada'              { 'Desligada por você', 'Neutro' }
            default                 { $(if ($g[0] -eq 'Preferencia') { 'Já é assim no Windows' } else { 'Já está OK' }), 'Neutro' }
        }
        $l = New-KLinhaInterruptor $s.Nome $s.Descricao $s ($s.Aplicada -or $s.Recomendada) $etq $cor $primeira -TextoLigar 'Vai aplicar' -TextoDesligar $(if ($s.Aplicada) { 'Vai desfazer' } else { 'Deixar de recomendar' })
        $primeira = $false
        [void]$lista.Children.Add($l.Linha)
        $script:KInterruptoresEnergia += $l.Interruptor
      }
    }
    $n = @($Situacoes | Where-Object $falta).Count
    $u.RbBatCorrecoes.Content = if ($n) { "Correções ($n)" } else { 'Correções' }
}

# Título do cenário, quantos já estão prontos e o cartão que recebe as linhas
function Add-KGrupoEnergia([string]$Titulo, [string]$Resumo) {
    $u = $script:KUi
    $t = New-Object Windows.Controls.TextBlock
    $t.Style = $u.Janela.FindResource('Secao'); $t.Text = "$Titulo  ·  $Resumo"
    $b = New-Object Windows.Controls.Border
    $b.Style = $u.Janela.FindResource('Cartao'); $b.Padding = '16,4'; $b.Margin = '0,0,0,18'
    $p = New-Object Windows.Controls.StackPanel
    $b.Child = $p
    [void]$u.PnlEnergia.Children.Add($t); [void]$u.PnlEnergia.Children.Add($b)
    $p
}

# A lista carrega sozinha ao abrir a aba, sem precisar do Analisar
function Start-KLerCorrecoes {
    if ($script:KEnergiaLida -or (Test-KTarefaAtiva 'Análise de bateria e energia')) { return }
    Start-KSegundoPlano 'correções de energia' -Script { @(Get-KSituacaoCorrecoes) } -AoConcluir { param($res) if ($res -and -not $script:KEnergiaLida) { Update-KListaEnergia @($res) } }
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

# Cartão de potência e ventoinhas (Acer Nitro/Predator). $Estado = Get-KPotenciaAcer; vazio esconde o cartão.
# $Recusado = perfil que a BIOS acabou de negar (o Turbo não existe em todo modelo): apaga o botão até reabrir o K-Bench.
function Update-KCartaoPotenciaAcer($Estado, [bool]$Troca, [string]$Recusado) {
    $u = $script:KUi
    if (-not $Estado -or -not $Estado.Perfil) { $u.PnlPotenciaAcer.Visibility = 'Collapsed'; return }
    $u.PnlPotenciaAcer.Visibility = 'Visible'
    foreach ($p in Get-KPerfisAcer) { $u["RbPot$($p.Id)"].IsChecked = $p.Id -eq $Estado.Perfil }
    if ($Recusado) {
        $b = $u["RbPot$Recusado"]; $b.IsEnabled = $false; $b.Opacity = 0.4
        $b.ToolTip = 'A BIOS deste notebook recusou este perfil'; [Windows.Controls.ToolTipService]::SetShowOnDisabled($b, $true)
        Set-KStatus "A BIOS recusou o perfil $Recusado; continua em $($Estado.Perfil)"
    }
    foreach ($m in 'Auto', 'Max') { $u["RbVent$m"].IsChecked = $m -eq $Estado.Ventoinhas }
    $partes = @(
        if ($Estado.TempCpu) { "Processador $($Estado.TempCpu) °C" }
        if ($Estado.TempGpu) { "Placa de vídeo $($Estado.TempGpu) °C" }
        if ($null -ne $Estado.RpmCpu -and $null -ne $Estado.RpmGpu) { "Ventoinhas $($Estado.RpmCpu) e $($Estado.RpmGpu) rpm" }
    )
    $u.TxtPotencia.Text = if ($partes) { $partes -join '  ·  ' } else { 'Gravado na BIOS, sem NitroSense.' }
    $u.TxtTrocaPotencia.Text = "Máximo esfria mais e faz barulho. $(if ($Troca) { 'A troca automática está ligada: ao ligar ou tirar o carregador, o perfil muda de novo.' } else { 'Pra trocar de perfil sozinho com o carregador, ligue em Correções.' })"
}

# Só lê, fora da tela: a BIOS pode demorar a responder
function Start-KLerPotenciaAcer {
    Start-KSegundoPlano 'potência da Acer' -Script { [pscustomobject]@{ Estado = Get-KPotenciaAcer; Troca = Test-KTrocaPotencia } } -AoConcluir {
        param($res) $r = @($res)[-1]; Update-KCartaoPotenciaAcer $r.Estado ([bool]$r.Troca)
    }
}

# Grava o que foi pedido, na fila do sistema (não cruza com as correções), e mostra o que a BIOS respondeu
function Start-KPotenciaAcer([string]$Perfil, [string]$Ventoinhas) {
    Start-KTarefaGui 'Potência da Acer' -Fila Sistema -Parametros @{ Perfil = $Perfil; Ventoinhas = $Ventoinhas } -Script {
        param($Perfil, $Ventoinhas)
        $recusado = if ($Perfil -and -not (Set-KPerfilAcer $Perfil)) { $Perfil }
        if ($Ventoinhas) { [void](Set-KVentoinhasAcer $Ventoinhas) }
        [pscustomobject]@{ Estado = Get-KPotenciaAcer; Troca = Test-KTrocaPotencia; Recusado = $recusado }
    } -AoConcluir { param($res) $r = @($res)[-1]; Update-KCartaoPotenciaAcer $r.Estado ([bool]$r.Troca) $r.Recusado }
}

# Achados, Correções e Controle e testes: uma por vez, na largura e na altura inteiras
function Show-KAbaBateria {
    $u = $script:KUi
    foreach ($a in 'Achados', 'Correcoes', 'Testes') { $u["AbaBat$a"].Visibility = if ($u["RbBat$a"].IsChecked) { 'Visible' } else { 'Collapsed' } }
    $u.BtnAplicarEnergia.Visibility = $u.AbaBatCorrecoes.Visibility
}

function Initialize-KPaginaBateria {
    $ui = $script:KUi
    foreach ($a in 'Achados', 'Correcoes', 'Testes') { $ui["RbBat$a"].Add_Checked({ Show-KAbaBateria }) }
    $ui.RbBatCorrecoes.Add_Checked({ Start-KLerCorrecoes })
    $ui.RbBatTestes.Add_Checked({ if (Test-KAcerPotencia) { Start-KLerPotenciaAcer } })
    $ui.BtnLerPotencia.Add_Click({ Start-KLerPotenciaAcer })
    # Click (e não Checked): só quando a pessoa escolhe, nunca quando a tela mostra o que leu
    foreach ($p in Get-KPerfisAcer) { $ui["RbPot$($p.Id)"].Add_Click({ param($s) Start-KPotenciaAcer -Perfil ($s.Name -replace '^RbPot') }) }
    foreach ($m in 'Auto', 'Max') { $ui["RbVent$m"].Add_Click({ param($s) Start-KPotenciaAcer -Ventoinhas ($s.Name -replace '^RbVent') }) }
    Register-KBotaoAcao 'BtnBateria', 'BtnEnergia', 'BtnAplicarEnergia', 'BtnRelBateria', 'BtnConsumo', 'BtnCalibrar', 'ChkLimite80', 'RbPotEco', 'RbPotSilencioso', 'RbPotEquilibrado', 'RbPotDesempenho', 'RbPotTurbo', 'RbVentAuto', 'RbVentMax'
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
        Set-KLogAberto $true   # as instruções do teste saem no log
        Start-KTarefaGui 'Teste de consumo' -Fila Medicao -SemBarra -Script { @(Invoke-KTesteConsumo) } -AoConcluir {
            param($res)
            $a = @($res | Where-Object { $_ -and $_.PSObject.Properties['Status'] })
            if ($a) {
                $script:KUi.DgBateria.ItemsSource = $a
                $script:KUi.RbBatAchados.IsChecked = $true
                $script:KUi.TxtResumoBat.Text = 'Teste de consumo: ' + (($a | ForEach-Object { if ($_.Detalhe -match '^([\d.,]+) W') { "$($_.Item) $($Matches[1]) W" } elseif ($_.Detalhe -like 'Não valeu*') { "$($_.Item): não valeu" } }) -join '  ·  ')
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
