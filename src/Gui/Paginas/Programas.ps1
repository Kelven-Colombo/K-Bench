# ── Página Programas: o que está instalado no PC ──
# Atualizar (winget), desinstalar (desinstalador do programa + caça aos rastros).
# A lista e as atualizações carregam em segundo plano, em paralelo, e se juntam aqui.

function Set-KFiltroApps {
    $u = $script:KUi
    $termos = @($u.TxtBuscaApps.Text -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })   # "mcafee | norton" = um ou outro
    $soAtualizar = [bool]$u.RbAppsAtualizar.IsChecked
    $u.DgApps.ItemsSource = @($script:KAppsLista | Where-Object {
        $app = $_
        (-not $soAtualizar -or $app.Atualizacao) -and (-not $termos -or @($termos | Where-Object { $app.Nome -like "*$_*" -or $app.Editor -like "*$_*" }).Count)
    })
    Update-KBotoesApps
}

# Junta instalados + atualizações (o que chegar primeiro já aparece)
function Update-KListaApps {
    $u = $script:KUi
    $apps = @($script:KApps)
    if (-not $apps) { return }
    foreach ($a in $apps) { $a.Atualizacao = $null; $a.WingetId = $null; $a.WingetFonte = $null }
    $extras = if ($null -ne $script:KAtualizacoes) { @(Merge-KAtualizacoesApps $apps @($script:KAtualizacoes)) } else { @() }
    $script:KAppsLista = @(@($apps) + @($extras) | Sort-Object Nome)
    # A lista recebe a imagem já lida (com o caminho em texto o Image carrega tarde e às vezes nem aparece)
    # (.PSObject.BaseObject: embrulhada em PSObject o binding do WPF ignora a imagem)
    foreach ($a in $script:KAppsLista) {
        $im = Get-KImagem $a.Icone
        $a | Add-Member Imagem $(if ($im) { $im.PSObject.BaseObject }) -Force
    }
    $nAtu = @($script:KAppsLista | Where-Object Atualizacao).Count
    $u.RbAppsAtualizar.Content = if ($nAtu) { "Com atualização ($nAtu)" } else { 'Com atualização' }
    $u.TxtResumoApps.Text = "$($apps.Count) programas instalados  ·  " + $(
        if ($null -eq $script:KAtualizacoes) { 'procurando atualizações…' }
        elseif ($nAtu) { "$nAtu com atualização" } else { 'tudo atualizado (pelo winget)' }) + '  ·  desinstalar também caça os rastros'
    Set-KFiltroApps
}

function Start-KCarregarApps {
    $script:KAtualizacoes = $null
    if (-not $script:KApps) { $script:KUi.TxtResumoApps.Text = 'Lendo os programas instalados…' }
    Start-KSegundoPlano 'Apps' -Script {
        $a = @(Get-KAppsInstalados)
        Add-KIconesApps $a
        $a
    } -AoConcluir {
        param($res)
        $script:KApps = @($res | Where-Object { $_ -and $_.PSObject.Properties['Nome'] })
        Update-KListaApps
    }
    Start-KSegundoPlano 'Atualizacoes' -Script { @(Get-KAtualizacoesWinget) } -AoConcluir {
        param($res)
        $script:KAtualizacoes = @($res | Where-Object { $_ -and $_.PSObject.Properties['Id'] })
        Update-KListaApps
    }
}

function Show-KListaApps {
    $u = $script:KUi
    $u.PnlRastrosPagina.Visibility = 'Collapsed'
    $u.BrdApps.Visibility = 'Visible'
    foreach ($b in 'BtnDesinstalar', 'BtnAppsAtualizar', 'BtnAppsRecarregar', 'BarSelApps') { $u[$b].Visibility = 'Visible' }
    Start-KCarregarApps
}

function Update-KBotoesApps {
    $u = $script:KUi
    $sel = @($u.DgApps.SelectedItems)
    $u.BtnDesinstalar.Content = if ($sel.Count -gt 1) { "Desinstalar ($($sel.Count))" } else { 'Desinstalar' }
    $selAtu = @($sel | Where-Object Atualizacao).Count
    $tot = @($script:KAppsLista | Where-Object Atualizacao).Count
    $u.BtnAppsAtualizar.Content = if ($selAtu) { "Atualizar ($selAtu)" } elseif ($tot) { "Atualizar todos ($tot)" } else { 'Atualizar todos' }
}

