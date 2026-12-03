# ── Página Diagnóstico ──

function Initialize-KPaginaDiagnostico {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnDiagnostico'
    $ui.BtnDiagnostico.Add_Click({
        $script:KUi.DgAchados.ItemsSource = $null
        Start-KTarefaGui 'Diagnóstico' -Script {
            $a = Get-KDiagnostico
            [pscustomobject]@{ Achados = $a; Relatorio = (Export-KRelatorioHtml -Achados $a) }
        } -AoConcluir {
            param($res)
            $r = @($res)[0]
            if (-not $r) { return }
            $ordem = @{ Critico = 0; Atencao = 1; Info = 2; OK = 3 }
            $script:KUi.DgAchados.ItemsSource = @($r.Achados | Sort-Object { $ordem[$_.Status] })
            Set-KContagem $r.Achados
            $script:KRelatorio = $r.Relatorio
            $script:KUi.BtnRelatorio.IsEnabled = [bool]$r.Relatorio
        }
    })
    $ui.BtnRelatorio.Add_Click({ if ($script:KRelatorio) { Start-Process $script:KRelatorio } })
}
