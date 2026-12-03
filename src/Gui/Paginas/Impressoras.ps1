# ── Página Impressoras ──

# Gerenciador: cada impressora do PC com renomear, página de teste, padrão, driver e remover
function Update-KListaImpressorasInstaladas {
    $u = $script:KUi
    $u.PnlImpInstaladas.Children.Clear()
    $lista = @(Get-KImpressorasInstaladas | Where-Object { -not $_.Virtual })
    if (-not $lista) {
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = 'Nenhuma impressora configurada neste PC.'; Set-KCor $t Foreground 'Texto2'; $t.Margin = '0,10'
        [void]$u.PnlImpInstaladas.Children.Add($t)
        return
    }
    $primeira = $true
    foreach ($i in $lista) {
        $g = New-Object Windows.Controls.Grid
        [void]$g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
        [void]$g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
        $sp = New-Object Windows.Controls.StackPanel
        $l1 = New-Object Windows.Controls.WrapPanel
        $nome = New-Object Windows.Controls.TextBlock; $nome.Text = $i.Nome; $nome.FontWeight = 'SemiBold'; $nome.Margin = '0,0,8,2'
        $caixa = New-Object Windows.Controls.TextBox; $caixa.MinWidth = 260; $caixa.Margin = '0,0,8,2'; $caixa.Visibility = 'Collapsed'
        [void]$l1.Children.Add($nome); [void]$l1.Children.Add($caixa)
        if ($i.Padrao) { [void]$l1.Children.Add((New-KPilula 'Padrão' 'Ok')) }
        if ($i.Atualizacao) { [void]$l1.Children.Add((New-KPilula "Driver novo: $($i.VersaoNova)" 'Atencao')) }
        [void]$l1.Children.Add((New-KPilula $i.Tipo 'Neutro'))
        $onde = switch ($i.Tipo) {
            'WSD'      { 'achada pelo Windows (WSD)' }
            'EpsonNet' { "porta EpsonNet → $($i.Host)" }
            'TCP/IP'   { "porta TCP/IP → $($i.Host)" }
            'USB'      { 'cabo USB' }
            default    { $i.Porta }
        }
        $t2 = New-Object Windows.Controls.TextBlock
        $t2.Text = "$($i.Driver)$(if ($i.DriverVersao) { " $($i.DriverVersao)" })  ·  $onde$(if ($i.Mac) { "  ·  MAC $($i.Mac)" })"
        $t2.TextWrapping = 'Wrap'; $t2.FontSize = 13; $t2.Margin = '0,3,0,0'; Set-KCor $t2 Foreground 'Texto2'
        [void]$sp.Children.Add($l1); [void]$sp.Children.Add($t2)
        [void]$g.Children.Add($sp)

        $acoes = New-Object Windows.Controls.StackPanel
        $acoes.Orientation = 'Horizontal'; $acoes.VerticalAlignment = 'Center'; $acoes.Margin = '12,0,0,0'
        [Windows.Controls.Grid]::SetColumn($acoes, 1)
        $d = @{ Imp = $i; Nome = $nome; Caixa = $caixa }
        $oficial = Get-KModeloPorNome $i.Nome
        $botoes = @()
        $botoes += , @('Renomear', 'Muda o nome que aparece na lista de impressoras', { Invoke-KRenomearLinha $args[0].Tag })
        $botoes += , @('Teste', 'Imprime a página de teste do Windows', { $n = $args[0].Tag.Imp.Nome; Start-KTarefaGui 'Página de teste' -Parametros @{ Nome = $n } -Script { param($Nome) Send-KPaginaTeste $Nome } })
        if (-not $i.Padrao) { $botoes += , @('Tornar padrão', 'Vira a impressora padrão deste usuário', { Set-KImpressoraPadrao $args[0].Tag.Imp.Nome | Out-Null; Update-KListaImpressorasInstaladas }) }
        if ($i.Atualizacao) {
            $botoes += , @('Atualizar driver', "Baixa o driver $($i.VersaoNova) do site do fabricante", { Start-KDriverLinha $args[0].Tag.Imp $args[0].Tag.Imp.Driver $true })
        } elseif ($oficial -and $i.Driver -ne $oficial.Modelo) {
            $botoes += , @('Driver oficial', "Troca o driver ($($i.Driver)) pelo oficial $($oficial.Modelo)", { Start-KDriverLinha $args[0].Tag.Imp (Get-KModeloPorNome $args[0].Tag.Imp.Nome).Modelo $false })
        }
        $botoes += , @('Remover', 'Remove a impressora (e, se quiser, o driver)', { Remove-KImpressoraLinha $args[0].Tag.Imp })
        foreach ($b in $botoes) {
            $bt = New-Object Windows.Controls.Button
            $bt.Content = $b[0]; $bt.ToolTip = $b[1]; $bt.Tag = $d
            $bt.Style = $u.Janela.FindResource('BtnMini')
            $bt.Add_Click($b[2])
            [void]$acoes.Children.Add($bt)
            if ($b[0] -eq 'Renomear') { $d.Botao = $bt }
        }
        [void]$g.Children.Add($acoes)
        $caixa.Tag = $d
        $caixa.Add_KeyDown({
            param($s, $e)
            if ($e.Key -eq 'Return') { Invoke-KRenomearLinha $s.Tag }
            if ($e.Key -eq 'Escape') { Update-KListaImpressorasInstaladas }
        })
        [void]$u.PnlImpInstaladas.Children.Add((New-KLinhaSimples $g $primeira))
        $primeira = $false
    }
}

