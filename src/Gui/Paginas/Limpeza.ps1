# ── Página Limpeza ──

function Initialize-KPaginaLimpeza {
    $ui = $script:KUi
    $script:KLimpezaAnalise = $null
    $script:KLimpezaMarcadas = @{}
    foreach ($c in Get-KCategoriasLimpeza) { $script:KLimpezaMarcadas[$c.Id] = $c.Marcada -and -not ($c.Admin -and -not (Test-KAdmin)) }
    Initialize-KBarraSelecao $ui.BarSelLimpeza { @($script:KUi.PnlLimpezaRec, $script:KUi.PnlLimpezaExtra) }
    Show-KLimpeza

    # Analisa na primeira vez que a página abre (uns poucos segundos)
    $ui.NavLimpeza.Add_Checked({ if (-not $script:KLimpezaAnalise -and -not (Test-KTarefaAtiva 'Analisando a limpeza')) { Start-KAnaliseLimpeza } })
    $ui.BtnAnalisarLimpeza.Add_Click({ Start-KAnaliseLimpeza })

    $ui.BtnLimpar.Add_Click({
        $ids = @($script:KLimpezaMarcadas.GetEnumerator() | Where-Object Value | ForEach-Object Key)
        if (-not $ids) { Set-KStatus 'Marque ao menos uma categoria'; return }
        $semVolta = @(Get-KCategoriasLimpeza | Where-Object { $_.Id -in $ids -and $_.Id -in 'Lixeira', 'WindowsOld', 'PontosRestauracao' } | ForEach-Object Nome)
        if ($semVolta) {
            $q = Confirm-KGui "Estes itens não têm volta:`n`n$(($semVolta | ForEach-Object { "• $_" }) -join "`n")`n`nContinuar?" 'Limpeza'
            if ($q -ne 'Yes') { return }
        }
        Start-KTarefaGui 'Limpeza' -Fila Sistema -Parametros @{ Ids = $ids; Analise = @($script:KLimpezaAnalise) } -Script {
            param($Ids, $Analise)
            Invoke-KLimpeza -Ids $Ids -Analise $Analise
        } -AoConcluir { Start-KAnaliseLimpeza }
    })
}

function Start-KAnaliseLimpeza {
    # Drivers antigos demora (lista o DriverStore inteiro): só se estiver marcado
    $ids = @(Get-KCategoriasLimpeza | Where-Object { $_.Id -ne 'DriversAntigos' -or $script:KLimpezaMarcadas[$_.Id] } | ForEach-Object Id)
    $script:KUi.TxtResumoLimpeza.Text = 'Analisando…'
    Start-KTarefaGui 'Analisando a limpeza' -Parametros @{ Ids = $ids } -Script {
        param($Ids)
        Write-KLog 'Análise da limpeza' Titulo
        @(Measure-KLimpeza -Ids $Ids)
    } -AoConcluir {
        param($res)
        $script:KLimpezaAnalise = @($res | Where-Object { $_ -and $_.PSObject.Properties['Lista'] })
        Show-KLimpeza
    }
}

function Show-KLimpeza {
    $ui = $script:KUi
    $admin = Test-KAdmin
    $an = @{}
    foreach ($x in @($script:KLimpezaAnalise)) { if ($x) { $an[$x.Id] = $x } }
    foreach ($pn in $ui.PnlLimpezaRec, $ui.PnlLimpezaExtra) { $pn.Children.Clear() }
    $primeira = @{ Rec = $true; Extra = $true }
    foreach ($c in Get-KCategoriasLimpeza) {
        $m = $an[$c.Id]
        $grupo = if ($c.Marcada) { 'Rec' } else { 'Extra' }
        $et = $null; $cor = 'Neutro'
        if ($c.Admin -and -not $admin) { $et = 'Precisa de admin'; $cor = 'Atencao' }
        elseif ($m) {
            if ($m.Bytes -ge 1MB) { $et = Format-KTamanho $m.Bytes; $cor = 'Marca' }
            elseif ($m.Itens -and $c.Id -in 'Inicializacao', 'PontosRestauracao', 'Lixeira') { $et = "$($m.Itens) item(ns)"; $cor = $(if ($c.Id -eq 'Inicializacao') { 'Atencao' } else { 'Marca' }) }
            elseif ($m.Bytes -gt 0) { $et = Format-KTamanho $m.Bytes }
            else { $et = 'Nada a limpar' }
        }
        $et2 = if ($c.Id -in 'Lixeira', 'WindowsOld', 'PontosRestauracao') { 'Sem volta' }
        $desc = $c.Descricao
        if ($m -and $m.Detalhe) { $desc += "`n$(if ($c.Id -eq 'Inicializacao') { 'Achados: ' } elseif ($c.Id -eq 'VersoesAntigas') { 'Apps: ' })$($m.Detalhe)" }
        $l = New-KLinhaInterruptor $c.Nome $desc $c.Id ([bool]$script:KLimpezaMarcadas[$c.Id]) $et $cor $primeira[$grupo] $et2 'Atencao'
        $primeira[$grupo] = $false
        $l.Interruptor.IsEnabled = -not ($c.Admin -and -not $admin)
        $l.Interruptor.Add_Checked({ $script:KLimpezaMarcadas[$args[0].Tag] = $true; Update-KResumoLimpeza })
        $l.Interruptor.Add_Unchecked({ $script:KLimpezaMarcadas[$args[0].Tag] = $false; Update-KResumoLimpeza })
        $pn = if ($grupo -eq 'Rec') { $ui.PnlLimpezaRec } else { $ui.PnlLimpezaExtra }
        [void]$pn.Children.Add($l.Linha)
    }
    Update-KResumoLimpeza
}

function Update-KResumoLimpeza {
    $ui = $script:KUi
    if (-not $script:KLimpezaAnalise) {
        $ui.TxtResumoLimpeza.Text = 'Libera espaço e tira da inicialização o que sobrou de programas desinstalados.'
        return
    }
    $bytes = 0; $orfas = 0
    foreach ($x in $script:KLimpezaAnalise) {
        if (-not $script:KLimpezaMarcadas[$x.Id]) { continue }
        $bytes += $x.Bytes
        if ($x.Id -eq 'Inicializacao') { $orfas = @($x.Lista | Where-Object Tipo -ne 'Aprovado').Count }
    }
    $txt = if ($bytes) { "Dá pra liberar $(Format-KTamanho $bytes) com o que está marcado" } else { 'Nada grande pra liberar no que está marcado' }
    if ($orfas) { $txt += " e tirar $orfas programa(s) desinstalado(s) da inicialização" }
    $ui.TxtResumoLimpeza.Text = "$txt."
}
