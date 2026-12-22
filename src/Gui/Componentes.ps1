# ============================================================
#  Peças da GUI montadas por código: linhas de lista com
#  interruptor, pílulas, ícones de programa, seções com cartão.
#  Cores sempre pelo nome do tema (Set-KCor), nunca fixas.
# ============================================================

# Linha de lista com interruptor (ícone opcional + título + descrição + etiquetas), separada por linha fina
function New-KLinhaInterruptor {
    param([string]$Titulo, [string]$Descricao, $Tag, [bool]$Ligado, [string]$Etiqueta, [string]$CorEtiqueta = 'Neutro', [bool]$Primeira,
          [string]$Etiqueta2, [string]$CorEtiqueta2 = 'Neutro', [string]$TextoLigar, [string]$TextoDesligar,
          [string]$Icone, [string]$Letra, [string]$Etiqueta3, [string]$CorEtiqueta3 = 'Neutro')
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Style = $script:KUi.Janela.FindResource('LinhaLista')
    $cb.Tag = $Tag
    $cb.IsChecked = $Ligado
    $cb.Resources['KInicial'] = $Ligado   # o "padrão" da barra de seleção volta pra cá
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    $l1 = New-Object Windows.Controls.WrapPanel   # etiqueta desce pra linha de baixo se não couber
    $t1 = New-Object Windows.Controls.TextBlock
    $t1.Text = $Titulo; $t1.FontWeight = 'SemiBold'; $t1.TextWrapping = 'Wrap'; $t1.Margin = '0,0,8,2'
    [void]$l1.Children.Add($t1)
    foreach ($par in @(@($Etiqueta, $CorEtiqueta), @($Etiqueta2, $CorEtiqueta2), @($Etiqueta3, $CorEtiqueta3))) {
        if ($par[0]) { [void]$l1.Children.Add((New-KPilula $par[0] $par[1])) }
    }
    # Pílula "Vai instalar / Vai desfazer" quando o interruptor sai do estado em que estava
    if ($TextoLigar -or $TextoDesligar) {
        $pend = New-KPilula ' ' 'Marca'
        $pend.Visibility = 'Collapsed'
        [void]$l1.Children.Add($pend)
        $cb.DataContext = @{ Pilula = $pend; Inicial = $Ligado; Ligar = $TextoLigar; Desligar = $TextoDesligar }
        $cb.Add_Checked({ Update-KPendente $args[0] })
        $cb.Add_Unchecked({ Update-KPendente $args[0] })
    }
    [void]$sp.Children.Add($l1)
    if ($Descricao) {
        $t2 = New-Object Windows.Controls.TextBlock
        $t2.Text = $Descricao; $t2.TextWrapping = 'Wrap'; $t2.FontSize = 13; $t2.Margin = '0,3,0,0'
        Set-KCor $t2 Foreground 'Texto2'
        [void]$sp.Children.Add($t2)
    }
    $ic = $null
    if ($Icone -or $Letra) {
        $dp = New-Object Windows.Controls.DockPanel
        $ic = New-KIconeLista $Icone $Letra
        $ic.Margin = '0,0,14,0'
        [Windows.Controls.DockPanel]::SetDock($ic, 'Left')
        [void]$dp.Children.Add($ic)
        [void]$dp.Children.Add($sp)
        $cb.Content = $dp
    } else { $cb.Content = $sp }

    $linha = New-Object Windows.Controls.Border
    if (-not $Primeira) { Set-KCor $linha BorderBrush 'Linha'; $linha.BorderThickness = '0,1,0,0' }
    $linha.Child = $cb
    @{ Linha = $linha; Interruptor = $cb; Icone = $ic }
}

function New-KPilula([string]$Texto, [string]$Cor = 'Neutro') {
    $bd = New-Object Windows.Controls.Border
    $bd.CornerRadius = 10; $bd.Padding = '8,1'; $bd.Margin = '0,0,6,2'; $bd.VerticalAlignment = 'Center'
    Set-KCor $bd Background "Pil$Cor"
    $te = New-Object Windows.Controls.TextBlock
    $te.Text = $Texto; $te.FontSize = 12; $te.FontWeight = 'SemiBold'
    Set-KCor $te Foreground "Pil${Cor}Txt"
    $bd.Child = $te
    $bd
}

function Update-KPendente($Cb) {
    $d = $Cb.DataContext
    if ($d -isnot [hashtable] -or -not $d.Pilula) { return }
    $lig = [bool]$Cb.IsChecked
    $txt = if ($lig) { $d.Ligar } else { $d.Desligar }
    $d.Pilula.Visibility = if ($lig -ne $d.Inicial -and $txt) { 'Visible' } else { 'Collapsed' }
    if ($txt) { $d.Pilula.Child.Text = $txt }
}