function Invoke-KRenomearLinha($d) {
    if ($d.Caixa.Visibility -ne 'Visible') {
        $d.Caixa.Text = $d.Imp.Nome
        $d.Nome.Visibility = 'Collapsed'; $d.Caixa.Visibility = 'Visible'
        $d.Botao.Content = 'Salvar'
        [void]$d.Caixa.Focus(); $d.Caixa.SelectAll()
        return
    }
    $novo = $d.Caixa.Text.Trim()
    if ($novo -and $novo -ne $d.Imp.Nome) {
        if (Get-Printer -Name $novo -ErrorAction SilentlyContinue) { Set-KStatus "Já existe uma impressora chamada $novo"; return }
        Rename-KImpressora $d.Imp.Nome $novo | Out-Null
    }
    Update-KListaImpressorasInstaladas
}

function Start-KDriverLinha($Imp, [string]$Modelo, [bool]$Forcar) {
    Start-KTarefaGui "Driver de $($Imp.Nome)" -Parametros @{ Nome = $Imp.Nome; Modelo = $Modelo; Forcar = $Forcar } -Script {
        param($Nome, $Modelo, $Forcar)
        Write-KLog "Driver: $Nome" Titulo
        Set-KDriverImpressora -Nome $Nome -Modelo $Modelo -Forcar:$Forcar | Out-Null
    } -AoConcluir { Update-KListaImpressorasInstaladas }
}

function Remove-KImpressoraLinha($Imp) {
    $outras = @(Get-Printer -ErrorAction SilentlyContinue | Where-Object { $_.DriverName -eq $Imp.Driver -and $_.Name -ne $Imp.Nome })
    $obsDriver = if ($outras) { "o driver fica, porque $($outras.Count) outra(s) impressora(s) usam ele" } else { "também tira o driver $($Imp.Driver)" }
    $msg = "Remover $($Imp.Nome)?`n`nSim  =  remove a impressora e o driver ($obsDriver)`nNão  =  remove só a impressora (o driver fica, pra adicionar de novo rapidinho)`nCancelar  =  não mexe em nada"
    $r = Confirm-KGui $msg 'Remover impressora' 'YesNoCancel'
    if ($r -eq 'Cancel') { return }
    Start-KTarefaGui "Removendo $($Imp.Nome)" -Parametros @{ Nome = $Imp.Nome; Driver = ($r -eq 'Yes') } -Script {
        param($Nome, $Driver)
        Remove-KImpressora -Nome $Nome -Driver:$Driver
    } -AoConcluir { Update-KListaImpressorasInstaladas }
}

