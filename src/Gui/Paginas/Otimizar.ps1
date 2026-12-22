# ── Página Otimizar (debloat + ajustes) ──

# Lista de tweaks agrupada por categoria (um cartão por categoria), desenhada em pedaços
function Update-KListaTweaks {
    param($Situacoes)
    $u = $script:KUi
    $script:KSituacaoTweaks = @($Situacoes)
    $u.PnlTweaks.Children.Clear()
    $script:KLinhasTweaks = New-Object System.Collections.Generic.List[object]
    $script:KGruposTweaks = New-Object System.Collections.Generic.List[object]
    $pend = @($Situacoes | Where-Object Pendente).Count
    $u.TxtResumoTweaks.Text = "$(@($Situacoes).Count) ajustes  ·  $pend ainda não aplicado(s)  ·  cada um com desfazer"
    $u.RbNivelSeguro.IsChecked = $false; $u.RbNivelRecomendado.IsChecked = $false; $u.RbNivelAgressivo.IsChecked = $false
    Start-KDesenho 'Tweaks' @($Situacoes | Group-Object Categoria | ForEach-Object { $_.Group }) -Estado @{ Nome = $null; Grupo = $null } `
        -Cada { param($s, $e) Add-KLinhaTweak $s $e } -Fim { Add-KCartaoDns; if ($script:KUi.TxtBuscaTweaks.Text.Trim()) { Set-KFiltroTweaks $script:KUi.TxtBuscaTweaks.Text } }
}

function Add-KLinhaTweak($s, [hashtable]$Estado) {
    $primeira = $Estado.Nome -ne $s.Categoria
    if ($primeira) {
        $sec = Add-KSecaoCartao $script:KUi.PnlTweaks $s.Categoria
        $Estado.Nome = $s.Categoria
        $Estado.Grupo = @{ Titulo = $sec.Titulo; Cartao = $sec.Cartao; Painel = $sec.Painel; Linhas = (New-Object System.Collections.Generic.List[object]) }
        $script:KGruposTweaks.Add($Estado.Grupo)
    }
    $corNivel = @{ 'Seguro' = 'Ok'; 'Recomendado' = 'Marca'; 'Agressivo' = 'Erro'; 'Preferência' = 'Roxo' }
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
    [void]$Estado.Grupo.Painel.Children.Add($l.Linha)
    $linha = @{ Linha = $l.Linha; Interruptor = $l.Interruptor; Tweak = $s }
    $Estado.Grupo.Linhas.Add($linha)
    $script:KLinhasTweaks.Add($linha)
}

# Interruptores de todos os ajustes (termina o desenho antes, se ainda estiver no meio)
function Get-KInterruptoresTweaks {
    Complete-KDesenho 'Tweaks'
    foreach ($l in $script:KLinhasTweaks) { $l.Interruptor }
}

# Busca sem acento e por qualquer palavra: "bateria", "camera", "edge"
function ConvertTo-KTextoBusca([string]$Texto) {
    ($Texto.Normalize('FormD') -replace '\p{Mn}', '').ToLowerInvariant()
}

function Set-KFiltroTweaks([string]$Texto) {
    Complete-KDesenho 'Tweaks'
    $palavras = @((ConvertTo-KTextoBusca $Texto) -split '\s+' | Where-Object { $_ })
    foreach ($g in $script:KGruposTweaks) {
        $vis = 0
        foreach ($l in $g.Linhas) {
            $alvo = ConvertTo-KTextoBusca "$($l.Tweak.Nome) $($l.Tweak.Descricao) $($l.Tweak.Categoria) $($l.Tweak.Nivel) $($l.Tweak.Id)"
            $ok = -not @($palavras | Where-Object { -not $alvo.Contains($_) }).Count
            $l.Linha.Visibility = if ($ok) { 'Visible' } else { 'Collapsed' }
            if ($ok) { $vis++ }
        }
        $g.Titulo.Visibility = if ($vis) { 'Visible' } else { 'Collapsed' }
        $g.Cartao.Visibility = $g.Titulo.Visibility
    }
}

# Cartão do DNS (última seção): um clique troca em todas as conexões ligadas
function Add-KCartaoDns {
    $u = $script:KUi
    $sec = Add-KSecaoCartao $u.PnlTweaks 'DNS' '16,14'
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = 'Quem traduz os nomes dos sites. Trocar pode deixar a navegação mais rápida ou bloquear vírus. "Automático" volta ao que estava antes.'
    $t.TextWrapping = 'Wrap'; $t.FontSize = 13; $t.Margin = '0,0,0,10'; Set-KCor $t Foreground 'Texto2'
    [void]$sec.Painel.Children.Add($t)
    $p = New-Object Windows.Controls.WrapPanel
    $atual = try { Get-KDnsAtual } catch { 'Automatico' }
    foreach ($s in @([pscustomobject]@{ Id = 'Automatico'; Nome = 'Automático'; Dica = 'O do roteador, ou o que você já tinha posto à mão' }) + @(Get-KServidoresDns)) {
        $rb = New-Object Windows.Controls.RadioButton
        $rb.Style = $u.Janela.FindResource('Escolha'); $rb.GroupName = 'Dns'; $rb.Content = $s.Nome; $rb.ToolTip = $s.Dica; $rb.Tag = $s.Id
        $rb.IsChecked = ($s.Id -eq $atual)
        $rb.Add_Click({
            Start-KTarefaGui 'Trocando o DNS' -Fila Sistema -Parametros @{ Id = $args[0].Tag } -Script { param($Id) Write-KLog 'DNS' Titulo; Set-KDns $Id }
        })
        [void]$p.Children.Add($rb)
    }
    [void]$sec.Painel.Children.Add($p)
    # Entra na busca como uma linha comum
    $g = @{ Titulo = $sec.Titulo; Cartao = $sec.Cartao; Painel = $sec.Painel; Linhas = (New-Object System.Collections.Generic.List[object]) }
    $g.Linhas.Add(@{ Linha = $p; Tweak = @{ Nome = 'DNS'; Descricao = 'internet rede Cloudflare Google Quad9 AdGuard site'; Categoria = 'Rede'; Nivel = ''; Id = 'Dns' } })
    $script:KGruposTweaks.Add($g)
}

# Leitura em segundo plano (abertura da janela e ao entrar na página)
function Start-KCarregarTweaks {
    Start-KSegundoPlano 'Tweaks' -Script { @(Get-KSituacaoTweaks) } -AoConcluir {
        param($res)
        if (-not $res -or (Test-KTarefaAtiva 'Otimizações') -or (Test-KTarefaAtiva 'Verificando ajustes')) { return }
        $script:KTweaksCarregados = $true
        Update-KListaTweaks @($res)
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
    $ui.TxtBuscaTweaks.Add_TextChanged({
        $t = $script:KUi.TxtBuscaTweaks.Text
        $script:KUi.TxtBuscaTweaksDica.Visibility = if ($t) { 'Collapsed' } else { 'Visible' }
        if ($script:KGruposTweaks) { Set-KFiltroTweaks $t }
    })
    $marcarNivel = {
        param($s)
        $ordem = @{ 'Seguro' = 1; 'Recomendado' = 2; 'Agressivo' = 3 }
        $ate = $ordem[$s.Content]
        foreach ($cb in Get-KInterruptoresTweaks) {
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
        foreach ($cb in Get-KInterruptoresTweaks) {
            $t = $cb.Tag
            if ($cb.IsChecked -and $t.Pendente) { $aplicar += $t.Id }
            if (-not $cb.IsChecked -and $t.PeloKBench) { $desfazer += $t.Id }
            if (-not $cb.IsChecked -and -not $t.PeloKBench -and $t.Situacao -eq 'Já está assim') { $semDesfazer += $t.Nome }
        }
        if ($semDesfazer) { Write-KLog "Não foram aplicados pelo K-Bench, então não há valor anterior pra voltar: $($semDesfazer -join ', ')" Aviso }
        if (-not ($aplicar + $desfazer)) { Set-KStatus 'Nenhuma alteração pra aplicar'; return }
        $agressivos = @(Get-KInterruptoresTweaks | Where-Object { $_.IsChecked -and $_.Tag.Pendente -and $_.Tag.Aviso } | ForEach-Object { $_.Tag.Nome })
        if ($agressivos -and (Confirm-KGui "Ajustes que pedem atenção (leia a descrição de cada um):`n`n$(Format-KListaCurta $agressivos)`n`nContinuar?" 'Otimizar' 'YesNo' 'Warning') -ne 'Yes') { return }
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
