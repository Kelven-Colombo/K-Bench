# ── Página Perfis ──

# Lista de seleção agrupada (ajustes/pacotes do editor de perfil): constrói uma vez, depois só marca
function New-KListaSelecao($Painel, $Itens, [string]$Grupo, [scriptblock]$Descricao) {
    $Painel.Children.Clear()
    $cbs = @{}
    foreach ($g in $Itens | Group-Object $Grupo) {
        $sec = Add-KSecaoCartao $Painel $g.Name
        $p = $true
        foreach ($i in $g.Group) {
            $e = & $Descricao $i
            $l = New-KLinhaInterruptor $i.Nome $i.Descricao $i.Id $false $e[0] $e[1] $p
            $p = $false
            [void]$sec.Painel.Children.Add($l.Linha)
            $cbs[$i.Id] = $l.Interruptor
            $l.Interruptor.Add_Click({ Update-KResumoEditor })
        }
    }
    $cbs
}

# $script:KEditor = $null faz remontar (ex.: a lista de pacotes mudou)
function Initialize-KEditorPerfil {
    if ($script:KEditor) { return }
    $u = $script:KUi
    $corNivel = @{ 'Seguro' = 'Ok'; 'Recomendado' = 'Marca'; 'Agressivo' = 'Erro'; 'Preferência' = 'Roxo' }
    $script:KEditor = @{
        Tweaks    = New-KListaSelecao $u.PnlPfAjustes @(Get-KTweaks) 'Categoria' { param($i) @($i.Nivel, $corNivel[$i.Nivel]) }
        Programas = New-KListaSelecao $u.PnlPfProgramas @(Get-KProgramas | Where-Object { -not $_.Oculto }) 'Categoria' { param($i) @($(if ($i.Personalizado) { 'Adicionado por você' }), 'Roxo') }
    }
}

# Seção Impressoras do editor: drivers pra deixar prontos + impressoras lembradas (pelo MAC)
function Update-KEditorImpressoras($Perfil) {
    $pn = $script:KUi.PnlPfImpressoras
    $pn.Children.Clear()
    $sp = (Add-KSecaoCartao $pn 'Drivers oficiais (mesmo sem a impressora na rede)').Painel
    $script:KEditorDrivers = @{}
    $p = $true
    foreach ($m in Get-KModelosImpressora) {
        $l = New-KLinhaInterruptor $m.Nome "Driver + Epson Scan 2 do site da Epson ($($m.Modelo))" $m.Id (@($Perfil.Impressoras.Drivers) -contains $m.Id) -Primeira $p
        $p = $false; [void]$sp.Children.Add($l.Linha); $script:KEditorDrivers[$m.Id] = $l.Interruptor
    }
    $l = New-KLinhaInterruptor 'Instalar o scanner junto' 'Epson Scan 2 pras multifuncionais.' 'scanner' ([bool]$Perfil.Impressoras.Scanner)
    [void]$sp.Children.Add($l.Linha); $script:KEditorScanner = $l.Interruptor

    $sp = (Add-KSecaoCartao $pn 'Impressoras da rede (adicionadas sozinhas ao aplicar)').Painel
    $script:KEditorLembradas = @()
    $p = $true
    foreach ($i in @($Perfil.Impressoras.Lembradas)) {
        $l = New-KLinhaInterruptor $i.Nome "$($i.Modelo)  ·  MAC $($i.Mac)" $i $true -Primeira $p
        $p = $false; [void]$sp.Children.Add($l.Linha); $script:KEditorLembradas += $l.Interruptor
    }
    $t = New-Object Windows.Controls.TextBlock
    $t.TextWrapping = 'Wrap'; $t.FontSize = 13; Set-KCor $t Foreground 'Texto2'; $t.Margin = '0,10'
    $t.Text = if ($p) { 'Nenhuma ainda. Configure as impressoras na aba Impressoras e clique em "Copiar deste PC" aqui.' }
              else { 'Reconhecidas pelo MAC: mudar de IP não atrapalha. Desligue pra tirar do perfil.' }
    [void]$sp.Children.Add($t)
}

function Show-KPerfil($Perfil) {
    Initialize-KEditorPerfil
    $u = $script:KUi
    $script:KPerfilAtual = $Perfil
    $u.TxtPerfilNome.Text = $Perfil.Nome
    $u.TxtPerfilDesc.Text = $Perfil.Descricao
    foreach ($k in $script:KEditor.Tweaks.Keys) { $script:KEditor.Tweaks[$k].IsChecked = @($Perfil.Tweaks) -contains $k }
    foreach ($k in $script:KEditor.Programas.Keys) { $script:KEditor.Programas[$k].IsChecked = @($Perfil.Programas) -contains $k }
    Update-KEditorImpressoras $Perfil
    $rb = @{ Nenhuma = 'RbPfManNenhuma'; Rapida = 'RbPfManRapida'; Completa = 'RbPfManCompleta' }[$Perfil.Manutencao]
    $u[$(if ($rb) { $rb } else { 'RbPfManNenhuma' })].IsChecked = $true
    $u.ChkPfContasNovas.IsChecked = [bool]$Perfil.ContasNovas
    $u.ChkPfDrivers.IsChecked = [bool]$Perfil.AtualizarDrivers
    $u.BtnPerfilExcluir.Content = if ($Perfil.Padrao) { 'Restaurar padrão' } else { 'Excluir' }
    $u.BtnPerfilExcluir.IsEnabled = -not $Perfil.Padrao -or $Perfil.Modificado
    Update-KResumoEditor
}