# Linha de impressora achada: interruptor + nome editável + detalhes
function New-KLinhaImpressora($Imp, [bool]$Primeira) {
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Style = $script:KUi.Janela.FindResource('LinhaLista')
    $cb.Tag = $Imp
    $cb.IsChecked = -not $Imp.Instalada
    $sp = New-Object Windows.Controls.StackPanel
    $tb = New-Object Windows.Controls.TextBox
    $tb.Text = $Imp.Nome; $tb.MinWidth = 260; $tb.HorizontalAlignment = 'Left'; $tb.Margin = '0,0,0,4'
    $tb.ToolTip = 'Nome que vai aparecer na lista de impressoras'
    [void]$sp.Children.Add($tb)
    $t2 = New-Object Windows.Controls.TextBlock
    $t2.TextWrapping = 'Wrap'; $t2.FontSize = 13; Set-KCor $t2 Foreground 'Texto2'
    $t2.Text = "$($Imp.Modelo)  ·  $($Imp.Ip)$(if ($Imp.HostFixo) { "  ·  nome na rede $($Imp.Host)" } else { '  ·  sem nome na rede: vai pelo IP' })  ·  driver: $($Imp.Driver)" +
               $(if ($Imp.NomeWsd -and $Imp.NomeWsd -ne $Imp.Modelo) { "`nNo Windows aparece como: $($Imp.NomeWsd)" } else { '' }) +
               $(if ($Imp.Instalada) { "`nJá configurada: $($Imp.InstaladaComo)" } else { '' })
    [void]$sp.Children.Add($t2)
    $cb.Content = $sp
    $linha = New-Object Windows.Controls.Border
    if (-not $Primeira) { Set-KCor $linha BorderBrush 'Linha'; $linha.BorderThickness = '0,1,0,0' }
    $linha.Child = $cb
    @{ Linha = $linha; Interruptor = $cb; Nome = $tb }
}

function Show-KImpressorasAchadas($Achadas) {
    $u = $script:KUi
    $u.PnlImpAchadas.Children.Clear()
    $script:KLinhasImp = @()
    $Achadas = @($Achadas | Where-Object { $_ })
    if (-not $Achadas) {
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = 'Nenhuma impressora encontrada. Confira se este PC está na mesma rede (Wi-Fi) das impressoras e se elas estão ligadas.'
        $t.TextWrapping = 'Wrap'; Set-KCor $t Foreground 'Texto2'; $t.Margin = '0,10'
        [void]$u.PnlImpAchadas.Children.Add($t)
        return
    }
    $p = $true
    foreach ($a in $Achadas) { $l = New-KLinhaImpressora $a $p; $p = $false; [void]$u.PnlImpAchadas.Children.Add($l.Linha); $script:KLinhasImp += $l }
    $u.TxtResumoImp.Text = "$($Achadas.Count) impressora(s) na rede  ·  $(@($Achadas | Where-Object Instalada).Count) já configurada(s) neste PC"
}

function Initialize-KPaginaImpressoras {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnImpProcurar', 'BtnImpAdicionar'
    $ui.NavImpressoras.Add_Checked({ Update-KListaImpressorasInstaladas })
    $ui.BtnImpProcurar.Add_Click({
        $script:KUi.PnlImpAchadas.Children.Clear()
        Start-KTarefaGui 'Procurando impressoras na rede' -Script { @(Find-KImpressorasRede) } -AoConcluir {
            param($res)
            Show-KImpressorasAchadas @($res)
        }
    })
    $ui.BtnImpAdicionar.Add_Click({
        $sel = @($script:KLinhasImp | Where-Object { $_.Interruptor.IsChecked } | ForEach-Object { @{ Imp = $_.Interruptor.Tag; Nome = $_.Nome.Text.Trim() } })
        if (-not $sel) { Set-KStatus 'Marque ao menos uma impressora (Procurar na rede primeiro)'; return }
        Start-KTarefaGui 'Adicionando impressoras' -Parametros @{ Sel = $sel; Scanner = [bool]$script:KUi.ChkImpScanner.IsChecked } -Script {
            param($Sel, $Scanner)
            Write-KLog 'Impressoras' Titulo
            Start-KEtapas ($Sel.Count + 1) 'Impressoras'
            foreach ($s in $Sel) { Step-KEtapa $s.Nome; Add-KImpressoraRede $s.Imp -Nome $s.Nome -Scanner $Scanner | Out-Null }
            Step-KEtapa 'Conferindo a rede'
            @(Find-KImpressorasRede)
            Stop-KEtapas
        } -AoConcluir {
            param($res)
            Show-KImpressorasAchadas @($res)
            Update-KListaImpressorasInstaladas
        }
    })
}
