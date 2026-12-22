# ============================================================
#  O que o WinUtil (Chris Titus) tem de ajuste e o K-Bench ainda não.
#  Baixa a lista atual dele e compara: ajuste novo, e valor do registro
#  novo dentro de um ajuste que já existe aqui. Só lê; não muda nada.
#    powershell -ExecutionPolicy Bypass -File .\tools\Compare-KWinutil.ps1 [-Arquivo tweaks.json] [-Valores]
#  Rode antes de cada versão: achou novidade boa, entra no catálogo e no mapa abaixo.
# ============================================================
param([string]$Arquivo, [switch]$Valores)

$raiz = Split-Path $PSScriptRoot
foreach ($a in Get-ChildItem (Join-Path $raiz 'src') -Recurse -Filter *.ps1 | Sort-Object FullName) { . $a.FullName }

# Ajuste do WinUtil → o que faz o mesmo aqui (Id do ajuste) ou por que ficou de fora ('-' + motivo)
$mapa = @{
    WPFTweaksActivity = 'Atividades'; WPFTweaksHiber = 'SemHibernacao'; WPFTweaksWidget = 'Widgets'; WPFTweaksRevertStartMenu = 'IniciarAnterior'
    WPFTweaksDisableStoreSearch = 'LojaPesquisa'; WPFTweaksLocation = 'Localizacao'; WPFTweaksServices = 'ServicosManual'; WPFTweaksSvcHostSplitting = 'SvchostJunto'
    WPFTweaksBraveDebloat = 'BraveLimpo'; WPFTweaksDisableWarningForUnsignedRdp = 'RdpSemAviso'; WPFTweaksEdgeDebloat = 'EdgeLimpo'
    WPFTweaksConsumerFeatures = 'Anuncios'; WPFTweaksTelemetry = 'Telemetria'; WPFTweaksDeliveryOptimization = 'EntregaP2P'
    WPFTweaksRemoveEdge = '- decisão do projeto: o Edge fica, só que quieto (WebView2 e Windows Update dependem dele)'
    WPFTweaksDisableBitLocker = 'SemBitLocker'; WPFTweaksUTC = 'HoraUtc'; WPFTweaksRemoveOneDrive = 'RemoverOneDrive'; WPFTweaksRemoveHomeAndGallery = 'SemInicioGaleria'
    WPFTweaksDisplay = 'VisualLeve'; WPFTweaksReservedStorage = 'ArmazenamentoReservado'; WPFTweaksRestorePoint = '- o K-Bench cria o ponto sozinho antes de mexer'
    WPFTweaksEndTaskOnTaskbar = 'EncerrarTarefa'; WPFTweaksStorage = '- o K-Bench faz o contrário: liga o Sensor de Armazenamento (SensorArmazenamento)'
    WPFTweaksWindowsAI = 'IaApps'; WPFTweaksWPBT = 'SemWpbt'; WPFTweaksPreventDeviceMetadataFromNetwork = 'AppsAcompanhantes'
    WPFTweaksRazerBlock = 'BloquearLogiRazer'; WPFTweaksLogiBlock = 'BloquearLogiRazer'; WPFTweaksDisableNotifications = 'SemNotificacoes'
    WPFTweaksBlockAdobeNet = '- bloquear a ativação da Adobe não é papel de ferramenta de técnico'; WPFTweaksRightClickMenu = 'MenuAntigo'
    WPFTweaksDiskCleanup = '- aba Limpeza'; WPFTweaksDeleteTempFiles = '- aba Limpeza'; WPFTweaksIPv46 = 'PreferirIPv4'; WPFTweaksTeredo = 'SemTeredo'
    WPFTweaksDisableSearchIndexing = 'SemIndexacao'; WPFTweaksDisableIPv6 = 'SemIPv6'; WPFTweaksDisableBGapps = 'AppsSegundoPlano'; WPFTweaksDisableExplorerAutoDiscovery = 'TipoPasta'
    WPFToggleDetailedBSoD = 'TelaAzulDetalhada'; WPFToggleBatteryPercentage = 'BateriaPorcento'; WPFToggleDarkMode = 'ModoEscuro'; WPFToggleShowExt = 'Extensoes'
    WPFToggleHiddenFiles = 'Ocultos'; WPFToggleVerboseLogon = 'LogonDetalhado'; WPFToggleNewOutlook = 'OutlookClassico'; WPFToggleScrollbars = 'BarrasRolagem'
    WPFMultiplaneOverlay = 'SemMpo'; WPFToggleMouseAcceleration = 'MouseSemAceleracao'; WPFToggleNumLock = 'NumLock'; WPFToggleWindowSnapping = 'SemEncaixe'
    WPFToggleStandbyFix = '- aba Bateria (hibernar após 1 h resolve o mesmo sem cortar a rede)'; WPFToggleS3Sleep = 'SuspensaoS3'; WPFToggleHideSettingsHome = 'SemInicioConfiguracoes'
    WPFToggleBingSearch = 'BingIniciar'; WPFToggleLoginBlur = 'LogonSemDesfoque'; WPFToggleDisableLockscreen = 'SemTelaBloqueio'; WPFToggleStartMenuRecommendations = 'IniciarSemRecomendacoes'
    WPFToggleStickyKeys = 'SemTeclasAderencia'; WPFToggleTaskbarAlignment = 'BarraEsquerda'; WPFToggleTaskbarSearch = 'PesquisaIcone'; WPFToggleTaskView = 'SemVisaoTarefas'
    WPFToggleGameMode = 'ModoJogo'; WPFToggleLongPaths = 'CaminhosLongos'; WPFOOSUbutton = '- programa de terceiro (O&O ShutUp); os ajustes dele que importam já estão aqui'
    WPFchangedns = '- cartão DNS da aba Otimizar'; WPFAddUltPerf = 'DesempenhoMaximo'; WPFRemoveUltPerf = 'DesempenhoMaximo'
}

