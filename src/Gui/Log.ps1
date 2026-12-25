# ============================================================
#  Log na janela: começa recolhido, pra página ter a altura toda, e
#  abre no botão "Ver log" da barra de baixo. Recolhido, o botão conta
#  os avisos e erros que chegaram desde a última vez que foi aberto.
# ============================================================
function Get-KMarcaLog { Join-Path $KB.Raiz 'estado\log-aberto.txt' }

function Initialize-KLogTela {
    $script:KLogAltura = 150; $script:KLogAvisos = 0; $script:KLogErros = 0
    $m = Get-KMarcaLog
    Set-KLogAberto ((Test-Path $m) -and (Get-Content $m -Raw -ErrorAction SilentlyContinue) -match 'sim')
    $script:KUi.Janela.Add_SizeChanged({ if ($script:KUi.LogArea.Visibility -eq 'Visible' -and -not (Test-KLogArrastado $script:KUi.LinhaLog.ActualHeight)) { Set-KLogAberto $true } })   # o teto acompanha a janela
    $script:KUi.BtnLog.Add_Click({
        $abrir = $script:KUi.LogArea.Visibility -ne 'Visible'
        Set-KLogAberto $abrir
        try { New-Item -ItemType Directory (Split-Path (Get-KMarcaLog)) -Force | Out-Null; Set-Content (Get-KMarcaLog) $(if ($abrir) { 'sim' } else { 'nao' }) } catch {}
    })
}

# Acima da altura padrão (150) = a pessoa arrastou. Com folga: em 125% de escala o Windows arredonda 150 pra 150,4.
function Test-KLogArrastado([double]$Altura) { $Altura -gt 153 }

function Set-KLogAberto([bool]$Aberto) {
    $u = $script:KUi
    if (-not $Aberto -and $u.LogArea.Visibility -eq 'Visible' -and (Test-KLogArrastado $u.LinhaLog.ActualHeight)) { $script:KLogAltura = $u.LinhaLog.ActualHeight }   # volta na altura que o usuário deixou
    $vis = if ($Aberto) { 'Visible' } else { 'Collapsed' }
    $u.LogArea.Visibility = $vis; $u.DivisorLog.Visibility = $vis
    $u.LinhaLog.MinHeight = if ($Aberto) { 60 } else { 0 }
    # O log abre com no máximo um quinto da janela, e no mínimo (90) se ela for baixa: o resto é da página
    $alt = if ($u.Janela.ActualHeight) { $u.Janela.ActualHeight } else { $u.Janela.Height }
    $teto = if ($alt -lt 700) { 90 } else { $alt * 0.2 }; if (Test-KLogArrastado $script:KLogAltura) { $teto = $script:KLogAltura }   # arrastou: vale a dele
    $u.LinhaLog.Height = New-Object Windows.GridLength $(if ($Aberto) { [math]::Min($script:KLogAltura, $teto) } else { 0 })
    $u.LinhaDivisor.Height = New-Object Windows.GridLength $(if ($Aberto) { 8 } else { 0 })
    if ($Aberto) { $script:KLogAvisos = 0; $script:KLogErros = 0; $u.TxtLog.ScrollToEnd() }
    Update-KBotaoLog
}

# Chamada a cada linha nova do log
function Add-KContagemLog([string]$Nivel) {
    if ($script:KUi.LogArea.Visibility -eq 'Visible') { return }
    if ($Nivel -eq 'Aviso') { $script:KLogAvisos++ } elseif ($Nivel -eq 'Erro') { $script:KLogErros++ } else { return }
    Update-KBotaoLog
}

function Update-KBotaoLog {
    $u = $script:KUi
    $partes = @()
    if ($script:KLogErros) { $partes += "$($script:KLogErros) $(if ($script:KLogErros -eq 1) { 'erro' } else { 'erros' })" }
    if ($script:KLogAvisos) { $partes += "$($script:KLogAvisos) $(if ($script:KLogAvisos -eq 1) { 'aviso' } else { 'avisos' })" }
    # No botão, só o mais grave (o espaço é curto); a dica traz tudo
    $u.BtnLog.Content = if ($u.LogArea.Visibility -eq 'Visible') { 'Esconder log' } elseif ($partes) { "Ver log  ·  $($partes[0])" } else { 'Ver log' }
    $u.BtnLog.ToolTip = "Mostra ou esconde o registro do que foi feito$(if ($partes) { ". Desde a última vez: $($partes -join ', ')" })"
}
