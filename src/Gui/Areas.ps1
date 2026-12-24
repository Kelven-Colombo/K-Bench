# ============================================================
#  Uma cor por área (página). Cada página e cada item do menu guarda
#  as próprias cores, com os mesmos nomes de Tema.ps1: navegar não
#  repinta as listas, só o fundo, o log e a barra de status.
#  Situação (crítico, atenção, ok) não muda de cor entre áreas.
# ============================================================

# As duas pontas do degradê; texto branco precisa de 4,5:1 nas duas (tem teste)
function Get-KAreas { [ordered]@{
    NavDiagnostico = '#1D5FD6', '#0A7AA9'; NavManutencao = '#7130D8', '#A438C9'; NavLimpeza = '#0A6C86', '#2A6FC4'
    NavReparos = '#C0265A', '#C5483A'; NavTweaks = '#4B44D6', '#6F5AE0'; NavProgramas = '#B01F86', '#CD3D66'
    NavPacotes = '#03679A', '#0B78A8'; NavDrivers = '#8B2AA6', '#C0378C'; NavImpressoras = '#A04A0C', '#B05F0A'
    NavPerfis = '#3A4FC9', '#8247D6'; NavBateria = '#0B756C', '#0A7A91'
} }

# Mistura em OKLab, igual ao color-mix do CSS: $Parte (0 a 1) de $A com o resto de $B
function Get-KMistura([string]$A, [double]$Parte, [string]$B) {
    $lab = foreach ($h in $A, $B) {
        $c = foreach ($i in 1, 3, 5) { $v = [Convert]::ToInt32($h.Substring($i, 2), 16) / 255; if ($v -le 0.04045) { $v / 12.92 } else { [Math]::Pow(($v + 0.055) / 1.055, 2.4) } }
        $l = [Math]::Pow(0.4122214708 * $c[0] + 0.5363325363 * $c[1] + 0.0514459929 * $c[2], 1 / 3)
        $m = [Math]::Pow(0.2119034982 * $c[0] + 0.6806995451 * $c[1] + 0.1073969566 * $c[2], 1 / 3)
        $s = [Math]::Pow(0.0883024619 * $c[0] + 0.2817188376 * $c[1] + 0.6299787005 * $c[2], 1 / 3)
        , @((0.2104542553 * $l + 0.7936177850 * $m - 0.0040720468 * $s), (1.9779984951 * $l - 2.4285922050 * $m + 0.4505937099 * $s), (0.0259040371 * $l + 0.7827717662 * $m - 0.8086757660 * $s))
    }
    $x = foreach ($i in 0, 1, 2) { $lab[0][$i] * $Parte + $lab[1][$i] * (1 - $Parte) }
    $l = [Math]::Pow($x[0] + 0.3963377774 * $x[1] + 0.2158037573 * $x[2], 3)
    $m = [Math]::Pow($x[0] - 0.1055613458 * $x[1] - 0.0638541728 * $x[2], 3)
    $s = [Math]::Pow($x[0] - 0.0894841775 * $x[1] - 1.2914855480 * $x[2], 3)
    $rgb = foreach ($v in (4.0767416621 * $l - 3.3077115913 * $m + 0.2309699292 * $s), (-1.2684380046 * $l + 2.6097574011 * $m - 0.3413193965 * $s), (-0.0041960863 * $l - 0.7034186147 * $m + 1.7076147010 * $s)) {
        $v = if ($v -le 0.0031308) { 12.92 * $v } else { 1.055 * [Math]::Pow($v, 1 / 2.4) - 0.055 }
        [int][Math]::Round([Math]::Min(1.0, [Math]::Max(0.0, [double]$v)) * 255)
    }
    '#{0:X2}{1:X2}{2:X2}' -f $rgb[0], $rgb[1], $rgb[2]
}

