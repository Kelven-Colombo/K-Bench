# ============================================================
#  Catálogo de tweaks, segunda parte: sistema, rede, IA, navegadores,
#  menu Iniciar e o que o WinUtil tem e faltava aqui. Mesmos campos e
#  níveis do Catalogo.ps1 (Get-KTweaks junta os dois).
#  Pra saber se saiu novidade no WinUtil: tools\Compare-KWinutil.ps1.
# ============================================================

function Get-KTweaksExtras {
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    $edge = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    $brave = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'
    $chrome = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
    $wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $politicas = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies'
    $r = { param($K, $N, $V, $Tipo = 'DWord') @{ T = 'reg'; K = $K; N = $N; V = $V; Tipo = $Tipo } }
    $exp = 'Explorer e barra de tarefas'; $ia = 'Anúncios, IA e sugestões'; $priv = 'Privacidade e telemetria'
    $nav = 'Navegadores'; $des = 'Desempenho'; $sis = 'Sistema'; $rede = 'Rede'

    @(
        # ── Explorer, barra e Iniciar ──
        [pscustomobject]@{ Id = 'TipoPasta'; Categoria = $exp; Nivel = 'Recomendado'; Explorer = $true
            Nome = 'Explorer sem adivinhar o tipo da pasta'
            Descricao = 'O Explorer para de ler todos os arquivos pra decidir se a pasta é de fotos ou vídeos. Downloads e pastas grandes abrem bem mais rápido.'
            Acoes = @(& $r 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell' 'FolderType' 'NotSpecified' 'String') }
        [pscustomobject]@{ Id = 'SemInicioGaleria'; Categoria = $exp; Nivel = 'Preferência'; Explorer = $true; MinBuild = 22000
            Nome = 'Explorer sem "Início" e "Galeria"'
            Descricao = 'Tira os dois atalhos da lateral do Explorer.'
            Acoes = @(
                & $r 'HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}' 'System.IsPinnedToNameSpaceTree' 0
                & $r 'HKCU:\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}' 'System.IsPinnedToNameSpaceTree' 0) }
        [pscustomobject]@{ Id = 'BateriaPorcento'; Categoria = $exp; Nivel = 'Preferência'; Explorer = $true; MinBuild = 26100; SoBateria = $true
            Nome = 'Porcentagem da bateria na barra'
            Descricao = 'Mostra o número ao lado do ícone, sem passar o mouse (Windows 11 24H2 atualizado).'
            Acoes = @(& $r $adv 'IsBatteryPercentageEnabled' 1) }
        [pscustomobject]@{ Id = 'IniciarSemRecomendacoes'; Categoria = $exp; Nivel = 'Preferência'; Explorer = $true; MinBuild = 22000
            Nome = 'Iniciar sem a área "Recomendações"'
            Descricao = 'O menu Iniciar fica só com os apps fixados.'
            Acoes = @(
                & $r 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Start' 'HideRecommendedSection' 1
                & $r 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Education' 'IsEducationEnvironment' 1
                & $r 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' 'HideRecommendedSection' 1) }
        [pscustomobject]@{ Id = 'IniciarAnterior'; Categoria = $exp; Nivel = 'Preferência'; MinBuild = 26100
            Nome = 'Menu Iniciar com o layout anterior'
            Descricao = 'Volta o Iniciar de antes da reforma de 2025 (que junta tudo numa página só). Vale depois de reiniciar; a Microsoft pode parar de aceitar numa atualização.'
            Acoes = @(& $r 'HKLM:\SYSTEM\CurrentControlSet\Control\FeatureManagement\Overrides\8\3036241548' 'EnabledState' 1) }
        [pscustomobject]@{ Id = 'SemEncaixe'; Categoria = $exp; Nivel = 'Preferência'
            Nome = 'Sem encaixe de janelas'
            Descricao = 'Arrastar a janela até a borda não divide mais a tela. Vale no próximo login.'
            Acoes = @(& $r 'HKCU:\Control Panel\Desktop' 'WindowArrangementActive' '0' 'String') }
        [pscustomobject]@{ Id = 'BarrasRolagem'; Categoria = $exp; Nivel = 'Preferência'
            Nome = 'Barras de rolagem sempre visíveis'
            Descricao = 'Nas Configurações e nos apps da Store a barra não encolhe nem some.'
            Acoes = @(& $r 'HKCU:\Control Panel\Accessibility' 'DynamicScrollbars' 0) }
        [pscustomobject]@{ Id = 'SemNotificacoes'; Categoria = $exp; Nivel = 'Preferência'; Explorer = $true; Aviso = $true
            Nome = 'Sem notificações nem calendário na barra'
            Descricao = 'Desliga os avisos de todos os programas e o painel do relógio. Bom pra PC de balcão; ruim pra quem depende de aviso de email ou WhatsApp.'
            Acoes = @(
                & $r 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableNotificationCenter' 1
                & $r 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' 'ToastEnabled' 0) }
        [pscustomobject]@{ Id = 'SemInicioConfiguracoes'; Categoria = $exp; Nivel = 'Preferência'; MinBuild = 22000
            Nome = 'Configurações sem a página "Início"'
            Descricao = 'Abre direto em Sistema, sem a página com propaganda do Microsoft 365.'
            Acoes = @(& $r 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'SettingsPageVisibility' 'hide:home' 'String') }
        [pscustomobject]@{ Id = 'MenusRapidos'; Categoria = $exp; Nivel = 'Preferência'
            Nome = 'Menus abrem sem espera'
            Descricao = 'O Windows espera 0,4 s antes de abrir cada submenu; passa pra 0,1 s. Vale no próximo login.'
            Acoes = @(& $r 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '100' 'String') }

        # ── IA e sugestões ──
        [pscustomobject]@{ Id = 'IaApps'; Categoria = $ia; Nivel = 'Recomendado'; MinBuild = 26100
            Nome = 'Sem IA no Bloco de Notas, Paint e "Clique para Fazer"'
            Descricao = 'Some o botão do Copilot do Bloco de Notas, o Cocriador e a geração de imagem do Paint, o "Clique para Fazer" e o agente das Configurações. Os apps continuam iguais no resto.'
            Acoes = @(
                & $r 'HKLM:\SOFTWARE\Policies\WindowsNotepad' 'DisableAIFeatures' 1
                & $r "$politicas\Paint" 'DisableCocreator' 1
                & $r "$politicas\Paint" 'DisableGenerativeFill' 1
                & $r "$politicas\Paint" 'DisableImageCreator' 1
                & $r 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableClickToDo' 1
                & $r 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableSettingsAgent' 1) }
        [pscustomobject]@{ Id = 'LojaPesquisa'; Categoria = $ia; Nivel = 'Preferência'; Explorer = $true
            Nome = 'Pesquisa do Iniciar sem sugerir apps da Store'
            Descricao = 'Digitar "word" não oferece mais app da Microsoft Store pra baixar.'
            Acoes = @(@{ T = 'script'
                Teste    = '$a = "$env:LOCALAPPDATA\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe\LocalState\store.db"; if (Test-Path -LiteralPath $a) { "$(& icacls.exe $a)" -match ''\((DENY|N)\)'' }'
                Aplicar  = '$a = "$env:LOCALAPPDATA\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe\LocalState\store.db"; & icacls.exe $a /deny "*S-1-1-0:(F)" | Out-Null; if ($LASTEXITCODE) { throw "icacls falhou ($LASTEXITCODE)" }'
                Desfazer = '$a = "$env:LOCALAPPDATA\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe\LocalState\store.db"; & icacls.exe $a /remove:d "*S-1-1-0" | Out-Null' }) }
        [pscustomobject]@{ Id = 'AppsAcompanhantes'; Categoria = $ia; Nivel = 'Recomendado'
            Nome = 'Sem app do fabricante ao ligar um dispositivo'
            Descricao = 'Conectar mouse, headset ou impressora não instala mais o app do fabricante sozinho. O driver continua vindo.'
            Acoes = @(& $r 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Device Metadata' 'PreventDeviceMetadataFromNetwork' 1) }
        [pscustomobject]@{ Id = 'BloquearLogiRazer'; Categoria = $ia; Nivel = 'Preferência'
            Nome = 'Bloquear o instalador automático da Logitech e da Razer'
            Descricao = 'O Windows Update instala o "Download Assistant" e o Synapse quando vê um mouse dessas marcas. Tranca as pastas que eles usam. Se já houver algo instalado nelas, não mexe.'
            Acoes = @(foreach ($p in '$env:ProgramFiles\LogiDownloadAssistant', '$env:SystemRoot\Installer\Razer') { @{ T = 'script'
                Teste    = '$d = "' + $p + '"; if (-not (Test-Path -LiteralPath $d)) { $false } elseif ("$(& icacls.exe $d)" -match ''\(DENY\)'') { $true } elseif (@(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue).Count) { $null } else { $false }'
                Aplicar  = '$d = "' + $p + '"; New-Item -ItemType Directory -Path $d -Force | Out-Null; & icacls.exe $d /deny "*S-1-1-0:(W)" | Out-Null; if ($LASTEXITCODE) { throw "icacls falhou ($LASTEXITCODE)" }'
                Desfazer = '$d = "' + $p + '"; if (Test-Path -LiteralPath $d) { & icacls.exe $d /remove:d "*S-1-1-0" | Out-Null; if (-not @(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $d -Force } }' } }) }
        [pscustomobject]@{ Id = 'OutlookClassico'; Categoria = $ia; Nivel = 'Recomendado'
            Nome = 'Outlook do Office não troca pelo novo'
            Descricao = 'O Outlook clássico (Microsoft 365) para de oferecer a troca e de migrar sozinho pro Outlook novo.'
            Acoes = @(
                & $r 'HKCU:\Software\Microsoft\Office\16.0\Outlook\Preferences' 'UseNewOutlook' 0
                & $r 'HKCU:\Software\Microsoft\Office\16.0\Outlook\Options\General' 'HideNewOutlookToggle' 1
                & $r 'HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Options\General' 'DoNewOutlookAutoMigration' 0
                & $r 'HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Preferences' 'NewOutlookMigrationUserSetting' 0) }

        # ── Privacidade ──
        [pscustomobject]@{ Id = 'DigitacaoVoz'; Categoria = $priv; Nivel = 'Recomendado'
            Nome = 'Sem coleta de digitação, escrita e voz'
            Descricao = 'O Windows para de guardar o que você digita e fala "pra melhorar" o reconhecimento. O ditado (Win+H) volta a pedir permissão se você usar.'
            Acoes = @(
                & $r 'HKCU:\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy' 'HasAccepted' 0
                & $r 'HKCU:\Software\Microsoft\Input\TIPC' 'Enabled' 0
                & $r 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection' 1
                & $r 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' 1
                & $r 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestContacts' 0
                & $r 'HKCU:\Software\Microsoft\Personalization\Settings' 'AcceptedPrivacyPolicy' 0) }
        [pscustomobject]@{ Id = 'OfficeTelemetria'; Categoria = $priv; Nivel = 'Recomendado'
            Nome = 'Office sem telemetria'
            Descricao = 'Word, Excel e companhia não mandam dados de uso. Ativação e atualização continuam normais.'
            Acoes = @(
                & $r 'HKCU:\Software\Policies\Microsoft\office\common\clienttelemetry' 'sendtelemetry' 3
                & $r 'HKCU:\Software\Policies\Microsoft\office\16.0\osm' 'enablelogging' 0
                & $r 'HKCU:\Software\Policies\Microsoft\office\16.0\osm' 'EnableUpload' 0) }
        [pscustomobject]@{ Id = 'Localizacao'; Categoria = $priv; Nivel = 'Agressivo'
            Nome = 'Sem localização'
            Descricao = 'Nenhum app sabe onde o PC está. Perde também "Localizar meu dispositivo", fuso horário automático e a luz noturna pelo pôr do sol.'
            Acoes = @(
                & $r 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location' 'Value' 'Deny' 'String'
                & $r 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Sensor\Overrides\{BFA794E4-F964-4FDB-90F6-51056BFE4B44}' 'SensorPermissionState' 0
                & $r 'HKLM:\SYSTEM\Maps' 'AutoUpdateEnabled' 0
                @{ T = 'svc'; N = 'lfsvc'; V = 'Disabled' }) }
        [pscustomobject]@{ Id = 'TelemetriaDev'; Categoria = $priv; Nivel = 'Preferência'
            Nome = 'PowerShell 7 e .NET sem telemetria'
            Descricao = 'Variáveis oficiais que desligam o envio de uso das duas ferramentas (PC de desenvolvimento).'
            Acoes = @(
                & $r 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' 'POWERSHELL_TELEMETRY_OPTOUT' '1' 'String'
                & $r 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' 'DOTNET_CLI_TELEMETRY_OPTOUT' '1' 'String') }

        # ── Navegadores ──
        [pscustomobject]@{ Id = 'EdgeLimpo'; Categoria = $nav; Nivel = 'Recomendado'
            Nome = 'Edge sem compras, recompensas e telemetria'
            Descricao = 'Tira Coleções, Rewards, doações, barra de pesquisa na área de trabalho, propaganda do Edge Insider e o envio de dados. Senhas, favoritos e extensões ficam.'
            Acoes = @('AlternateErrorPagesEnabled', 'EdgeCollectionsEnabled', 'MicrosoftEdgeInsiderPromotionEnabled', 'ShowMicrosoftRewards', 'WebWidgetAllowed',
                      'DiagnosticData', 'UserFeedbackAllowed', 'EdgeAssetDeliveryServiceEnabled', 'WalletDonationEnabled', 'DefaultBrowserSettingsCampaignEnabled' |
                          ForEach-Object { & $r $edge $_ 0 }) + @(& $r $edge 'ConfigureDoNotTrack' 1) }
        [pscustomobject]@{ Id = 'BraveLimpo'; Categoria = $nav; Nivel = 'Preferência'
            Nome = 'Brave sem extras'
            Descricao = 'Tira Rewards, carteira, VPN, IA, notícias, Talk, Tor e telemetria do Brave. Aparece "gerenciado pela organização": é normal.'
            Acoes = @('BraveRewardsDisabled', 'BraveWalletDisabled', 'BraveVPNDisabled', 'BraveNewsDisabled', 'BraveTalkDisabled', 'TorDisabled' | ForEach-Object { & $r $brave $_ 1 }) +
                    @('BraveAIChatEnabled', 'BraveStatsPingEnabled', 'BraveP3AEnabled', 'UrlKeyedAnonymizedDataCollectionEnabled', 'SafeBrowsingExtendedReportingEnabled', 'MetricsReportingEnabled' | ForEach-Object { & $r $brave $_ 0 }) }
        [pscustomobject]@{ Id = 'ChromeQuieto'; Categoria = $nav; Nivel = 'Preferência'
            Nome = 'Chrome desligado em segundo plano'
            Descricao = 'Fechar o Chrome fecha de verdade (sem ficar perto do relógio) e ele não manda estatísticas de uso. Apps do Chrome param de avisar com ele fechado.'
            Acoes = @(& $r $chrome 'BackgroundModeEnabled' 0; & $r $chrome 'MetricsReportingEnabled' 0) }

        # ── Desempenho ──
        [pscustomobject]@{ Id = 'ServicosRaros'; Categoria = $des; Nivel = 'Recomendado'
            Nome = 'Serviços raros fora do ar'
            Descricao = 'Fax, arquivos offline de rede e compartilhamento do Media Player em manual; Registro Remoto desativado (por segurança).'
            Acoes = @(
                @{ T = 'svc'; N = 'Fax'; V = 'Manual' }
                @{ T = 'svc'; N = 'CscService'; V = 'Manual' }
                @{ T = 'svc'; N = 'WMPNetworkSvc'; V = 'Manual' }
                @{ T = 'svc'; N = 'RemoteRegistry'; V = 'Disabled' }) }
        [pscustomobject]@{ Id = 'InicioSemEspera'; Categoria = $des; Nivel = 'Preferência'
            Nome = 'Programas da inicialização sem espera'
            Descricao = 'O Windows segura os programas de inicialização por uns 10 s depois do login. Em SSD não precisa.'
            Acoes = @(& $r 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' 0) }
        [pscustomobject]@{ Id = 'ModoJogo'; Categoria = $des; Nivel = 'Preferência'
            Nome = 'Modo de Jogo ligado'
            Descricao = 'O Windows dá prioridade ao jogo aberto e segura as atualizações enquanto você joga.'
            Acoes = @(
                & $r 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1
                & $r 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1) }
        [pscustomobject]@{ Id = 'SvchostJunto'; Categoria = $des; Nivel = 'Preferência'
            Nome = 'Serviços do Windows agrupados (pouca memória)'
            Descricao = 'Junta os vários svchost.exe em poucos processos: libera memória em PC de 4 GB. Se um serviço travar, leva os vizinhos junto. Vale depois de reiniciar.'
            Acoes = @(@{ T = 'script'
                Teste    = '$m = [int64]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB); $v = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control" -Name SvcHostSplitThresholdInKB -ErrorAction SilentlyContinue).SvcHostSplitThresholdInKB; [bool]($v -and $v -ge $m)'
                Aplicar  = '$m = [int64]((Get-CimInstance Win32_PhysicalMemory | Measure-Object Capacity -Sum).Sum / 1KB); Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control" -Name SvcHostSplitThresholdInKB -Value ([int]$m) -Type DWord -ErrorAction Stop'
                Desfazer = 'Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control" -Name SvcHostSplitThresholdInKB -Value 3670016 -Type DWord' }) }
        [pscustomobject]@{ Id = 'SemMpo'; Categoria = $des; Nivel = 'Preferência'
            Nome = 'Sem Multiplane Overlay (tela piscando)'
            Descricao = 'Só se a tela pisca ou o vídeo engasga com dois monitores. Em notebook gasta mais bateria. Vale depois de reiniciar.'
            Acoes = @(& $r 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' 'OverlayTestMode' 5) }
        [pscustomobject]@{ Id = 'SemHibernacao'; Categoria = $des; Nivel = 'Preferência'; SemBateria = $true
            Nome = 'Sem hibernação (PC de mesa)'
            Descricao = 'Apaga o hiberfil.sys e libera alguns GB. Só pra PC de mesa: em notebook a hibernação evita chegar com a bateria zerada.'
            Acoes = @(@{ T = 'script'
                Teste    = '(Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Power" -Name HibernateEnabled -ErrorAction SilentlyContinue).HibernateEnabled -eq 0'
                Aplicar  = 'powercfg.exe /hibernate off; if ($LASTEXITCODE) { throw "powercfg falhou" }'
                Desfazer = 'powercfg.exe /hibernate on' }) }
        [pscustomobject]@{ Id = 'DesempenhoMaximo'; Categoria = $des; Nivel = 'Preferência'; SemBateria = $true
            Nome = 'Plano Desempenho Máximo (PC de mesa)'
            Descricao = 'Liga o plano escondido do Windows que não deixa o processador descansar. Gasta mais energia; o ganho aparece em edição e jogo pesado. Desfazer volta pro Equilibrado.'
            Acoes = @(@{ T = 'script'
                Teste    = '"$(powercfg.exe /getactivescheme)" -match "4b42656e-6368-4d61-9000-000000000001"'
                Aplicar  = '$g = "4b42656e-6368-4d61-9000-000000000001"; powercfg.exe -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $g | Out-Null; powercfg.exe /setactive $g; if ($LASTEXITCODE) { throw "o Windows não aceitou o plano" }'
                Desfazer = 'powercfg.exe /setactive 381b4222-f694-41f0-9685-ff5bb260df2e; powercfg.exe /delete 4b42656e-6368-4d61-9000-000000000001' }) }

        # ── Windows Update ──
        [pscustomobject]@{ Id = 'WuSoSeguranca'; Categoria = 'Windows Update'; Nivel = 'Preferência'
            Nome = 'Segurança em 4 dias, novidades em 1 ano'
            Descricao = 'Correções de segurança entram 4 dias depois de sair (dá tempo da Microsoft retirar uma com defeito). Versão nova do Windows só depois de 1 ano. Não vale no Windows Home.'
            Acoes = @(
                & $r $wu 'DeferQualityUpdates' 1
                & $r $wu 'DeferQualityUpdatesPeriodInDays' 4
                & $r $wu 'DeferFeatureUpdates' 1
                & $r $wu 'DeferFeatureUpdatesPeriodInDays' 365) }

        # ── Sistema ──
        [pscustomobject]@{ Id = 'CaminhosLongos'; Categoria = $sis; Nivel = 'Recomendado'
            Nome = 'Aceitar caminhos longos'
            Descricao = 'Libera caminhos com mais de 260 letras. Evita erro ao copiar ou extrair pastas muito fundas.'
            Acoes = @(& $r 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 1) }
        [pscustomobject]@{ Id = 'SemWpbt'; Categoria = $sis; Nivel = 'Recomendado'
            Nome = 'BIOS não instala programa no Windows'
            Descricao = 'Alguns fabricantes guardam um programa na BIOS que se reinstala mesmo depois de formatar (WPBT). Isto bloqueia. Só deixe desligado se o PC usa rastreamento antifurto pela BIOS (Absolute).'
            Acoes = @(& $r 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'DisableWpbtExecution' 1) }
        [pscustomobject]@{ Id = 'TelaAzulDetalhada'; Categoria = $sis; Nivel = 'Preferência'
            Nome = 'Tela azul com os detalhes do erro'
            Descricao = 'Mostra os códigos do erro em vez do rosto triste. Ajuda a fotografar e diagnosticar.'
            Acoes = @(
                & $r 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl' 'DisplayParameters' 1
                & $r 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl' 'DisableEmoticon' 1) }
        [pscustomobject]@{ Id = 'LogonDetalhado'; Categoria = $sis; Nivel = 'Preferência'
            Nome = 'Mostrar o que o Windows faz ao ligar e desligar'
            Descricao = 'Em vez de "Aguarde", mostra a etapa. Bom pra achar o que deixa o PC lento pra entrar ou desligar.'
            Acoes = @(& $r "$politicas\System" 'VerboseStatus' 1) }
        [pscustomobject]@{ Id = 'SemTelaBloqueio'; Categoria = $sis; Nivel = 'Preferência'
            Nome = 'Direto pra tela de senha'
            Descricao = 'Pula a tela de bloqueio com foto e relógio.'
            Acoes = @(& $r 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' 'NoLockScreen' 1) }
        [pscustomobject]@{ Id = 'LogonSemDesfoque'; Categoria = $sis; Nivel = 'Preferência'
            Nome = 'Tela de senha sem desfoque'
            Descricao = 'A foto de fundo aparece nítida.'
            Acoes = @(& $r 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'DisableAcrylicBackgroundOnLogon' 1) }
        [pscustomobject]@{ Id = 'ArmazenamentoReservado'; Categoria = $sis; Nivel = 'Preferência'
            Nome = 'Sem armazenamento reservado'
            Descricao = 'Devolve uns 7 GB que o Windows guarda pra atualização. Só pra disco pequeno: sem ele, uma atualização pode falhar por falta de espaço.'
            Acoes = @(@{ T = 'script'
                Teste    = '$v = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\ReserveManager" -Name ShippedWithReserves -ErrorAction SilentlyContinue).ShippedWithReserves; if ($null -ne $v) { $v -eq 0 }'
                Aplicar  = '$r = Invoke-KNativo dism.exe "/Online", "/Set-ReservedStorageState", "/State:Disabled" -SemLog; if ($r.Codigo) { throw "o DISM recusou (código $($r.Codigo)); tente depois de reiniciar" }'
                Desfazer = '$r = Invoke-KNativo dism.exe "/Online", "/Set-ReservedStorageState", "/State:Enabled" -SemLog; if ($r.Codigo) { throw "o DISM recusou (código $($r.Codigo))" }' }) }
        [pscustomobject]@{ Id = 'HoraUtc'; Categoria = $sis; Nivel = 'Preferência'
            Nome = 'Relógio em UTC (dual boot com Linux)'
            Descricao = 'Corrige a hora que muda ao trocar entre Windows e Linux. Não use em PC só com Windows.'
            Acoes = @(& $r 'HKLM:\SYSTEM\CurrentControlSet\Control\TimeZoneInformation' 'RealTimeIsUniversal' 1) }
        [pscustomobject]@{ Id = 'SuspensaoS3'; Categoria = $sis; Nivel = 'Preferência'; SoBateria = $true; Aviso = $true
            Nome = 'Forçar a suspensão clássica (S3)'
            Descricao = 'Pra notebook que esquenta e descarrega dormindo por usar a suspensão moderna. Só funciona se a BIOS tiver S3; se depois de reiniciar o notebook não dormir mais, desfaça.'
            Acoes = @(& $r 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'PlatformAoAcOverride' 0) }
        [pscustomobject]@{ Id = 'RdpSemAviso'; Categoria = $sis; Nivel = 'Preferência'
            Nome = 'Área de Trabalho Remota sem o aviso de arquivo não assinado'
            Descricao = 'Os atalhos .rdp voltam a abrir sem a tela de aviso nova. Só se você usa sempre os mesmos arquivos .rdp: o aviso protege contra .rdp recebido por email.'
            Acoes = @(
                & $r 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services\Client' 'RedirectionWarningDialogVersion' 1
                & $r 'HKCU:\Software\Microsoft\Terminal Server Client' 'RdpLaunchConsentAccepted' 1) }
        [pscustomobject]@{ Id = 'SemCriptografiaAuto'; Categoria = $sis; Nivel = 'Preferência'
            Nome = 'Windows não criptografa o disco sozinho'
            Descricao = 'Impede o BitLocker automático que o Windows 11 liga ao entrar com conta Microsoft. Evita cliente trancado sem a chave. Não mexe em disco já criptografado.'
            Acoes = @(& $r 'HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker' 'PreventDeviceEncryption' 1) }
        [pscustomobject]@{ Id = 'SemBitLocker'; Categoria = $sis; Nivel = 'Preferência'; Aviso = $true
            Nome = 'Descriptografar o disco do Windows (BitLocker)'
            Descricao = 'Desliga o BitLocker do C: e descriptografa em segundo plano (de minutos a horas). Quem pegar o PC ou o SSD passa a ler os arquivos. Desfazer abre a tela do Windows pra ligar de novo, porque ele precisa guardar a chave nova.'
            Acoes = @(@{ T = 'script'
                Teste    = '$p = (New-Object -ComObject Shell.Application).NameSpace($env:SystemDrive).Self.ExtendedProperty("System.Volume.BitLockerProtection"); if ($p) { $p -notin 1, 3, 5, 6 }'
                Aplicar  = 'Disable-BitLocker -MountPoint $env:SystemDrive -ErrorAction Stop | Out-Null'
                Desfazer = 'Start-Process "ms-settings:deviceencryption"' }) }

        # ── Rede ──
        [pscustomobject]@{ Id = 'PreferirIPv4'; Categoria = $rede; Nivel = 'Preferência'
            Nome = 'Preferir IPv4'
            Descricao = 'Pra internet que demora a abrir página porque o IPv6 do provedor é ruim. O IPv6 continua ligado. Vale depois de reiniciar.'
            Acoes = @(@{ T = 'script'
                Teste    = '$v = [int64](Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters" -Name DisabledComponents -ErrorAction SilentlyContinue).DisabledComponents; [bool]($v -band 0x20)'
                Aplicar  = '$k = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters"; $v = [int](Get-ItemProperty $k -Name DisabledComponents -ErrorAction SilentlyContinue).DisabledComponents; Set-ItemProperty $k -Name DisabledComponents -Value ($v -bor 0x20) -Type DWord -ErrorAction Stop'
                Desfazer = '$k = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters"; $v = [int](Get-ItemProperty $k -Name DisabledComponents -ErrorAction SilentlyContinue).DisabledComponents; Set-ItemProperty $k -Name DisabledComponents -Value ($v -band (-bnot 0x20)) -Type DWord' }) }
        [pscustomobject]@{ Id = 'SemIPv6'; Categoria = $rede; Nivel = 'Preferência'; Aviso = $true
            Nome = 'Sem IPv6'
            Descricao = 'Desliga o IPv6 de vez. A Microsoft não recomenda; prefira "Preferir IPv4", que resolve quase sempre. Vale depois de reiniciar.'
            Acoes = @(& $r 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' 'DisabledComponents' 255) }
        [pscustomobject]@{ Id = 'SemTeredo'; Categoria = $rede; Nivel = 'Preferência'
            Nome = 'Sem Teredo'
            Descricao = 'Desliga o túnel antigo de IPv6. Não use em PC que joga online pelo app do Xbox (o chat de voz depende dele).'
            Acoes = @(& $r 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\TCPIP\v6Transition' 'Teredo_State' 'Disabled' 'String') }
    )
}
