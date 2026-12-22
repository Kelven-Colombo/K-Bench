# ── Página Drivers ──

function Show-KDrivers {
    $u = $script:KUi
    $todos = [bool]$u.ChkDrvTodos.IsChecked
    $lista = @($script:KDrivers | Where-Object { $todos -or -not $_.Oculto } | Sort-Object Ordem, Classe, Nome)
    $u.DgDrivers.ItemsSource = $lista
    foreach ($i in $lista) { if ($i.Situacao -eq 'Atualização') { [void]$u.DgDrivers.SelectedItems.Add($i) } }
    $na = @($script:KDrivers | Where-Object Situacao -eq 'Atualização').Count
    $ns = @($script:KDrivers | Where-Object Situacao -eq 'Sem driver').Count
    $ne = @($script:KDrivers | Where-Object Situacao -eq 'Com erro').Count
    $u.TxtResumoDrv.Text = if ($script:KDrvOnline) {
        "$na atualização(ões)  ·  $ns sem driver  ·  $ne com erro  ·  fontes: Windows Update e NVIDIA"
    } else {
        "$(@($lista).Count) dispositivo(s)$(if ($ns + $ne) { "  ·  $ns sem driver, $ne com erro" })  ·  clique em Procurar atualizações (leva 1 a 3 min)"
    }
    Update-KBotaoDrivers
}

function Update-KBotaoDrivers {
    $n = @($script:KUi.DgDrivers.SelectedItems | Where-Object { $_.Situacao -eq 'Atualização' }).Count
    $script:KUi.BtnDrvInstalar.Content = if ($n) { "Atualizar ($n)" } else { 'Atualizar selecionados' }
}

# Sem internet = lista dos dispositivos (rápido, em segundo plano). Com internet = tarefa (1 a 3 min)
function Start-KListarDrivers([bool]$Online) {
    $aoConcluir = {
        param($res)
        $d = @($res | Where-Object { $_ -and $_.PSObject.Properties['Situacao'] })
        if (-not $d) { return }
        $script:KDrivers = $d
        $script:KDrvOnline = [bool]$script:KDrvBuscaOnline
        Show-KDrivers
    }
    if ($Online) {
        $script:KDrvBuscaOnline = $true
        Start-KTarefaGui 'Procurando drivers' -Script { Write-KLog 'Drivers' Titulo; @(Get-KSituacaoDrivers -Online -Todos) } -AoConcluir $aoConcluir
    } else {
        $script:KDrvBuscaOnline = $false
        Start-KSegundoPlano 'Drivers' -Script { @(Get-KSituacaoDrivers -Todos) } -AoConcluir $aoConcluir
    }
}

function Update-KCartaoFabricante {
    $u = $script:KUi
    $m = Get-KFabricante
    $script:KFabricante = $m
    $u.TxtDrvMaquina.Text = "$($m.Marca) $($m.Modelo)"
    $serie = if ($m.Serial) { "Série $($m.Serial)" } else { 'Sem número de série' }
    $u.TxtDrvMaquinaSub.Text = "$serie  ·  " + $(
        if ($m.Ferramenta -and $m.Ferramenta.Auto) { "$($m.Ferramenta.Nome) (oficial) instala e atualiza drivers e BIOS da marca sozinho" }
        elseif ($m.Ferramenta) { "$($m.Ferramenta.Nome) (oficial, Microsoft Store) atualiza os drivers da marca" }
        elseif ($m.Montado) { 'PC montado: drivers da placa-mãe no site do fabricante dela' }
        elseif ($m.Pagina) { "A $($m.Marca) não tem atualizador automático: a página de suporte abre com o número de série copiado" }
        else { 'Fabricante sem página conhecida: Windows Update e NVIDIA cobrem a maior parte' })
    $u.BtnDrvFabricante.Visibility = if ($m.Ferramenta) { 'Visible' } else { 'Collapsed' }
    if ($m.Ferramenta) { $u.BtnDrvFabricante.Content = $(if ($m.Ferramenta.Auto) { "Rodar $($m.Ferramenta.Nome)" } else { "Instalar $($m.Ferramenta.Nome)" }) }
    $u.BtnDrvPagina.Visibility = if ($m.Pagina) { 'Visible' } else { 'Collapsed' }
}