# Mesmos nomes de Tema.ps1, puxados pra cor da área
function Get-KCoresArea([string]$A, [string]$B, [bool]$Claro) {
    $w = '#FFFFFF'; $n = '#0B1020'
    $r = @{ Topo = "$A/$B"; Fio = "$A|$B"; Principal = "$(Get-KMistura $A 0.91 $w)>$A"; Sombra = $A }
    if ($Claro) {
        $r.Fundo = Get-KMistura $A 0.05 '#FAFBFE'; $r.Borda = Get-KMistura $A 0.13 '#E1E5EE'; $r.Linha = $r.Borda
        $r.SegFundo = Get-KMistura $A 0.08 '#E8ECF5'; $r.Acento = $A; $r.FundoCartao = $w; $r.Elevado = $w; $r.Console = $w
        $r.Hover = Get-KMistura $A 0.15 $w; $r.Foco = Get-KMistura $A 0.74 $w
        $r.LigadoFundo = Get-KMistura $A 0.07 $w; $r.LigadoBorda = $A; $r.LigadoTexto = Get-KMistura $A 0.66 $n
        $r.Luz1 = "(#21$($A.Substring(1)))"; $r.Luz2 = "(#1A$($B.Substring(1)))"
    } else {
        $r.Fundo = Get-KMistura $A 0.11 '#090D18'; $r.Borda = Get-KMistura $A 0.28 '#38446A'
        $r.FundoCartao = Get-KMistura $A 0.12 '#182038'; $r.SegFundo = $r.FundoCartao; $r.Elevado = Get-KMistura $A 0.2 '#212B47'
        $r.Console = Get-KMistura $A 0.08 '#0D1526'; $r.Acento = Get-KMistura $A 0.8 $w
        $r.Hover = Get-KMistura $A 0.66 $n; $r.Foco = Get-KMistura $A 0.46 $w
        $r.LigadoFundo = Get-KMistura $A 0.34 '#121A30'; $r.LigadoBorda = $r.Foco; $r.LigadoTexto = Get-KMistura $A 0.14 $w
        $r.Luz1 = "(#42$($A.Substring(1)))"; $r.Luz2 = "(#1F$($B.Substring(1)))"
    }
    $r
}

function Set-KPinceis($Elemento, $Cores) {
    foreach ($k in $Cores.Keys) {
        $Elemento.Resources[$k] = if ($Cores[$k] -is [string]) { (New-KPincel $Cores[$k]).PSObject.BaseObject } else { $Cores[$k] }
    }
}

# Troca de tema: pinta o menu e a página aberta. As outras páginas esperam a vez (a janela abre mais rápido).
function Set-KAreasTema([bool]$Claro) {
    $ui = $script:KUi; $areas = Get-KAreas
    $script:KAreasProntas = @{}; $script:KAreasClaro = $Claro
    foreach ($nav in $areas.Keys) {
        $a, $b = $areas[$nav]
        Set-KPinceis $ui[$nav] @{ ItemArea = "$a/$b"; ItemIcone = (Get-KMistura $a 0.48 '#FFFFFF') }
    }
    Set-KAreaAberta ($areas.Keys | Where-Object { $ui[$_].IsChecked } | Select-Object -First 1)
}

# Cores da página na primeira vez que ela abre neste tema; depois, só o fundo, o log e a barra de status
function Set-KAreaAberta([string]$Nav) {
    $ui = $script:KUi; $a, $b = (Get-KAreas)[$Nav]
    if (-not $script:KAreasProntas[$Nav]) {
        $cores = Get-KCoresArea $a $b $script:KAreasClaro; $p = @{}
        foreach ($k in $cores.Keys) { $p[$k] = (New-KPincel $cores[$k]).PSObject.BaseObject }
        $script:KAreasProntas[$Nav] = $p
        Set-KPinceis $ui[$Nav -replace '^Nav', 'Pg'] $p
    }
    foreach ($e in 'FundoArea', 'LogArea', 'StatusArea') { Set-KPinceis $ui[$e] $script:KAreasProntas[$Nav] }
}
