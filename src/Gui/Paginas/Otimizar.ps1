# ── Página Otimizar (debloat + ajustes) ──

# Lista de tweaks agrupada por categoria (um cartão por categoria)
function Update-KListaTweaks {
    param($Situacoes)
    $u = $script:KUi
    $u.PnlTweaks.Children.Clear()
    $script:KInterruptoresTweaks = @()
    $corNivel = @{ 'Seguro' = 'Ok'; 'Recomendado' = 'Marca'; 'Agressivo' = 'Erro'; 'Preferência' = 'Roxo' }
    foreach ($g in $Situacoes | Group-Object Categoria) {
        $sec = Add-KSecaoCartao $u.PnlTweaks $g.Name
        $primeira = $true
        foreach ($s in $g.Group) {
            $etq, $cor = switch ($s.Situacao) {
                'Aplicado pelo K-Bench' { 'Aplicado', 'Ok' }
                'Já está assim'         { 'Já está assim', 'Neutro' }
                'Revertido'             { 'O Windows desfez', 'Atencao' }
                'Parcial'               { 'Parcial', 'Atencao' }
                'Incompleto'            { 'Incompleto: veja o log', 'Atencao' }
                'Nada a fazer'          { 'Nada a fazer', 'Neutro' }
                'Não se aplica'         { 'Não se aplica', 'Neutro' }
                default                 { $null, $null }
            }
            $ligado = $s.Situacao -in 'Aplicado pelo K-Bench', 'Já está assim', 'Nada a fazer'
            $l = New-KLinhaInterruptor $s.Nome $s.Descricao $s $ligado $s.Nivel $corNivel[$s.Nivel] $primeira $etq $cor -TextoLigar 'Vai aplicar' -TextoDesligar $(if ($s.PeloKBench) { 'Vai desfazer' } else { 'Sem desfazer: não foi o K-Bench' })
            if ($s.Situacao -in 'Nada a fazer', 'Não se aplica') { $l.Interruptor.IsEnabled = $false }
            $primeira = $false
            [void]$sec.Painel.Children.Add($l.Linha)
            $script:KInterruptoresTweaks += $l.Interruptor
        }
    }
    $pend = @($Situacoes | Where-Object Pendente).Count
    $u.TxtResumoTweaks.Text = "$(@($Situacoes).Count) ajustes  ·  $pend ainda não aplicado(s)  ·  cada um com desfazer"
    $u.RbNivelSeguro.IsChecked = $false; $u.RbNivelRecomendado.IsChecked = $false; $u.RbNivelAgressivo.IsChecked = $false
}

# Leitura em segundo plano (abertura da janela e ao entrar na página)
function Start-KCarregarTweaks {
    Start-KSegundoPlano 'Tweaks' -Script { @(Get-KSituacaoTweaks) } -AoConcluir {
        param($res)
        if (-not $res -or (Test-KTarefaAtiva 'Otimizações') -or (Test-KTarefaAtiva 'Verificando ajustes')) { return }
        $script:KTweaksCarregados = $true
        $script:KSituacaoTweaks = @($res)
        Invoke-KAoMostrar 'PgTweaks' { Update-KListaTweaks $script:KSituacaoTweaks }
    }
}

function Start-KVerificarTweaks {
    Start-KTarefaGui 'Verificando ajustes' -Script { @(Get-KSituacaoTweaks) } -AoConcluir {
        param($res)
        if ($res) { $script:KTweaksCarregados = $true; Update-KListaTweaks @($res) }
    }
}

function Initialize-KPaginaOtimizar {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnTweaksVerificar', 'BtnTweaksAplicar'
    $ui.NavTweaks.Add_Checked({ if (-not $script:KTweaksCarregados) { Start-KCarregarTweaks } })
    $ui.BtnTweaksVerificar.Add_Click({ Start-KVerificarTweaks })
    $marcarNivel = {
        param($s)
        $ordem = @{ 'Seguro' = 1; 'Recomendado' = 2; 'Agressivo' = 3 }
        $ate = $ordem[$s.Content]
        foreach ($cb in $script:KInterruptoresTweaks) {
            $t = $cb.Tag
            if (-not $cb.IsEnabled -or $t.Nivel -eq 'Preferência' -or -not $t.Pendente) { continue }
            $cb.IsChecked = $ordem[$t.Nivel] -le $ate
        }
    }
    $ui.RbNivelSeguro.Add_Click($marcarNivel)
    $ui.RbNivelRecomendado.Add_Click($marcarNivel)
    $ui.RbNivelAgressivo.Add_Click($marcarNivel)
    $ui.BtnTweaksAplicar.Add_Click({
        $aplicar = @(); $desfazer = @(); $semDesfazer = @()
        foreach ($cb in $script:KInterruptoresTweaks) {
            $t = $cb.Tag
            if ($cb.IsChecked -and $t.Pendente) { $aplicar += $t.Id }
            if (-not $cb.IsChecked -and $t.PeloKBench) { $desfazer += $t.Id }
            if (-not $cb.IsChecked -and -not $t.PeloKBench -and $t.Situacao -eq 'Já está assim') { $semDesfazer += $t.Nome }
        }
        if ($semDesfazer) { Write-KLog "Não foram aplicados pelo K-Bench, então não há valor anterior pra voltar: $($semDesfazer -join ', ')" Aviso }
        if (-not ($aplicar + $desfazer)) { Set-KStatus 'Nenhuma alteração pra aplicar'; return }
        $agressivos = @($script:KInterruptoresTweaks | Where-Object { $_.IsChecked -and $_.Tag.Pendente -and $_.Tag.Nivel -eq 'Agressivo' } | ForEach-Object { $_.Tag.Nome })
        if ($agressivos -and (Confirm-KGui "Ajustes agressivos marcados:`n`n$(Format-KListaCurta $agressivos)`n`nContinuar?" 'Otimizar' 'YesNo' 'Warning') -ne 'Yes') { return }
        Start-KTarefaGui 'Otimizações' -Fila Sistema -Parametros @{ Aplicar = $aplicar; Desfazer = $desfazer; Todos = [bool]$script:KUi.ChkContasNovas.IsChecked } -Script {
            param($Aplicar, $Desfazer, $Todos)
            Write-KLog 'Otimizações' Titulo
            if ($Aplicar) { New-KPontoRestauracao 'K-Bench - otimizações' | Out-Null }
            Invoke-KTweaks -Aplicar $Aplicar -Desfazer $Desfazer -TodosUsuarios $Todos
            @(Get-KSituacaoTweaks)
        } -AoConcluir {
            param($res)
            if ($res) { Update-KListaTweaks @($res) }
        }
    })
}