# Rastros de um ou vários programas (cada rastro traz .Programa)
function Show-KRastros {
    param($Rastros)
    $u = $script:KUi
    $Rastros = @($Rastros | Where-Object { $_ })
    if (-not $Rastros) {
        Write-KLog 'Nenhum rastro encontrado' OK
        Show-KListaApps
        return
    }
    $progs = @($Rastros | ForEach-Object Programa | Select-Object -Unique)
    $u.PnlRastros.Children.Clear()
    $script:KInterruptoresRastros = @()
    $primeira = $true
    foreach ($r in $Rastros | Sort-Object Programa, { @{ Certo = 0; Dados = 1; Conferir = 2 }[$_.Classe] }, Tipo) {
        $desc = (@($(if ($progs.Count -gt 1) { $r.Programa }), $r.Tipo, $r.Tamanho, $r.Obs) | Where-Object { $_ }) -join '  ·  '
        $etq, $cor = switch ($r.Classe) { 'Certo' { 'Rastro', 'Ok' } 'Dados' { 'Configurações', 'Marca' } default { 'Conferir', 'Atencao' } }
        $l = New-KLinhaInterruptor $r.Caminho $desc $r ($r.Confianca -eq 'Alta') $etq $cor $primeira
        $primeira = $false
        [void]$u.PnlRastros.Children.Add($l.Linha)
        $script:KInterruptoresRastros += $l.Interruptor
    }
    $total = Format-KTamanho (($Rastros | Measure-Object Bytes -Sum).Sum)
    $de = if ($progs.Count -eq 1) { $progs[0] } else { "$($progs.Count) programas" }
    $u.TxtRastrosTitulo.Text = "$($Rastros.Count) rastro(s) de $de$(if ($total) { "  ·  $total" })"
    $script:KBtnLimpezaTotal.Visibility = if (@($Rastros | Where-Object Classe -eq 'Dados').Count) { 'Visible' } else { 'Collapsed' }
    $u.BrdApps.Visibility = 'Collapsed'
    foreach ($b in 'BtnDesinstalar', 'BtnAppsAtualizar', 'BtnAppsRecarregar', 'BarSelApps') { $u[$b].Visibility = 'Collapsed' }
    $u.PnlRastrosPagina.Visibility = 'Visible'
    Start-KEntrada $u.PnlRastrosPagina -Y 6 -Ms 160
}

# Procura rastros à força (programas cujo desinstalador falhou); junta com os já achados
function Start-KCacarRastros {
    param($Apps, [bool]$Forcado, $JaAchados)
    $script:KRastrosLote = @($JaAchados)
    Start-KTarefaGui 'Procurando rastros' -Parametros @{ Apps = @($Apps); Forcado = $Forcado } -Script {
        param($Apps, $Forcado)
        Start-KEtapas $Apps.Count 'Rastros'
        foreach ($a in $Apps) {
            Step-KEtapa $a.Nome
            foreach ($r in Get-KRastrosApp $a -Forcado:$Forcado) { $r | Add-Member Programa $a.Nome -Force -PassThru }
        }
    } -AoConcluir {
        param($res)
        Show-KRastros (@($script:KRastrosLote) + @($res))
    }
}

