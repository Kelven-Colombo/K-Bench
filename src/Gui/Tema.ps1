# ============================================================
#  Tema da GUI: TODAS as cores ficam aqui (claro e escuro).
#  O XAML e o Gui.ps1 usam só os nomes (DynamicResource), então
#  trocar o tema com a janela aberta muda tudo na hora.
# ============================================================

function Get-KCoresTema([bool]$Claro) {
    # nome = escuro, claro. "A>B" é degradê vertical, "A/B" na diagonal, "A|B" na horizontal; "(A)" é luz radial.
    $t = [ordered]@{
        # Superfícies
        Fundo        = '#0A101D', '#F4F6FB'
        FundoCartao  = '#1A2440', '#FFFFFF'
        Elevado      = '#273354', '#FFFFFF'
        Borda        = '#3C4A73', '#DBE1EC'
        Linha        = '#1AFFFFFF', '#DBE1EC'
        SegFundo     = '#1A2440', '#E4E9F3'
        Console      = '#0D1526', '#FFFFFF'
        Trilho       = '#6C7DAB', '#8592AB'
        Polegar      = '#3C4A73', '#B4BFD2'
        Luz1         = '(#423668D6)', '(#295B86E5)'
        Luz2         = '(#174CC9F0)', '(#1A4CC9F0)'
        # Textos
        Texto        = '#E9EDF5', '#101828'
        Texto2       = '#C2CAD9', '#47536B'
        Texto3       = '#A6B3CB', '#606D86'
        # Marca e estados
        Acento       = '#3668D6', '#2753B8'
        Principal    = '#3668D6>#2753B8', '#3668D6>#2753B8'
        PrincipalTexto = '#FFFFFF', '#FFFFFF'
        Topo         = '#3668D6', '#2753B8'   # aba ligada: cheia da área
        TopoFundo    = '#0D1526', '#FFFFFF'   # cabeçalho e barra de título: lisos, iguais em toda área
        Fio          = '#3668D6', '#2753B8'   # a cor da área embaixo do cabeçalho
        Sombra       = '#2753B8', '#2753B8'
        Hover        = '#1A3373', '#DBE6FD'
        Foco         = '#4CC9F0', '#5B86E5'
        LigadoFundo  = '#10263F', '#EFF4FF'
        LigadoBorda  = '#4CC9F0', '#2753B8'
        LigadoTexto  = '#D9F4FD', '#1A3373'
        DicaFundo    = '#273354', '#FFFFFF'
        DicaTexto    = '#E9EDF5', '#101828'
        # Situação (números grandes e texto)
        Vermelho     = '#FF6B72', '#C10007'
        Laranja      = '#FFB900', '#7B3306'
        Verde        = '#00BC7D', '#006045'
        # Pílulas (fundo e texto)
        PilErro      = '#2EFB2C36', '#FFE2E2'
        PilErroTxt   = '#FFC9C9', '#9F0712'
        PilAtencao   = '#2EFFB900', '#FEF3C6'
        PilAtencaoTxt = '#FEE685', '#7B3306'
        PilOk        = '#2E00BC7D', '#D0FAE5'
        PilOkTxt     = '#A4F4CF', '#006045'
        PilNeutro    = '#3C4A73', '#E9EDF5'
        PilNeutroTxt = '#E9EDF5', '#47536B'
        PilMarca     = '#155DFC', '#DBEAFE'
        PilMarcaTxt  = '#FFFFFF', '#1C398E'
        PilRoxo      = '#A800B7', '#FAE8FF'
        PilRoxoTxt   = '#FFFFFF', '#721378'
        # Menu lateral: escuro nos dois temas
        Lado         = '#0D1526>#0A101E', '#16244C>#0F1A39'
        LadoTexto    = '#A6FFFFFF', '#A6FFFFFF'
        LadoForte    = '#FFFFFF', '#FFFFFF'
        LadoHover    = '#14FFFFFF', '#14FFFFFF'
    }
    $r = @{}
    foreach ($k in $t.Keys) { $r[$k] = $t[$k][[int]$Claro] }
    $r
}