# Estado do editor → objeto de perfil
function Get-KPerfilDoEditor {
    $u = $script:KUi
    $a = $script:KPerfilAtual
    $ed = $script:KEditor
    $man = foreach ($r in 'RbPfManNenhuma', 'RbPfManRapida', 'RbPfManCompleta') { if ($u[$r].IsChecked) { $u[$r].Tag } }
    # Pacote tirado da lista continua no perfil (não some sem o usuário ver)
    $foraDoEditor = @(@($a.Programas) | Where-Object { $_ -and -not $ed.Programas.ContainsKey($_) })
    $p = New-KPerfil -Id $a.Id -Nome $u.TxtPerfilNome.Text.Trim() -Descricao $u.TxtPerfilDesc.Text.Trim() `
        -Tweaks @($ed.Tweaks.Keys | Where-Object { $ed.Tweaks[$_].IsChecked }) `
        -Programas (@($ed.Programas.Keys | Where-Object { $ed.Programas[$_].IsChecked }) + $foraDoEditor) `
        -Drivers @($script:KEditorDrivers.Keys | Where-Object { $script:KEditorDrivers[$_].IsChecked }) `
        -Scanner ([bool]$script:KEditorScanner.IsChecked) `
        -Lembradas @($script:KEditorLembradas | Where-Object IsChecked | ForEach-Object Tag) `
        -Manutencao "$(@($man)[0])" -ContasNovas ([bool]$u.ChkPfContasNovas.IsChecked) `
        -AtualizarDrivers ([bool]$u.ChkPfDrivers.IsChecked)
    $p.Padrao = $a.Padrao
    $p
}

function Update-KResumoEditor {
    if (-not $script:KPerfilAtual -or -not $script:KEditorDrivers) { return }
    $script:KUi.TxtPerfilResumo.Text = Get-KResumoPerfil (Get-KPerfilDoEditor)
}

function Update-KListaPerfis([string]$Selecionar) {
    $u = $script:KUi
    $u.PnlListaPerfis.Children.Clear()
    $script:KPerfis = @(Get-KPerfis)
    $alvo = $null
    foreach ($p in $script:KPerfis) {
        $rb = New-Object Windows.Controls.RadioButton
        $rb.Style = $u.Janela.FindResource('NavConteudo'); $rb.GroupName = 'ListaPerfis'
        $rb.Tag = [string][char]0xE77B
        $rb.Content = "$($p.Nome)$(if ($p.Modificado) { ' •' })"
        $rb.ToolTip = if ($p.Modificado) { 'Perfil padrão com alterações suas' } elseif ($p.Padrao) { 'Perfil padrão' } else { 'Criado por você' }
        $rb.DataContext = $p
        $rb.Add_Checked({ param($s) Show-KPerfil $s.DataContext })
        [void]$u.PnlListaPerfis.Children.Add($rb)
        if ($p.Id -eq $Selecionar -or (-not $Selecionar -and -not $alvo)) { $alvo = $rb }
    }
    if ($alvo) { $alvo.IsChecked = $true }   # o Checked mostra o perfil
}

function Initialize-KPaginaPerfis {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnPerfilAplicar', 'BtnPerfilCapturar'
    $ui.NavPerfis.Add_Checked({
        if (-not $script:KPerfis) { Update-KListaPerfis }
        elseif (-not $script:KEditor -and $script:KPerfilAtual) { Show-KPerfil $script:KPerfilAtual }   # a lista de pacotes mudou
    })
    foreach ($rb in 'RbPfAjustes', 'RbPfProgramas', 'RbPfImpressoras', 'RbPfGeral') {
        $ui[$rb].Add_Checked({
            param($s)
            foreach ($p in 'Ajustes', 'Programas', 'Impressoras', 'Geral') { $script:KUi["PnlPf$p"].Visibility = if ($s.Name -eq "RbPf$p") { 'Visible' } else { 'Collapsed' } }
        })
    }
    foreach ($rb in 'RbPfManNenhuma', 'RbPfManRapida', 'RbPfManCompleta') { $ui[$rb].Add_Click({ Update-KResumoEditor }) }
    $ui.BtnPerfilSalvar.Add_Click({
        $p = Get-KPerfilDoEditor
        if (-not $p.Nome) { Set-KStatus 'Dê um nome ao perfil'; return }
        Save-KPerfil $p
        Write-KLog "Perfil $($p.Nome) salvo" OK
        Update-KListaPerfis $p.Id
    })
    $ui.BtnPerfilNovo.Add_Click({
        $n = 1; while ($script:KPerfis | Where-Object Id -eq "perfil$n") { $n++ }
        $p = New-KPerfil "perfil$n" "Novo perfil $n" ''
        Save-KPerfil $p
        Update-KListaPerfis $p.Id
        $script:KUi.TxtPerfilNome.Focus(); $script:KUi.TxtPerfilNome.SelectAll()
    })
    $ui.BtnPerfilDuplicar.Add_Click({
        $p = Get-KPerfilDoEditor
        $n = 2; while ($script:KPerfis | Where-Object Id -eq "$($p.Id)$n") { $n++ }
        $p.Id = "$($p.Id)$n"; $p.Nome = "$($p.Nome) ($n)"; $p.Padrao = $false
        Save-KPerfil $p
        Update-KListaPerfis $p.Id
    })
    $ui.BtnPerfilExcluir.Add_Click({
        $a = $script:KPerfilAtual
        $msg = if ($a.Padrao) { "Voltar o perfil $($a.Nome) ao padrão do K-Bench? Suas alterações nele somem." } else { "Excluir o perfil $($a.Nome)?" }
        if ((Confirm-KGui $msg 'Perfis') -ne 'Yes') { return }
        Remove-KPerfil $a.Id
        Update-KListaPerfis $(if ($a.Padrao) { $a.Id })
    })
    $ui.BtnPerfilExportar.Add_Click({
        $p = Get-KPerfilDoEditor
        $dlg = New-Object Microsoft.Win32.SaveFileDialog
        $dlg.Filter = 'Perfil do K-Bench (*.json)|*.json'; $dlg.FileName = "kbench-perfil-$($p.Id).json"
        if ($dlg.ShowDialog()) { [IO.File]::WriteAllText($dlg.FileName, (ConvertTo-KPerfilJson $p), (New-Object Text.UTF8Encoding $false)); Write-KLog "Perfil exportado: $($dlg.FileName)" OK }
    })
    $ui.BtnPerfilImportar.Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Filter = 'Perfil do K-Bench (*.json)|*.json'
        if (-not $dlg.ShowDialog()) { return }
        try {
            $p = ConvertFrom-KPerfilJson (Get-Content $dlg.FileName -Raw -Encoding UTF8)
            if (($script:KPerfis | Where-Object Id -eq $p.Id) -and (Confirm-KGui "Já existe o perfil $($p.Nome). Substituir?" 'Importar') -ne 'Yes') { return }
            Save-KPerfil $p
            Write-KLog "Perfil importado: $($p.Nome)" OK
            Update-KListaPerfis $p.Id
        } catch { Write-KLog "Arquivo de perfil inválido: $($_.Exception.Message)" Erro }
    })
    $ui.BtnPerfilCapturar.Add_Click({
        if ((Confirm-KGui "Marcar neste perfil o que está aplicado e instalado neste PC agora?`n`n(Ajustes, pacotes, drivers e impressoras de rede. Nada é salvo até você clicar em Salvar.)" 'Copiar deste PC') -ne 'Yes') { return }
        Start-KTarefaGui 'Lendo este PC' -Script { Get-KCapturaPC } -AoConcluir {
            param($res)
            $c = @($res)[0]
            if (-not $c) { return }
            $p = Get-KPerfilDoEditor
            $p.Tweaks = @($c.Tweaks); $p.Programas = @($c.Programas)
            $p.Impressoras.Drivers = @($c.Drivers); $p.Impressoras.Lembradas = @($c.Lembradas)
            Show-KPerfil $p
            Set-KStatus 'Copiado deste PC. Revise e clique em Salvar.'
        }
    })
    $ui.BtnPerfilAplicar.Add_Click({
        $p = Get-KPerfilDoEditor
        $agr = @(Get-KTweaks | Where-Object { $_.Nivel -eq 'Agressivo' -and $_.Id -in $p.Tweaks } | ForEach-Object Nome)
        $msg = "Aplicar o perfil $($p.Nome) neste PC?`n`n$(Get-KResumoPerfil $p)`n`nO que já estiver aplicado/instalado é pulado. Cria ponto de restauração antes." +
               $(if ($agr) { "`n`nInclui ajustes agressivos: $($agr -join ', ')." } else { '' }) +
               $(if ($p.Programas -contains 'M365Pessoal' -or $p.Programas -contains 'M365Empresas') { "`n`nO Microsoft 365 sozinho leva de 10 a 30 min." } else { '' })
        if ((Confirm-KGui $msg 'Aplicar perfil') -ne 'Yes') { return }
        Start-KTarefaGui "Perfil $($p.Nome)" -Fila Instalador -Parametros @{ Perfil = $p } -Script {
            param($Perfil)
            Invoke-KPerfil $Perfil
        } -AoConcluir { $script:KTweaksCarregados = $false; $script:KPacotesDesatualizados = $true; $script:KApps = $null }
    })
}