function Invoke-KAtualizarAppsGui {
    $u = $script:KUi
    if ($null -eq $script:KAtualizacoes) { Set-KStatus 'Ainda procurando atualizações… tente em alguns segundos'; return }
    $sel = @($u.DgApps.SelectedItems | Where-Object Atualizacao)
    $itens = if ($sel) { $sel } else { @($script:KAppsLista | Where-Object Atualizacao) }
    if (-not $itens) { Set-KStatus 'Nenhuma atualização disponível pelo winget'; return }
    $lista = @($itens | ForEach-Object { "$($_.Nome)  $($_.Versao) → $($_.Atualizacao)" })
    if ((Confirm-KGui "Atualizar $($itens.Count) programa(s)?`n`n$(Format-KListaCurta $lista)`n`nUm por um, pelo winget. Feche os programas antes, se der." 'Atualizar programas') -ne 'Yes') { return }
    $pac = @($itens | ForEach-Object { [pscustomobject]@{ Nome = $_.Nome; Id = $_.WingetId; Versao = $_.Versao; Disponivel = $_.Atualizacao; Fonte = $_.WingetFonte } })
    Start-KTarefaGui 'Atualizando programas' -Fila Instalador -Parametros @{ Itens = $pac } -Script {
        param($Itens)
        Write-KLog 'Atualizar programas' Titulo
        Update-KProgramas -Atualizacoes $Itens
    } -AoConcluir { Start-KCarregarApps; $script:KPacotesDesatualizados = $true }
}

function Invoke-KDesinstalarGui {
    $apps = @($script:KUi.DgApps.SelectedItems)
    if (-not $apps) { Set-KStatus 'Marque um ou mais programas na lista'; return }
    $msg = if ($apps.Count -eq 1) {
        $app = $apps[0]
        "Desinstalar $($app.Nome)?`n`n" + $(if ($app.Tipo -eq 'Store') { 'App da Microsoft Store: sai pelo próprio Windows.' }
            elseif ($app.Tipo -eq 'Winget') { 'Sai pelo winget.' }
            elseif ($app.Quebrado) { 'O desinstalador dele não existe mais. O K-Bench vai direto pros rastros.' }
            else { 'O desinstalador do programa roda primeiro. Depois o K-Bench mostra os rastros pra você escolher o que apagar.' })
    } else {
        "Desinstalar $($apps.Count) programas?`n`n$(Format-KListaCurta @($apps | ForEach-Object Nome))`n`n" +
        'Um depois do outro, com um ponto de restauração antes. No fim, os rastros de todos aparecem juntos pra você escolher o que apagar.'
    }
    if ((Confirm-KGui $msg 'Desinstalar') -ne 'Yes') { return }
    $titulo = if ($apps.Count -eq 1) { "Desinstalando $($apps[0].Nome)" } else { "Desinstalando $($apps.Count) programas" }
    Start-KTarefaGui $titulo -Fila Instalador -Parametros @{ Apps = $apps; Silencioso = [bool]$script:KUi.ChkDesSilencioso.IsChecked } -Script {
        param($Apps, $Silencioso)
        $nomes = if ($Apps.Count -eq 1) { $Apps[0].Nome } else { "$($Apps.Count) programas" }
        New-KPontoRestauracao "K-Bench - desinstalar $nomes" | Out-Null
        Start-KEtapas $Apps.Count 'Desinstalando'
        foreach ($App in $Apps) {
            Step-KEtapa $App.Nome
            Write-KLog "Desinstalar: $($App.Nome)" Titulo
            $st = Invoke-KDesinstaladorApp $App $Silencioso
            $r = if ($st -ne 'AindaInstalado' -and $App.Tipo -notin 'Store', 'Winget') {
                Write-KLog 'Procurando rastros' Info
                foreach ($x in Get-KRastrosApp $App -Forcado:($st -eq 'SemDesinstalador')) { $x | Add-Member Programa $App.Nome -Force -PassThru }
            }
            [pscustomobject]@{ App = $App; Status = $st; Rastros = @($r) }
        }
        Stop-KEtapas
    } -AoConcluir {
        param($res)
        $script:KPacotesDesatualizados = $true
        $res = @($res | Where-Object { $_ -and $_.PSObject.Properties['Status'] })
        if (-not $res) { Show-KListaApps; return }
        $rastros = @($res | ForEach-Object { $_.Rastros } | Where-Object { $_ })
        $presos = @($res | Where-Object { $_.Status -eq 'AindaInstalado' -and $_.App.Tipo -notin 'Store', 'Winget' } | ForEach-Object App)
        if ($presos) {
            $q = Confirm-KGui "Ainda aparece(m) instalado(s) (o desinstalador foi cancelado ou falhou):`n`n$(Format-KListaCurta @($presos | ForEach-Object Nome))`n`nProcurar os rastros mesmo assim pra remover à força?" 'Desinstalar' 'YesNo' 'Warning'
            if ($q -eq 'Yes') { Start-KCacarRastros $presos $true $rastros; return }
        }
        Show-KRastros $rastros
    }
}