function New-KPincel([string]$Valor) {
    $cor = { param($x) [Windows.Media.ColorConverter]::ConvertFromString($x) }
    if ($Valor -match '^\((.+)\)$') {
        $c = & $cor $Matches[1]
        $p = New-Object Windows.Media.RadialGradientBrush $c, ([Windows.Media.Color]::FromArgb(0, $c.R, $c.G, $c.B))
    } elseif ($Valor -match '^(.+)/(.+)$') {
        $p = New-Object Windows.Media.LinearGradientBrush (& $cor $Matches[1]), (& $cor $Matches[2]), (New-Object Windows.Point 0, 0), (New-Object Windows.Point 1, 1)
    } elseif ($Valor -match '^(.+)\|(.+)$') {
        $p = New-Object Windows.Media.LinearGradientBrush (& $cor $Matches[1]), (& $cor $Matches[2]), 0
    } elseif ($Valor -match '^(.+)>(.+)$') {
        $p = New-Object Windows.Media.LinearGradientBrush (& $cor $Matches[1]), (& $cor $Matches[2]), 90
    } else {
        $p = New-Object Windows.Media.SolidColorBrush (& $cor $Valor)
    }
    $p.Freeze()
    $p
}

# Preferência salva: Sistema (padrão), Claro ou Escuro
function Get-KTemaEscolhido {
    $arq = Join-Path $KB.Raiz 'estado\tema.txt'
    $v = try { "$(Get-Content -LiteralPath $arq -TotalCount 1 -ErrorAction Stop)".Trim() } catch { '' }
    if ($v -in 'Claro', 'Escuro') { $v } else { 'Sistema' }
}

function Save-KTemaEscolhido([string]$Tema) {
    try {
        $dir = Join-Path $KB.Raiz 'estado'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $dir 'tema.txt') -Value $Tema -Encoding UTF8
    } catch { Write-KLog "Não deu pra guardar o tema: $($_.Exception.Message)" Aviso }
}

function Test-KTemaClaro([string]$Tema) {
    if ($Tema -ne 'Sistema') { return ($Tema -eq 'Claro') }
    try { (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1 } catch { $false }
}

function Set-KTema($Janela, [string]$Tema) {
    $claro = Test-KTemaClaro $Tema
    $cores = Get-KCoresTema $claro
    foreach ($k in $cores.Keys) { $Janela.Resources[$k] = (New-KPincel $cores[$k]).PSObject.BaseObject }
    Set-KAreasTema $claro
    $script:KTemaAtual = @{ Tema = $Tema; Claro = $claro }
    Set-KBarraTitulo $Janela
    if ($script:KUi.TxtTema) { $script:KUi.TxtTema.Text = "Tema: $($Tema.ToLower())" }
}

# Barra de título clara ou escura como o tema (Windows 10 20H1+/11) e na cor do cabeçalho (Windows 11)
function Set-KBarraTitulo($Janela) {
    try {
        $h = (New-Object Windows.Interop.WindowInteropHelper $Janela).Handle
        if ($h -eq [IntPtr]::Zero) { return }
        if (-not ('KBench.Dwm' -as [type])) {
            Add-Type -Namespace KBench -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);'
        }
        $claro = [bool]$script:KTemaAtual.Claro
        $v = [int](-not $claro); [void][KBench.Dwm]::DwmSetWindowAttribute($h, 20, [ref]$v, 4)
        $c = [Windows.Media.ColorConverter]::ConvertFromString((Get-KCoresTema $claro).TopoFundo)
        $bgr = [int]$c.R + 256 * [int]$c.G + 65536 * [int]$c.B
        [void][KBench.Dwm]::DwmSetWindowAttribute($h, 35, [ref]$bgr, 4)
    } catch {}
}

# Liga uma propriedade a uma cor do tema (acompanha a troca de tema)
function Set-KCor($Elemento, [string]$Propriedade, [string]$Nome) {
    # A procura por reflexão é a parte cara e a lista grande pede centenas de vezes: guarda por tipo
    if (-not $script:KPropsCor) { $script:KPropsCor = @{} }
    $tipo = $Elemento.GetType()
    $ch = "$($tipo.FullName)|$Propriedade"
    $dp = $script:KPropsCor[$ch]
    if (-not $dp) { $dp = $script:KPropsCor[$ch] = $tipo.GetField("${Propriedade}Property", [Reflection.BindingFlags]'Public, Static, FlattenHierarchy').GetValue($null) }
    $Elemento.SetResourceReference($dp, $Nome)
}