if ($Arquivo) { $txt = [IO.File]::ReadAllText($Arquivo) }
else {
    [Net.ServicePointManager]::SecurityProtocol = 'Tls12'
    $w = New-Object Net.WebClient; $w.Encoding = [Text.Encoding]::UTF8
    $txt = $w.DownloadString('https://raw.githubusercontent.com/ChrisTitusTech/winutil/main/config/tweaks.json')
}
# O arquivo deles tem quebra de linha crua dentro de textos, que o leitor de JSON recusa: escapa antes
$txt = [regex]::Replace($txt.TrimStart([char]0xFEFF), '"(?:[^"\\]|\\.)*"', { param($m) $m.Value -replace "`r", '' -replace "`n", '\n' -replace "`t", '\t' }, 'Singleline')
$lista = ($txt | ConvertFrom-Json).PSObject.Properties
$ids = @{}; $temos = @{}
foreach ($t in Get-KTweaks) { $ids[$t.Id] = $t; foreach ($x in $t.Acoes) { if ($x.T -eq 'reg') { $temos["$($x.K)|$($x.N)".ToLowerInvariant()] = $t.Id } } }

$novos = 0; $quebrados = 0
foreach ($p in $lista) {
    $destino = $mapa[$p.Name]
    if (-not $destino) { $novos++; Write-Host "  NOVO      $($p.Name)  -  $($p.Value.Content)" -ForegroundColor Yellow; Write-Host "            $($p.Value.Description)" -ForegroundColor DarkGray; continue }
    if ($destino -notlike '-*' -and -not $ids.ContainsKey($destino)) { $quebrados++; Write-Host "  SEM PAR   $($p.Name) aponta pro ajuste '$destino', que não existe mais" -ForegroundColor Red; continue }
    if (-not $Valores -or $destino -like '-*') { continue }
    foreach ($r in @($p.Value.registry | Where-Object { $_ })) {
        $nome = if ($r.Name -eq '(Default)') { '' } else { $r.Name }
        if (-not $temos.ContainsKey("$($r.Path)|$nome".ToLowerInvariant())) { Write-Host "  valor     $destino  $($r.Path)  $($r.Name) = $($r.Value)" -ForegroundColor DarkCyan }
    }
}
$sumiu = @($mapa.Keys | Where-Object { $_ -notin @($lista | ForEach-Object Name) })
if ($sumiu) { Write-Host "  O WinUtil tirou: $($sumiu -join ', ')" -ForegroundColor DarkGray }
Write-Host "`n$(@($lista).Count) ajustes no WinUtil, $($ids.Count) no K-Bench. $(if ($novos) { "$novos novidade(s) pra avaliar" } else { 'Nenhuma novidade' })." -ForegroundColor Cyan
exit $quebrados
