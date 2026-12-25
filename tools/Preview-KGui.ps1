# ============================================================
#  Renderiza cada página da GUI em PNG, fora da tela, com dados reais
#  (diagnósticos só de leitura). Útil pra revisar o visual sem abrir a janela.
#    powershell -STA -ExecutionPolicy Bypass -File .\tools\Preview-KGui.ps1 -Saida C:\temp\kbench
# ============================================================
param([string]$Saida = (Join-Path $env:TEMP 'kbench-preview'), [switch]$SemDados, [switch]$DriversOnline, [ValidateSet('Claro', 'Escuro')][string]$Tema = 'Escuro',
      [int]$Largura = 1200, [int]$Altura = 800, [switch]$LogAberto)

$raiz = Split-Path $PSScriptRoot
foreach ($a in Get-ChildItem (Join-Path $raiz 'src') -Recurse -Filter *.ps1 | Sort-Object FullName) { . $a.FullName }
$KXaml = Get-Content (Join-Path $raiz 'gui\MainWindow.xaml') -Raw -Encoding UTF8
New-Item -ItemType Directory -Path $Saida -Force | Out-Null
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

function Invoke-KPump {
    $f = New-Object Windows.Threading.DispatcherFrame
    [Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke('Background', [Windows.Threading.DispatcherOperationCallback]{ param($x) $x.Continue = $false; $null }, $f) | Out-Null
    [Windows.Threading.Dispatcher]::PushFrame($f)
}

# Dados (lidos antes, como as cargas em segundo plano fariam)
$diag = $null; $bat = $null; $corr = $null
if (-not $SemDados) {
    $diag = Get-KDiagnostico 6>$null
    $bat  = Get-KDiagBateriaEnergia
    $corr = @(Get-KSituacaoCorrecoes)
    $tw = @(Get-KSituacaoTweaks)
    $pr = @(Get-KSituacaoProgramas)
    Save-KIconesSites @(Get-KProgramas | ForEach-Object { Get-KDominio $_.Site })
    $apps = @(Get-KAppsInstalados); Add-KIconesApps $apps
    $atu = @(Get-KAtualizacoesWinget)
}

# Monta a janela pelo mesmo caminho da GUI (sem ShowDialog e sem as cargas em segundo plano)
$script:KSemAnimacao = $true   # fotografa o estado final
$KB.LogSink = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
$janela = New-KJanela
# A navegação dispararia as leituras em segundo plano (e o processo não terminaria até o winget acabar)
function Start-KSegundoPlano { }
$ui = $script:KUi
Set-KTema $janela $Tema
$ui.TxtVersao.Text = "K-Bench $($KB.Versao)"; $ui.TxtMaquina.Text = "PC-EXEMPLO`nWindows 11"

$ordem = @{ Critico = 0; Atencao = 1; Info = 2; OK = 3 }
if ($diag) { $script:KAchados = $diag; Show-KAchados }
if ($bat)  { $ui.DgBateria.ItemsSource = @($bat | Sort-Object { $ordem[$_.Status] }) }
if ($corr) { Update-KListaEnergia $corr }
if ($tw) { $script:KTweaksCarregados = $true; Update-KListaTweaks $tw; Complete-KDesenho 'Tweaks' }
if ($apps) { $script:KApps = $apps; $script:KAtualizacoes = $atu; Update-KListaApps }
if ($pr) { Update-KListaPacotes $pr; Complete-KDesenho 'Pacotes'; $script:KLinhasPacotes | Where-Object { $_.Interruptor.IsEnabled } | Select-Object -First 3 | ForEach-Object { $_.Interruptor.IsChecked = $true } }
if (-not $SemDados) { Update-KListaPerfis 'mc'; Update-KCartaoFabricante; $script:KDrivers = @(Get-KSituacaoDrivers -Todos -Online:$DriversOnline); $script:KDrvOnline = [bool]$DriversOnline; Show-KDrivers }
$script:KAcerLido = $true
Update-KCartaoPotenciaAcer ([pscustomobject]@{ Perfil = 'Desempenho'; Ventoinhas = 'Auto'; TempCpu = 58; TempGpu = 49; RpmCpu = 2480; RpmGpu = 2210 }) $true
$ui.PnlBateriaAcer.Visibility = 'Visible'
function Test-KAcerPotencia { $false }   # a prévia não fala com a BIOS
$ui.TxtLog.Text = "  K-Bench $($KB.Versao) | prévia`r`n`r`n===[ Diagnóstico ]===`r`n  [OK] Exemplo de linha de log`r`n  [!]  Exemplo de aviso"
Set-KLogAberto ([bool]$LogAberto)
# Barra de progresso com número, como no meio de uma tarefa
$ui.PbOcupado.Visibility = 'Visible'; $ui.PbOcupado.IsIndeterminate = $false; $ui.PbOcupado.Value = 37.5; $ui.TxtPct.Text = '37%'; $ui.TxtPct.Visibility = 'Visible'
$ui.TxtStatus.Text = 'Instalando: Google Chrome (2 de 4)  ·  Baixando  45 MB de 120 MB'

$janela.Width = $Largura; $janela.Height = $Altura; $janela.WindowStartupLocation = 'Manual'; $janela.Left = -5000; $janela.Top = 0
$janela.ShowInTaskbar = $false; $janela.ShowActivated = $false
$janela.Show()
# o fundo entra antes do primeiro quadro: sem isso a luz de fundo e o texto saem errados no PNG
$janela.Content.Background = $janela.FindResource('Fundo'); $janela.UpdateLayout(); Invoke-KPump
# A Bateria sai uma vez por aba
foreach ($pg in 'Diagnostico', 'Manutencao', 'Limpeza', 'Reparos', 'Tweaks', 'Programas', 'Pacotes', 'Drivers', 'Impressoras', 'Perfis', 'Bateria', 'BateriaCorrecoes', 'BateriaTestes') {
    if ($pg -match '^Bateria(.+)$') { $ui["RbBat$($Matches[1])"].IsChecked = $true }
    $ui["Nav$($pg -replace '^Bateria.+$', 'Bateria')"].IsChecked = $true   # a navegação da própria janela troca a página
    $janela.UpdateLayout(); Invoke-KPump; Invoke-KPump
    $c = $janela.Content
    $c.Background = $janela.FindResource('Fundo')   # sem isso o texto sobre área transparente sai apagado no PNG
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$c.ActualWidth), ([int]$c.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($c)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create((Join-Path $Saida "$pg.png")); $enc.Save($fs); $fs.Close()
    Write-Host "OK: $Saida\$pg.png"
}
$janela.Close()
