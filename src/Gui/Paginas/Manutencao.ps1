# ── Páginas Manutenção e Reparos ──

function Initialize-KPaginaManutencao {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnManutencao', 'BtnReparos'

    $primeira = $true
    foreach ($e in Get-KEtapasManutencao) {
        $l = New-KLinhaInterruptor $e.Nome $e.Descricao $e $e.Rapida -Primeira $primeira
        $primeira = $false
        [void]$ui.PnlEtapas.Children.Add($l.Linha)
    }
    Initialize-KBarraSelecao $ui.BarSelEtapas { $script:KUi.PnlEtapas }
    Initialize-KBarraSelecao $ui.BarSelReparos { $script:KUi.PnlReparos }
    $aplicarModo = {
        $completa = [bool]$script:KUi.RbCompleta.IsChecked
        foreach ($linha in $script:KUi.PnlEtapas.Children) {
            $cb = $linha.Child
            $cb.IsChecked = if ($completa) { $cb.Tag.Completa } else { $cb.Tag.Rapida }
        }
        $script:KUi.ChkAgendarDisco.IsChecked = $completa
    }
    $ui.RbRapida.Add_Checked($aplicarModo)
    $ui.RbCompleta.Add_Checked($aplicarModo)

    $ui.BtnFonte.Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Filter = 'Imagem do Windows (*.iso;*.wim;*.esd)|*.iso;*.wim;*.esd|Todos (*.*)|*.*'
        if ($dlg.ShowDialog()) { $script:KUi.TxtFonte.Text = $dlg.FileName }
    })

    $ui.BtnManutencao.Add_Click({
        $u = $script:KUi
        $etapas = @($u.PnlEtapas.Children | ForEach-Object Child | Where-Object IsChecked | ForEach-Object { $_.Tag.Id })
        if (-not $etapas) { Set-KStatus 'Ative ao menos uma etapa'; return }
        $modo = if ($u.RbCompleta.IsChecked) { 'Completa' } else { 'Rapida' }
        Start-KTarefaGui "Manutenção $(if ($modo -eq 'Rapida') { 'rápida' } else { 'completa' })" -Fila Sistema -Parametros @{
            Modo = $modo; Etapas = $etapas; FonteISO = $u.TxtFonte.Text.Trim(); Agendar = [bool]$u.ChkAgendarDisco.IsChecked
        } -Script {
            param($Modo, $Etapas, $FonteISO, $Agendar)
            Invoke-KManutencao -Modo $Modo -Etapas $Etapas -FonteISO $FonteISO -AgendarReparoDisco:$Agendar
        }
    })

    # Reparos
    $primeira = $true
    foreach ($r in Get-KReparos) {
        $l = New-KLinhaInterruptor $r.Nome $r.Descricao $r.Id $false $(if ($r.Reinicio) { 'Reinício' }) 'Atencao' $primeira
        $primeira = $false
        [void]$ui.PnlReparos.Children.Add($l.Linha)
    }
    $ui.BtnReparos.Add_Click({
        $ids = @($script:KUi.PnlReparos.Children | ForEach-Object Child | Where-Object IsChecked | ForEach-Object Tag)
        if (-not $ids) { Set-KStatus 'Ative ao menos um reparo'; return }
        Start-KTarefaGui 'Reparos' -Fila Sistema -Parametros @{ Ids = $ids } -Script {
            param($Ids)
            Start-KEtapas $Ids.Count 'Reparo'
            foreach ($i in $Ids) { Step-KEtapa ((Get-KReparos | Where-Object Id -eq $i).Nome); Invoke-KReparo $i }
            Stop-KEtapas
            if (Test-KReinicioPendente) { Write-KLog 'Reinicie o PC pra concluir.' Aviso }
        } -AoConcluir {
            foreach ($linha in $script:KUi.PnlReparos.Children) { $linha.Child.IsChecked = $false }
        }
    })
}
