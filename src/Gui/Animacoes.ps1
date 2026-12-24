# ============================================================
#  Movimento: curto, só opacidade e deslocamento, uma vez por ação.
#  Respeita "Efeitos de animação" do Windows e não roda em PC sem aceleração de vídeo
#  (máquina virtual, acesso remoto). O valor final é sempre o do próprio elemento:
#  se a animação não rodar, a tela fica igual.
# ============================================================

function Test-KAnimar {
    if ($script:KSemAnimacao) { return $false }   # prévia e testes fotografam o estado final
    [Windows.SystemParameters]::ClientAreaAnimation -and ([Windows.Media.RenderCapability]::Tier -shr 16) -gt 0
}

# De → Para com espera; a saída suave é a cubic-bezier(0.2, 0.8, 0.3, 1) do padrão visual
function New-KQuadros([double]$De, [double]$Para, [int]$Ms, [int]$Espera, [bool]$Sair) {
    $an = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    $ini = [TimeSpan]::FromMilliseconds($Espera)
    [void]$an.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame $De, ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero))))
    if ($Espera) { [void]$an.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame $De, ([Windows.Media.Animation.KeyTime]::FromTimeSpan($ini)))) }
    $curva = if ($Sair) { New-Object Windows.Media.Animation.KeySpline 0.4, 0.0, 0.8, 0.4 } else { New-Object Windows.Media.Animation.KeySpline 0.2, 0.8, 0.3, 1.0 }
    [void]$an.KeyFrames.Add((New-Object Windows.Media.Animation.SplineDoubleKeyFrame $Para, ([Windows.Media.Animation.KeyTime]::FromTimeSpan($ini.Add([TimeSpan]::FromMilliseconds($Ms)))), $curva))
    # Entrando, solta o valor no fim (fica o do elemento). Saindo, segura até quem chamou tirar.
    $an.FillBehavior = if ($Sair) { 'HoldEnd' } else { 'Stop' }
    $an
}

function Start-KEntrada {
    param($Elemento, [double]$X = 0, [double]$Y = 0, [int]$Ms = 240, [int]$Espera = 0)
    if (-not $Elemento -or -not (Test-KAnimar)) { return }
    $tr = New-Object Windows.Media.TranslateTransform
    $Elemento.RenderTransform = $tr
    if ($X) { $tr.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, (New-KQuadros $X 0 $Ms $Espera $false)) }
    if ($Y) { $tr.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, (New-KQuadros $Y 0 $Ms $Espera $false)) }
    $Elemento.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-KQuadros 0 1 $Ms $Espera $false))
}

# Troca de tela: o conteúdo entra pelo lado pra onde a pessoa foi (descendo no menu, da direita)
function Start-KTrocaTela([string]$Nav, [string]$De) {
    if ($Nav -eq $De -or -not (Test-KAnimar)) { return }
    $ordem = @($script:KPaginas.Keys)
    $x = if ($ordem.IndexOf($Nav) -ge $ordem.IndexOf($De)) { 24 } else { -24 }
    $pg = $script:KUi[$script:KPaginas[$Nav]]
    $pg.UpdateLayout()   # monta antes de começar; senão a primeira abertura come a animação
    Start-KEntrada $pg.Children[0].Child $x
    Start-KEntrada $pg.Children[1] $x
}

# Um atrás do outro: 28 ms entre eles, no máximo 224 de espera
function Start-KCascata($Elementos) {
    $i = 0
    foreach ($e in $Elementos) { Start-KEntrada $e -Y 6 -Ms 260 -Espera ([Math]::Min($i, 8) * 28); $i++ }
}

# Sai pro lado e só então chama -AoFim (direto, se não houver animação)
function Start-KSaida {
    param($Elementos, [scriptblock]$AoFim)
    $els = @($Elementos | Where-Object { $_ })
    if (-not $els -or -not (Test-KAnimar)) { & $AoFim; return }
    foreach ($e in $els) {
        $tr = New-Object Windows.Media.TranslateTransform
        $e.RenderTransform = $tr
        $tr.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, (New-KQuadros 0 56 220 0 $true))
        $e.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-KQuadros 1 0 220 0 $true))
    }
    $rel = New-Object Windows.Threading.DispatcherTimer
    $rel.Interval = [TimeSpan]::FromMilliseconds(225)
    $rel.Tag = @{ Elementos = $els; AoFim = $AoFim }
    $rel.Add_Tick({
        param($s)
        $s.Stop()
        # A linha da tabela é reaproveitada: devolve ao normal antes de trocar a lista
        foreach ($e in $s.Tag.Elementos) { $e.BeginAnimation([Windows.UIElement]::OpacityProperty, $null); $e.RenderTransform = $null }
        & $s.Tag.AoFim
    })
    $rel.Start()
}

function Initialize-KAnimacoes {
    $ui = $script:KUi
    # Interruptor: a bolinha desliza. Só no clique; montar a lista não anima nada.
    $ui.Janela.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($s, $e)
        $cb = $e.OriginalSource
        if ($cb -isnot [Windows.Controls.CheckBox] -or -not (Test-KAnimar)) { return }
        $bola = $cb.Template.FindName('bola', $cb)
        if (-not $bola) { return }
        $tr = New-Object Windows.Media.TranslateTransform
        $bola.RenderTransform = $tr
        $tr.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, (New-KQuadros $(if ($cb.IsChecked) { -17 } else { 17 }) 0 150 0 $false))
    })
    $ui.PopTarefas.Add_Opened({ Start-KEntrada $script:KUi.PopTarefas.Child -Y 16 -Ms 180 })
}
