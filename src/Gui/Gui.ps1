# ============================================================
#  GUI (WPF; cores em Tema.ps1). Este arquivo só monta a janela e a
#  navegação. Cada página fica em Gui\Paginas\<Página>.ps1, as peças
#  montadas por código em Componentes.ps1 e as tarefas em Tarefas.ps1.
# ============================================================

# Carrega o XAML, liga tema e navegação e inicializa as páginas (sem mostrar)
function New-KJanela {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
    # Identidade própria na barra de tarefas: sem isto a janela entra no grupo do powershell.exe
    # e a barra mostra o ícone do PowerShell em vez do K-Bench. Tem que vir antes de criar a janela.
    try {
        if (-not ('KBench.Shell' -as [type])) {
            Add-Type -Namespace KBench -Name Shell -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
        }
        [void][KBench.Shell]::SetCurrentProcessExplicitAppUserModelID('KBench.Bancada')
    } catch {}
    [xml]$xml = $KXaml
    $janela = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xml))
    $script:KUi = @{ Janela = $janela }
    foreach ($n in $xml.SelectNodes('//*[@Name]')) {
        $nome = $n.GetAttribute('Name')
        $script:KUi[$nome] = $janela.FindName($nome)
    }
    $ui = $script:KUi
    try { $janela.Icon = $janela.FindResource('Logo') } catch {}   # ícone da janela e da barra de tarefas
    # Tela pequena ou escala alta (150%): a janela nunca nasce maior que a área livre
    $livre = [Windows.SystemParameters]::WorkArea
    $janela.MinWidth = [math]::Min($janela.MinWidth, $livre.Width); $janela.MinHeight = [math]::Min($janela.MinHeight, $livre.Height)
    $janela.Width = [math]::Min($janela.Width, $livre.Width); $janela.Height = [math]::Min($janela.Height, $livre.Height)
    $janela.TaskbarItemInfo = New-Object System.Windows.Shell.TaskbarItemInfo   # progresso no ícone da barra de tarefas
    Set-KTema $janela (Get-KTemaEscolhido)
    $janela.Add_SourceInitialized({ Set-KBarraTitulo $script:KUi.Janela })   # só agora a barra de título existe
    # Tema "sistema": acompanha se o Windows trocou enquanto a janela estava em segundo plano
    $janela.Add_Activated({
        $t = $script:KTemaAtual
        if ($t.Tema -eq 'Sistema' -and (Test-KTemaClaro 'Sistema') -ne $t.Claro) { Set-KTema $script:KUi.Janela 'Sistema' }
    })
    $ui.BtnTema.Add_Click({
        $prox = @{ Sistema = 'Claro'; Claro = 'Escuro'; Escuro = 'Sistema' }[$script:KTemaAtual.Tema]
        Save-KTemaEscolhido $prox
        Set-KTema $script:KUi.Janela $prox
    })

    $win = Get-KWindows
    $ui.TxtMaquina.Text = "$env:COMPUTERNAME`n$($win.Nome) $($win.Versao)"
    $ui.TxtVersao.Text = "K-Bench $($KB.Versao)$(if (-not (Test-KAdmin)) { '  ·  sem admin' })"

    # ── Navegação (registrada antes das páginas: a página já está visível quando o handler dela roda) ──
    $script:KPaginas = [ordered]@{
        NavDiagnostico = 'PgDiagnostico'; NavManutencao = 'PgManutencao'; NavLimpeza = 'PgLimpeza'; NavReparos = 'PgReparos'; NavTweaks = 'PgTweaks'
        NavProgramas = 'PgProgramas'; NavPacotes = 'PgPacotes'; NavDrivers = 'PgDrivers'; NavImpressoras = 'PgImpressoras'
        NavPerfis = 'PgPerfis'; NavBateria = 'PgBateria'
    }
    $script:KNavAtual = 'NavDiagnostico'
    foreach ($nav in $script:KPaginas.Keys) {
        $ui[$nav].Add_Checked({
            param($s)
            Set-KAreaAberta $s.Name
            foreach ($p in $script:KPaginas.GetEnumerator()) {
                $script:KUi[$p.Value].Visibility = if ($p.Key -eq $s.Name) { 'Visible' } else { 'Collapsed' }
            }
            Invoke-KDesenhoPendente $script:KPaginas[$s.Name]
            Start-KTrocaTela $s.Name $script:KNavAtual
            $script:KNavAtual = $s.Name
        })
    }
    if (-not (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)) { $ui.NavBateria.Content = 'Energia' }

    Initialize-KLogTela
    Initialize-KAnimacoes
    Initialize-KPaginaDiagnostico
    Initialize-KPaginaManutencao
    Initialize-KPaginaLimpeza
    Initialize-KPaginaOtimizar
    Initialize-KPaginaProgramas
    Initialize-KPaginaPacotes
    Initialize-KPaginaDrivers
    Initialize-KPaginaImpressoras
    Initialize-KPaginaPerfis
    Initialize-KPaginaBateria

    $ui.BtnPastaLogs.Add_Click({ Start-Process explorer.exe $KB.LogDir })
    $janela
}

function Show-KGui {
    $KB.LogSink = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    Start-KLog 'gui' | Out-Null
    Initialize-KPool            # abre os runspaces em paralelo com a montagem da janela
    $janela = New-KJanela
    Initialize-KTerminalAoVivo

    # Leituras em segundo plano já na abertura: quando o usuário clicar na página, a lista está pronta
    $janela.Add_ContentRendered({
        Start-KCarregarApps
        Start-KCarregarPacotes
        Start-KCarregarTweaks
    })

    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $timer.Add_Tick({ Update-KGui })
    $timer.Start()

    $janela.Add_Closing({
        param($s, $e)
        $ativas = @($script:KTarefas | Where-Object { $_ })
        if ($ativas) {
            if ((Confirm-KGui "Ainda executando: $(($ativas | ForEach-Object Nome) -join ', ').`nFechar mesmo assim?" 'K-Bench' 'YesNo' 'Warning') -ne 'Yes') { $e.Cancel = $true; return }
        }
        $timer.Stop()
        Update-KGui   # grava no log o que ainda estava na fila
        Stop-KTarefas
    })

    if (-not (Test-KAdmin)) { Write-KLog 'Rodando SEM administrador: várias etapas vão falhar.' Aviso }
    Write-KLog "Log desta sessão: $($KB.LogFile)" Detalhe
    [void]$janela.ShowDialog()
    $KB.LogSink = $null
}