function Initialize-KPaginaProgramas {
    $ui = $script:KUi
    # Janela estreita: sem a coluna Origem sobra espaço pro nome do programa
    $ui.BrdApps.Add_SizeChanged({
        $col = $script:KUi.DgApps.Columns | Where-Object Header -eq 'ORIGEM'
        $col.Visibility = if ($script:KUi.BrdApps.ActualWidth -lt 780) { 'Collapsed' } else { 'Visible' }
    })
    Register-KBotaoAcao 'BtnAppsRecarregar', 'BtnAppsAtualizar', 'BtnDesinstalar', 'BtnRastrosRemover', 'BtnRastrosManter'
    $ui.NavProgramas.Add_Checked({ if (-not $script:KApps) { Start-KCarregarApps } })
    $ui.BtnAppsRecarregar.Add_Click({ Show-KListaApps })
    $ui.TxtBuscaApps.Add_TextChanged({
        $script:KUi.TxtBuscaAppsDica.Visibility = if ($script:KUi.TxtBuscaApps.Text) { 'Collapsed' } else { 'Visible' }
        if ($script:KAppsLista) { Set-KFiltroApps }
    })
    $ui.RbAppsTodos.Add_Checked({ if ($script:KAppsLista) { Set-KFiltroApps } })
    $ui.RbAppsAtualizar.Add_Checked({ if ($script:KAppsLista) { Set-KFiltroApps } })
    Enable-KSelecaoPorClique $ui.DgApps
    Initialize-KBarraSelecao $ui.BarSelApps { $script:KUi.DgApps }
    Initialize-KBarraSelecao $ui.BarSelRastros { $script:KUi.PnlRastros } -TextoPadrao 'Só os certos' -DicaPadrao 'Volta a marcar só os rastros com certeza (configurações e os de conferir ficam desmarcados)'
    # Marca também configurações, presets e cache (pra reinstalar do zero). O que é pra conferir continua à mão.
    $bt = New-Object Windows.Controls.Button
    $bt.Style = $ui.Janela.FindResource('BtnMini'); $bt.Content = 'Limpeza total (com configurações)'
    $bt.ToolTip = 'Marca também configurações, presets e cache: o programa volta como novo se for reinstalado'
    $bt.Add_Click({ foreach ($c in $script:KInterruptoresRastros) { $c.IsChecked = $c.Tag.Classe -in 'Certo', 'Dados' } })
    [void]$ui.BarSelRastros.Children.Add($bt)
    $script:KBtnLimpezaTotal = $bt
    $ui.DgApps.Add_SelectionChanged({ Update-KBotoesApps })
    $ui.BtnAppsAtualizar.Add_Click({ Invoke-KAtualizarAppsGui })
    $ui.BtnDesinstalar.Add_Click({ Invoke-KDesinstalarGui })
    $ui.BtnRastrosManter.Add_Click({ Write-KLog 'Rastros mantidos' Info; Show-KListaApps })
    $ui.BtnRastrosRemover.Add_Click({
        $itens = @($script:KInterruptoresRastros | Where-Object IsChecked | ForEach-Object Tag)
        if (-not $itens) { Set-KStatus 'Nenhum rastro marcado'; return }
        $grupos = @($itens | Group-Object Programa | ForEach-Object { @{ Nome = $_.Name; Itens = @($_.Group) } })
        Start-KTarefaGui 'Removendo rastros' -Fila Instalador -Parametros @{ Grupos = $grupos } -Script {
            param($Grupos)
            Start-KEtapas $Grupos.Count 'Rastros'
            foreach ($g in $Grupos) { Step-KEtapa $g.Nome; Remove-KRastros $g.Itens $g.Nome | Out-Null }
            Stop-KEtapas
        } -AoConcluir { Show-KListaApps }
    })
}