# Ícone de programa: a imagem por cima da inicial (a inicial só aparece sem imagem)
function New-KIconeLista([string]$Caminho, [string]$Letra, [int]$Tam = 32) {
    $g = New-Object Windows.Controls.Grid
    $g.Width = $Tam; $g.Height = $Tam; $g.VerticalAlignment = 'Center'
    $bd = New-Object Windows.Controls.Border
    $bd.CornerRadius = [math]::Round($Tam * 0.28)
    Set-KCor $bd Background 'PilNeutro'
    $tx = New-Object Windows.Controls.TextBlock
    $tx.Text = if ($Letra) { $Letra } else { '?' }
    $tx.FontWeight = 'SemiBold'; $tx.FontSize = [math]::Round($Tam * 0.45); $tx.HorizontalAlignment = 'Center'; $tx.VerticalAlignment = 'Center'
    Set-KCor $tx Foreground 'PilNeutroTxt'
    $bd.Child = $tx
    $im = New-Object Windows.Controls.Image
    $im.Width = $Tam - 4; $im.Height = $Tam - 4
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($im, 'HighQuality')
    [void]$g.Children.Add($bd); [void]$g.Children.Add($im)
    Set-KImagemIcone $g $Caminho
    $g
}

# PNG do cache de ícones já lido e congelado (um por caminho; o arquivo fica livre)
function Get-KImagem([string]$Caminho) {
    if (-not $Caminho) { return $null }
    if (-not $script:KImagens) { $script:KImagens = @{} }
    if ($script:KImagens.ContainsKey($Caminho)) { return $script:KImagens[$Caminho] }
    $bi = $null
    if (Test-Path -LiteralPath $Caminho) {
        try {
            $bi = New-Object Windows.Media.Imaging.BitmapImage
            $bi.BeginInit()
            $bi.UriSource = New-Object Uri $Caminho
            $bi.CacheOption = 'OnLoad'          # lê e solta o arquivo
            $bi.DecodePixelWidth = 64
            $bi.EndInit(); $bi.Freeze()
        } catch { $bi = $null }
    }
    $script:KImagens[$Caminho] = $bi
    $bi
}

function Set-KImagemIcone($Grid, [string]$Caminho) {
    if (-not $Grid) { return }
    $bd = $Grid.Children[0]; $im = $Grid.Children[1]
    $bi = Get-KImagem $Caminho
    if ($bi) { $im.Source = $bi }
    $bd.Visibility = if ($bi) { 'Collapsed' } else { 'Visible' }
}