function Initialize-KPaginaDrivers {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnDrvProcurar', 'BtnDrvInstalar', 'BtnDrvFabricante', 'BtnDrvBackup', 'BtnDrvRestaurar', 'BtnDrvLimpar'
    $ui.NavDrivers.Add_Checked({
        if (-not $script:KFabricante) { try { Update-KCartaoFabricante } catch {} }
        if (-not $script:KDrivers) { Start-KListarDrivers $false }
    })
    $ui.BtnDrvProcurar.Add_Click({ Start-KListarDrivers $true })
    $ui.ChkDrvTodos.Add_Click({ if ($script:KDrivers) { Show-KDrivers } })
    Enable-KSelecaoPorClique $ui.DgDrivers
    Initialize-KBarraSelecao $ui.BarSelDrivers { $script:KUi.DgDrivers } -FiltroGrade { param($i) $i.Situacao -eq 'Atualização' }
    $ui.DgDrivers.Add_SelectionChanged({ Update-KBotaoDrivers })
    $ui.BtnDrvInstalar.Add_Click({
        $itens = @($script:KUi.DgDrivers.SelectedItems | Where-Object { $_.Situacao -eq 'Atualização' })
        if (-not $itens) { Set-KStatus $(if ($script:KDrvOnline) { 'Marque ao menos uma atualização' } else { 'Clique em Procurar atualizações primeiro' }); return }
        $msg = "Atualizar $($itens.Count) driver(s)?`n`n$(Format-KListaCurta @($itens | ForEach-Object { "$($_.Nome)  →  $($_.Disponivel) ($($_.Fonte))" }))`n`n" +
               'Antes: ponto de restauração e cópia dos drivers atuais. A tela pode piscar durante a troca do driver de vídeo.'
        if ((Confirm-KGui $msg 'Drivers') -ne 'Yes') { return }
        Start-KTarefaGui 'Atualizando drivers' -Fila Instalador -Parametros @{ Itens = $itens } -Script {
            param($Itens)
            Write-KLog 'Atualizar drivers' Titulo
            Install-KAtualizacoesDrivers $Itens
            @(Get-KSituacaoDrivers -Todos)
        } -AoConcluir {
            param($res)
            $script:KDrivers = @($res | Where-Object { $_ -and $_.PSObject.Properties['Situacao'] })
            $script:KDrvOnline = $false
            Show-KDrivers
        }
    })
    $ui.BtnDrvFabricante.Add_Click({
        $m = $script:KFabricante
        $msg = if ($m.Ferramenta.Auto) { "Instalar o $($m.Ferramenta.Nome) (oficial da $($m.Marca)) e deixar ele atualizar drivers e firmware?`n`nPode levar bastante e pedir pra reiniciar no fim." }
               else { "Instalar o $($m.Ferramenta.Nome) da Microsoft Store?" }
        if ((Confirm-KGui $msg 'Drivers do fabricante') -ne 'Yes') { return }
        Start-KTarefaGui "$($m.Ferramenta.Nome)" -Fila Instalador -Script { Write-KLog 'Drivers do fabricante' Titulo; New-KPontoRestauracao 'K-Bench - drivers do fabricante' -Novo | Out-Null; Invoke-KFerramentaFabricante | Out-Null }
    })
    $ui.BtnDrvPagina.Add_Click({
        $m = $script:KFabricante
        if ($m.Serial) { try { Set-Clipboard -Value $m.Serial; Write-KLog "Número de série copiado: $($m.Serial) (cole na busca do site)" OK } catch {} }
        Start-Process $m.Pagina
    })
    $ui.BtnDrvBackup.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = 'Onde salvar o backup dos drivers? (um pendrive ou outra partição; uma pasta é criada dentro)'
        if ("$($dlg.ShowDialog())" -ne 'OK') { return }
        $q = Confirm-KGui "Incluir os drivers de vídeo?`n`nSão os maiores (vários GB) e dá pra baixar o mais novo depois aqui mesmo, em Procurar atualizações.`n`nSim = incluir   ·   Não = deixar o vídeo de fora" 'Backup dos drivers' 'YesNoCancel'
        if ($q -eq 'Cancel') { return }
        Start-KTarefaGui 'Backup dos drivers' -Parametros @{ Destino = $dlg.SelectedPath; SemVideo = ($q -eq 'No') } -Script {
            param($Destino, $SemVideo)
            Write-KLog 'Backup dos drivers' Titulo
            Backup-KDrivers -Destino $Destino -SemVideo:$SemVideo
        } -AoConcluir { param($res); $d = @($res | Where-Object { $_ -is [string] }) | Select-Object -Last 1; if ($d -and (Test-Path $d)) { Start-Process explorer.exe $d } }
    })
    $ui.BtnDrvRestaurar.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = 'Escolha a pasta do backup (Drivers_...)'
        if ("$($dlg.ShowDialog())" -ne 'OK') { return }
        Start-KTarefaGui 'Restaurando drivers' -Fila Instalador -Parametros @{ Origem = $dlg.SelectedPath } -Script {
            param($Origem)
            Write-KLog 'Restaurar drivers' Titulo
            Restore-KDrivers -Origem $Origem
        } -AoConcluir { $script:KDrivers = $null; Start-KListarDrivers $false }
    })
    $ui.BtnDrvLimpar.Add_Click({
        $q = Confirm-KGui "Apagar do Windows as versões antigas de drivers que já foram substituídas e não estão em uso?`n`nO que estiver em uso o próprio Windows recusa apagar. Ajuda a liberar espaço." 'Limpar drivers antigos'
        if ($q -ne 'Yes') { return }
        Start-KTarefaGui 'Limpando drivers antigos' -Fila Sistema -Script { Write-KLog 'Drivers antigos' Titulo; Remove-KDriversAntigos }
    })
}
