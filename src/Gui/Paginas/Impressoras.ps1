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
        if ($i.EpsonIncompleta) { $pe = New-KPilula 'Sem o software da Epson' 'Atencao'; $pe.ToolTip = 'Só o driver: frente e verso manual e nível de tinta ficam travados, e a conexão pela porta TCP/IP cai quando o IP muda. Use "Software da Epson".'; [void]$l1.Children.Add($pe) }
        if ($i.Generico) { $pg = New-KPilula 'Driver genérico' 'Atencao'; $pg.ToolTip = $(if ($i.Oficial) { "Imprime, mas sem nível de tinta nem scanner. Use ""Driver oficial"" pra trocar pelo $($i.Oficial)." } else { 'Imprime, mas sem nível de tinta nem scanner. O modelo ainda não está no catálogo do K-Bench.' }); [void]$l1.Children.Add($pg) }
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
        $botoes = @()
        $botoes += , @('Renomear', 'Muda o nome que aparece na lista de impressoras', { Invoke-KRenomearLinha $args[0].Tag })
        $botoes += , @('Teste', 'Imprime a página de teste do Windows', { $n = $args[0].Tag.Imp.Nome; Start-KTarefaGui 'Página de teste' -Fila Impressoras -Parametros @{ Nome = $n } -Script { param($Nome) Send-KPaginaTeste $Nome } })
        if (-not $i.Padrao) { $botoes += , @('Tornar padrão', 'Vira a impressora padrão deste usuário', { Set-KImpressoraPadrao $args[0].Tag.Imp.Nome | Out-Null; Update-KListaImpressorasInstaladas }) }
        if ($i.EpsonIncompleta) {
            $botoes += , @('Software da Epson', 'Abre o instalador oficial da Epson (frente e verso, nível de tinta e a porta EpsonNet Print, que acompanha o IP) e troca esta configuração pela nova, com o mesmo nome', { Start-KDriverLinha $args[0].Tag.Imp $args[0].Tag.Imp.Driver $true })
        } elseif ($i.Atualizacao) {
            $botoes += , @('Atualizar driver', "Baixa o driver $($i.VersaoNova) do site do fabricante", { Start-KDriverLinha $args[0].Tag.Imp $args[0].Tag.Imp.Driver $true })
        } elseif ($i.Oficial) {
            $botoes += , @('Driver oficial', "Troca o driver ($($i.Driver)) pelo oficial $($i.Oficial), baixado do site do fabricante", { Start-KDriverLinha $args[0].Tag.Imp $args[0].Tag.Imp.Oficial $false })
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
    Start-KTarefaGui "Driver de $($Imp.Nome)" -Fila Impressoras -Parametros @{ Nome = $Imp.Nome; Modelo = $Modelo; Forcar = $Forcar } -Script {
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
    Start-KTarefaGui "Removendo $($Imp.Nome)" -Fila Impressoras -Parametros @{ Nome = $Imp.Nome; Driver = ($r -eq 'Yes') } -Script {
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
    $l1 = New-Object Windows.Controls.WrapPanel
    $tb.Margin = '0,0,8,4'
    [void]$l1.Children.Add($tb)
    if ($Imp.Conexao -eq 'USB') { $pu = New-KPilula 'USB' 'Neutro'; $pu.VerticalAlignment = 'Center'; $pu.Margin = '0,0,6,4'; [void]$l1.Children.Add($pu) }
    if ($Imp.Driver -in 'Genérico (IPP)', 'Sem driver') {
        $pg = New-KPilula $(if ($Imp.Driver -eq 'Sem driver') { 'Sem driver' } else { 'Driver genérico' }) 'Atencao'
        $pg.ToolTip = 'Este modelo ainda não está no catálogo do K-Bench: imprime pelo driver genérico do Windows, sem nível de tinta nem scanner.'
        $pg.VerticalAlignment = 'Center'
        [void]$l1.Children.Add($pg)
    }
    [void]$sp.Children.Add($l1)
    $t2 = New-Object Windows.Controls.TextBlock
    $t2.TextWrapping = 'Wrap'; $t2.FontSize = 13; Set-KCor $t2 Foreground 'Texto2'
    $t2.Text = if ($Imp.Conexao -eq 'USB') { "$($Imp.Modelo)  ·  no cabo USB deste PC  ·  driver: $($Imp.Driver)" + $(if ($Imp.Instalada) { "`nJá configurada: $($Imp.InstaladaComo)" } else { '' }) } else {
               "$($Imp.Modelo)  ·  $($Imp.Ip)$(if ($Imp.HostFixo) { "  ·  nome na rede $($Imp.Host)" } else { '  ·  sem nome na rede: vai pelo IP' })  ·  driver: $($Imp.Driver)" +
               $(if ($Imp.NomeWsd -and $Imp.NomeWsd -ne $Imp.Modelo) { "`nNo Windows aparece como: $($Imp.NomeWsd)" } else { '' }) +
               $(if ($Imp.Instalada) { "`nJá configurada: $($Imp.InstaladaComo)" } else { '' }) }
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
        $t.Text = 'Nenhuma impressora encontrada. Confira se ela está ligada e com o cabo USB no PC, ou na mesma rede (Wi-Fi) deste PC.'
        $t.TextWrapping = 'Wrap'; Set-KCor $t Foreground 'Texto2'; $t.Margin = '0,10'
        [void]$u.PnlImpAchadas.Children.Add($t)
        return
    }
    # Novas em cima; as já configuradas neste PC ficam recolhidas no fim (misturadas confundiam)
    $novas = @($Achadas | Where-Object { -not $_.Instalada })
    $ja = @($Achadas | Where-Object Instalada)
    if (-not $novas) {
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = 'Nenhuma impressora nova: todas as que responderam já estão configuradas neste PC.'
        $t.TextWrapping = 'Wrap'; Set-KCor $t Foreground 'Texto2'; $t.Margin = '0,10'
        [void]$u.PnlImpAchadas.Children.Add($t)
    }
    $p = $true
    foreach ($a in $novas) { $l = New-KLinhaImpressora $a $p; $p = $false; [void]$u.PnlImpAchadas.Children.Add($l.Linha); $script:KLinhasImp += $l }
    if ($ja) {
        $caixa = New-Object Windows.Controls.StackPanel
        $caixa.Visibility = 'Collapsed'
        $p = $true
        foreach ($a in $ja) { $l = New-KLinhaImpressora $a $p; $p = $false; $l.Linha.Opacity = 0.75; [void]$caixa.Children.Add($l.Linha); $script:KLinhasImp += $l }
        $bt = New-Object Windows.Controls.Button
        $bt.Style = $u.Janela.FindResource('BtnMini')
        $bt.HorizontalAlignment = 'Left'; $bt.Margin = '0,12,0,4'
        $bt.Content = "Mostrar as $($ja.Count) já configurada(s) neste PC"
        $bt.ToolTip = 'Elas ficam desmarcadas; marque só se quiser adicionar de novo'
        $bt.Tag = @{ Caixa = $caixa; N = $ja.Count }
        $bt.Add_Click({
            param($s)
            $c = $s.Tag.Caixa
            $abrir = $c.Visibility -ne 'Visible'
            $c.Visibility = if ($abrir) { 'Visible' } else { 'Collapsed' }
            $s.Content = if ($abrir) { 'Esconder as já configuradas' } else { "Mostrar as $($s.Tag.N) já configurada(s) neste PC" }
        })
        [void]$u.PnlImpAchadas.Children.Add($bt)
        [void]$u.PnlImpAchadas.Children.Add($caixa)
    }
    $nUsb = @($Achadas | Where-Object Conexao -eq 'USB').Count
    $u.TxtResumoImp.Text = "$nUsb no USB  ·  $($Achadas.Count - $nUsb) na rede  ·  $(@($Achadas | Where-Object Instalada).Count) já configurada(s) neste PC"
}

function Initialize-KPaginaImpressoras {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnImpProcurar', 'BtnImpAdicionar'
    Initialize-KBarraSelecao $ui.BarSelImp { $script:KUi.PnlImpAchadas }
    $ui.NavImpressoras.Add_Checked({ Update-KListaImpressorasInstaladas })
    $ui.BtnImpProcurar.Add_Click({
        $script:KUi.PnlImpAchadas.Children.Clear()
        Start-KTarefaGui 'Procurando impressoras (USB e rede)' -Fila Impressoras -Script { @(Find-KImpressoras) } -AoConcluir {
            param($res)
            Show-KImpressorasAchadas @($res)
        }
    })
    $ui.BtnImpAdicionar.Add_Click({
        $sel = @($script:KLinhasImp | Where-Object { $_.Interruptor.IsChecked } | ForEach-Object { @{ Imp = $_.Interruptor.Tag; Nome = $_.Nome.Text.Trim() } })
        if (-not $sel) { Set-KStatus 'Marque ao menos uma impressora (Procurar impressoras primeiro)'; return }
        Start-KTarefaGui 'Adicionando impressoras' -Fila Impressoras -Parametros @{ Sel = $sel; Scanner = [bool]$script:KUi.ChkImpScanner.IsChecked } -Script {
            param($Sel, $Scanner)
            Write-KLog 'Impressoras' Titulo
            Start-KEtapas ($Sel.Count + 1) 'Impressoras'
            # USB primeiro: o assistente do fabricante instala o driver completo e as da rede reaproveitam, sem assistente
            $Sel = @($Sel | Sort-Object { if ($_.Imp.Conexao -eq 'USB') { 0 } else { 1 } })
            foreach ($s in $Sel) { Step-KEtapa $s.Nome; Add-KImpressora $s.Imp -Nome $s.Nome -Scanner $Scanner | Out-Null }
            Step-KEtapa 'Conferindo'
            @(Find-KImpressoras)
            Stop-KEtapas
        } -AoConcluir {
            param($res)
            Show-KImpressorasAchadas @($res)
            Update-KListaImpressorasInstaladas
        }
    })
}