# Lista com caixinha de marcar (DataGrid Extended + CheckBox ligado ao IsSelected da linha).
# Sem isto o clique seleciona a linha E alterna a caixinha (marca e desmarca na hora) e
# clicar em outra linha desmarca as demais. Aqui o clique só alterna a linha; Shift marca o intervalo.
function Enable-KSelecaoPorClique($Grade) {
    $Grade.Add_PreviewMouseLeftButtonDown({
        param($s, $e)
        $shift = [bool]([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift)
        if (Switch-KSelecaoLinha $s ($e.OriginalSource -as [Windows.DependencyObject]) $shift) { [void]$s.Focus(); $e.Handled = $true }
    })
}

# Alterna a linha onde o clique caiu. $true = tratou (o DataGrid não deve fazer mais nada).
function Switch-KSelecaoLinha($Grade, [Windows.DependencyObject]$Origem, [bool]$Shift) {
    $d = $Origem
    $linha = $null
    while ($d) {
        if ($d -is [Windows.Controls.DataGridRow]) { $linha = $d; break }
        if ($d -is [Windows.Controls.Primitives.ScrollBar] -or $d -is [Windows.Controls.Primitives.DataGridColumnHeader] -or $d -is [Windows.Controls.DataGrid]) { return $false }
        if ($d -is [Windows.Controls.Primitives.ButtonBase] -and $d -isnot [Windows.Controls.CheckBox]) { return $false }   # botão dentro da linha
        $d = if ($d -is [Windows.Media.Visual] -or $d -is [Windows.Media.Media3D.Visual3D]) { [Windows.Media.VisualTreeHelper]::GetParent($d) } else { [Windows.LogicalTreeHelper]::GetParent($d) }
    }
    if (-not $linha) { return $false }
    $item = $linha.Item
    $ancora = $Grade.Tag
    if ($Shift -and $null -ne $ancora -and $Grade.Items.Contains($ancora)) {
        $a = $Grade.Items.IndexOf($ancora); $b = $Grade.Items.IndexOf($item)
        foreach ($i in [math]::Min($a, $b)..[math]::Max($a, $b)) { $x = $Grade.Items[$i]; if (-not $Grade.SelectedItems.Contains($x)) { [void]$Grade.SelectedItems.Add($x) } }
    } else {
        if ($Grade.SelectedItems.Contains($item)) { [void]$Grade.SelectedItems.Remove($item) } else { [void]$Grade.SelectedItems.Add($item) }
        $Grade.Tag = $item
    }
    $true
}

# Linha simples (sem interruptor) com destaque no hover
function New-KLinhaSimples($Conteudo, [bool]$Primeira) {
    $dentro = New-Object Windows.Controls.Border
    $dentro.CornerRadius = 14; $dentro.Padding = '10,10'; $dentro.Margin = '-10,2'
    $dentro.Background = [Windows.Media.Brushes]::Transparent
    $dentro.Child = $Conteudo
    $dentro.Add_MouseEnter({ Set-KCor $args[0] Background 'Hover' })
    $dentro.Add_MouseLeave({ $args[0].Background = [Windows.Media.Brushes]::Transparent })
    $linha = New-Object Windows.Controls.Border
    if (-not $Primeira) { Set-KCor $linha BorderBrush 'Linha'; $linha.BorderThickness = '0,1,0,0' }
    $linha.Child = $dentro
    $linha
}

# Título de seção + cartão (devolve o StackPanel de dentro do cartão)
function Add-KSecaoCartao($Painel, [string]$Titulo, [string]$Padding = '16,4') {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Titulo.ToUpper(); $t.Style = $script:KUi.Janela.FindResource('Secao')
    [void]$Painel.Children.Add($t)
    $c = New-Object Windows.Controls.Border
    $c.Style = $script:KUi.Janela.FindResource('Cartao'); $c.Padding = $Padding; $c.Margin = '0,0,0,18'
    $sp = New-Object Windows.Controls.StackPanel
    $c.Child = $sp
    [void]$Painel.Children.Add($c)
    @{ Titulo = $t; Cartao = $c; Painel = $sp }
}

function Set-KContagem {
    param($Achados, [string]$Prefixo = 'TxtNum')
    $u = $script:KUi
    $u["${Prefixo}Crit"].Text = @($Achados | Where-Object Status -eq 'Critico').Count
    $u["${Prefixo}Aten"].Text = @($Achados | Where-Object Status -eq 'Atencao').Count
    $u["${Prefixo}Ok"].Text   = @($Achados | Where-Object Status -eq 'OK').Count
}

# Pergunta com Sim/Não (ou Sim/Não/Cancelar); devolve 'Yes', 'No' ou 'Cancel'
function Confirm-KGui([string]$Mensagem, [string]$Titulo = 'K-Bench', [string]$Botoes = 'YesNo', [string]$Icone = 'Question') {
    "$([Windows.MessageBox]::Show($script:KUi.Janela, $Mensagem, $Titulo, $Botoes, $Icone))"
}

# "- A\n- B\n- e mais 3"
function Format-KListaCurta([string[]]$Itens, [int]$Max = 15) {
    $s = "- $(($Itens | Select-Object -First $Max) -join "`n- ")"
    if ($Itens.Count -gt $Max) { $s += "`n- e mais $($Itens.Count - $Max)" }
    $s
}

function Set-KStatus([string]$Texto) { $script:KUi.TxtStatus.Text = $Texto }

# ── Barra padrão das listas de marcar ──────────────────────────
# "Marcar tudo · Desmarcar tudo" (e, se houver, um botão que volta ao que o K-Bench sugeriu).
# -Itens devolve os painéis com as linhas (ou uma DataGrid). Só mexe no que está habilitado e
# aparecendo: respeita o filtro e não toca no que já está instalado/travado.
function Get-KCaixasMarcar($Paineis, [bool]$MesmoEscondidas) {
    $fila = New-Object System.Collections.Generic.Queue[object]
    foreach ($p in @($Paineis)) { if ($p) { $fila.Enqueue($p) } }
    while ($fila.Count) {
        $n = $fila.Dequeue()
        if ($n -is [Windows.Controls.CheckBox]) { if ($n.IsEnabled -and ($MesmoEscondidas -or $n.IsVisible)) { $n }; continue }
        if ($n -is [Windows.DependencyObject]) { foreach ($f in [Windows.LogicalTreeHelper]::GetChildren($n)) { if ($f -is [Windows.DependencyObject]) { $fila.Enqueue($f) } } }
    }
}

function Initialize-KBarraSelecao {
    param([Parameter(Mandatory)]$Barra, [Parameter(Mandatory)][scriptblock]$Itens, [string]$TextoPadrao, [string]$DicaPadrao, [scriptblock]$Depois,
          [scriptblock]$FiltroGrade)   # DataGrid: quais linhas o "Marcar tudo" pega (ex.: só as que têm atualização)
    $Barra.Children.Clear()
    $botoes = @(@('Marcar tudo', 'Tudo', 'Marca tudo o que está aparecendo'), @('Desmarcar tudo', 'Nada', ''))
    if ($TextoPadrao) { $botoes += , @($TextoPadrao, 'Padrao', $DicaPadrao) }
    foreach ($b in $botoes) {
        $bt = New-Object Windows.Controls.Button
        $bt.Style = $script:KUi.Janela.FindResource('BtnMini'); $bt.Content = $b[0]; $bt.Margin = '0,0,6,0'
        if ($b[2]) { $bt.ToolTip = $b[2] }
        $bt.Tag = @{ Itens = $Itens; Modo = $b[1]; Depois = $Depois; Filtro = $FiltroGrade }
        $bt.Add_Click({
            $t = $args[0].Tag
            $alvo = & $t.Itens
            if ($alvo -is [Windows.Controls.DataGrid]) {
                if ($t.Modo -ne 'Tudo') { $alvo.UnselectAll() }
                elseif (-not $t.Filtro) { $alvo.SelectAll() }
                else { foreach ($i in @($alvo.Items)) { if (& $t.Filtro $i) { [void]$alvo.SelectedItems.Add($i) } } }
            } else {
                # Desmarcar pega também o que o filtro escondeu; marcar, só o que está aparecendo
                foreach ($c in Get-KCaixasMarcar $alvo ($t.Modo -eq 'Nada')) {
                    $c.IsChecked = switch ($t.Modo) { 'Tudo' { $true } 'Nada' { $false } default { [bool]$c.Resources['KInicial'] } }
                }
            }
            if ($t.Depois) { & $t.Depois $t.Modo }
        })
        [void]$Barra.Children.Add($bt)
    }
}

# ── Lista grande desenhada em pedaços ──────────────────────────
# Montar 100 linhas de uma vez trava a janela por mais de 1 s. Aqui o começo sai na hora (o que cabe na tela)
# e o resto entra aos poucos, sempre depois de clique, rolagem e pintura (prioridade Background).
#  -Cada recebe (item, $Estado); -Fim recebe ($Estado) quando acaba. Chamar de novo com a mesma chave recomeça.
#  Quem precisa da lista inteira (filtro, marcar tudo, aplicar) chama Complete-KDesenho antes.
function Start-KDesenho {
    param([Parameter(Mandatory)][string]$Chave, [object[]]$Itens = @(), [Parameter(Mandatory)][scriptblock]$Cada, [hashtable]$Estado = @{}, [scriptblock]$Fim, [int]$InicioMs = 90)
    if (-not $script:KDesenhos) { $script:KDesenhos = @{} }
    $script:KDesenhos[$Chave] = @{ Itens = @($Itens); I = 0; Cada = $Cada; Estado = $Estado; Fim = $Fim; Marca = [guid]::NewGuid() }
    Step-KDesenho $Chave $InicioMs
    Send-KDesenho $Chave
}

function Step-KDesenho([string]$Chave, [int]$Ms) {
    $d = $script:KDesenhos[$Chave]
    if (-not $d) { return }
    $rel = [Diagnostics.Stopwatch]::StartNew()
    while ($d.I -lt $d.Itens.Count) {
        $item = $d.Itens[$d.I]; $d.I++
        & $d.Cada $item $d.Estado
        if ($Ms -gt 0 -and $rel.ElapsedMilliseconds -ge $Ms) { break }
    }
    if ($d.I -ge $d.Itens.Count) { $script:KDesenhos.Remove($Chave); if ($d.Fim) { & $d.Fim $d.Estado } }
}

function Send-KDesenho([string]$Chave) {
    $d = $script:KDesenhos[$Chave]
    if (-not $d) { return }
    $acao = [Windows.Threading.DispatcherOperationCallback]{
        param($x)
        # Recomeçou nesse meio-tempo: este pedaço não vale mais
        if ($script:KDesenhos[$x[0]] -and $script:KDesenhos[$x[0]].Marca -eq $x[1]) { Step-KDesenho $x[0] 20; Send-KDesenho $x[0] }
        $null
    }
    [void]$script:KUi.Janela.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, $acao, @($Chave, $d.Marca))
}

function Complete-KDesenho([string]$Chave) {
    if ($script:KDesenhos -and $script:KDesenhos[$Chave]) { Step-KDesenho $Chave 0 }
}
