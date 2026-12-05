# ── Página Pacotes: catálogo pra instalar ──
# Lista por categoria, com ícone do site oficial, presets e filtro.
# O usuário pode tirar qualquer pacote da lista e adicionar outros
# colando a linha do winget ou do Chocolatey.

function Update-KListaPacotes {
    param($Situacoes)
    $u = $script:KUi
    if ($null -ne $Situacoes) { $script:KSituacaoPacotes = @($Situacoes) }
    # Mantém o que estava marcado ao redesenhar (tirar/adicionar pacote)
    $marcados = @($script:KLinhasPacotes | Where-Object { $_.Interruptor.IsChecked -and $_.Interruptor.IsEnabled } | ForEach-Object { $_.Programa.Id })
    $u.PnlPacotes.Children.Clear()
    $script:KLinhasPacotes = @()
    $script:KGruposPacotes = @()
    $fonte = @{ msstore = 'Microsoft Store'; feat = 'Recurso do Windows'; odt = 'Download da Microsoft'; choco = 'Chocolatey' }
    $visiveis = @($script:KSituacaoPacotes | Where-Object { -not $_.Oculto })
    foreach ($g in $visiveis | Group-Object Categoria) {
        $sec = Add-KSecaoCartao $u.PnlPacotes $g.Name '16,4,8,4'
        $grupo = @{ Titulo = $sec.Titulo; Cartao = $sec.Cartao; Linhas = @() }
        $primeira = $true
        foreach ($s in $g.Group) {
            $etq, $cor = switch ($s.Situacao) {
                'Instalado'  { 'Instalado', 'Ok' }
                'Parcial'    { 'Instalado em parte', 'Atencao' }
                'Sem winget' { 'Precisa do winget', 'Neutro' }
                default      { $null, $null }
            }
            # Interruptor = "instalar". Tudo começa desligado; o que já está instalado fica travado (remover é na página Programas)
            $l = New-KLinhaInterruptor $s.Nome $s.Descricao $s ($marcados -contains $s.Id) $etq $cor $true $fonte[$s.Fonte] 'Neutro' -TextoLigar 'Vai instalar' `
                     -Icone (Get-KIconePacote $s) -Letra (Get-KLetra $s.Nome) -Etiqueta3 $(if ($s.Personalizado) { 'Adicionado por você' }) -CorEtiqueta3 'Roxo'
            if ($s.Instalado) { $l.Interruptor.IsEnabled = $false; $l.Interruptor.IsChecked = $false }
            $l.Interruptor.Add_Checked({ Update-KBotaoPacotes })
            $l.Interruptor.Add_Unchecked({ Update-KBotaoPacotes })

            # Linha = interruptor + botão de tirar da lista (fora do interruptor, funciona mesmo no que já está instalado)
            $grade = New-Object Windows.Controls.Grid
            [void]$grade.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
            [void]$grade.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
            $l.Linha.Child = $null
            [void]$grade.Children.Add($l.Interruptor)
            $bt = New-Object Windows.Controls.Button
            $bt.Style = $u.Janela.FindResource('BtnIcone')
            $bt.Content = [string][char]0xE711
            $bt.ToolTip = if ($s.Personalizado) { 'Tirar da lista (foi você que adicionou)' } else { 'Tirar da lista (dá pra trazer de volta em "Mostrar ocultos")' }
            [Windows.Automation.AutomationProperties]::SetName($bt, "Tirar $($s.Nome) da lista")
            $bt.Margin = '6,0,0,0'
            $bt.Tag = $s
            $bt.Add_Click({ Remove-KPacoteGui $args[0].Tag })
            [Windows.Controls.Grid]::SetColumn($bt, 1)
            [void]$grade.Children.Add($bt)
            $l.Linha.Child = $grade
            if (-not $primeira) { Set-KCor $l.Linha BorderBrush 'Linha'; $l.Linha.BorderThickness = '0,1,0,0' }
            $primeira = $false

            [void]$sec.Painel.Children.Add($l.Linha)
            $linha = @{ Linha = $l.Linha; Interruptor = $l.Interruptor; Programa = $s; Icone = $l.Icone }
            $script:KLinhasPacotes += $linha
            $grupo.Linhas += $linha
        }
        $script:KGruposPacotes += $grupo
    }
    $ni = @($visiveis | Where-Object Instalado).Count
    $nOcultos = @($script:KSituacaoPacotes | Where-Object { $_.Oculto }).Count
    $u.TxtResumoPacotes.Text = "$($visiveis.Count) pacotes  ·  $ni já instalado(s)  ·  marque o que instalar (pra remover ou atualizar, use Programas)"
    $u.BtnPacOcultos.Content = "Mostrar ocultos ($nOcultos)"
    $u.BtnPacOcultos.Visibility = if ($nOcultos) { 'Visible' } else { 'Collapsed' }
    foreach ($rb in 'RbPresetBasico', 'RbPresetMC', 'RbPresetTecnico', 'RbPresetDev', 'RbPresetRuntimes') { $u[$rb].IsChecked = $false }
    Set-KFiltroPacotes $u.TxtBuscaPac.Text
    Update-KBotaoPacotes
}

function Update-KBotaoPacotes {
    $n = @($script:KLinhasPacotes | Where-Object { $_.Interruptor.IsChecked -and $_.Interruptor.IsEnabled }).Count
    $script:KUi.BtnPacInstalar.Content = if ($n) { "Instalar ($n)" } else { 'Instalar selecionados' }
}

function Set-KFiltroPacotes([string]$Texto) {
    $t = "$Texto".Trim()
    foreach ($g in $script:KGruposPacotes) {
        $vis = 0
        foreach ($l in $g.Linhas) {
            $s = $l.Programa
            $ok = -not $t -or $s.Nome -like "*$t*" -or $s.Descricao -like "*$t*" -or $s.Pacote -like "*$t*"
            $l.Linha.Visibility = if ($ok) { 'Visible' } else { 'Collapsed' }
            if ($ok) { $vis++ }
        }
        $g.Titulo.Visibility = if ($vis) { 'Visible' } else { 'Collapsed' }
        $g.Cartao.Visibility = $g.Titulo.Visibility
    }
}

# Ícones que terminaram de baixar entram nas linhas que estavam com a inicial
function Update-KIconesPacotes {
    foreach ($l in $script:KLinhasPacotes) {
        if ($l.Icone -and $l.Icone.Children[0].Visibility -eq 'Visible') { Set-KImagemIcone $l.Icone (Get-KIconePacote $l.Programa) }
    }
}

function Start-KCarregarPacotes {
    Start-KSegundoPlano 'Pacotes' -Script { @(Get-KSituacaoProgramas) } -AoConcluir {
        param($res)
        $s = @($res | Where-Object { $_ -and $_.PSObject.Properties['Situacao'] })
        if (-not $s) { return }
        $script:KPacotesDesatualizados = $false
        $script:KSituacaoPacotes = $s
        Invoke-KAoMostrar 'PgPacotes' { Update-KListaPacotes }
    }
    Start-KSegundoPlano 'IconesPacotes' -Parametros @{ Dominios = @(Get-KProgramas | ForEach-Object { Get-KDominio $_.Site }) } -Script {
        param($Dominios)
        Save-KIconesSites $Dominios
    } -AoConcluir { Update-KIconesPacotes }
}

function Start-KVerificarPacotes {
    Start-KTarefaGui 'Verificando pacotes' -Script { @(Get-KSituacaoProgramas) } -AoConcluir {
        param($res)
        if ($res) { $script:KPacotesDesatualizados = $false; Update-KListaPacotes @($res) }
    }
}

function Remove-KPacoteGui($Programa) {
    Remove-KPacoteDaLista $Programa.Id
    if ($Programa.Personalizado) { $script:KSituacaoPacotes = @($script:KSituacaoPacotes | Where-Object { $_.Id -ne $Programa.Id }) }
    else { $Programa.Oculto = $true }
    Write-KLog "$($Programa.Nome): fora da lista de pacotes" Info
    $script:KEditor = $null   # editor de perfis remonta com a lista nova
    Update-KListaPacotes
}

# ── Adicionar pacote ──
function Show-KPacoteAchado {
    $u = $script:KUi
    $r = @($script:KFilaPacotes)[0]
    if (-not $r) { Hide-KAdicionarPacote; return }
    $u.TxtPacNome.Text = $r.Nome
    $origem = if ($r.Fonte -eq 'choco') { 'Chocolatey' } elseif ($r.Fonte -eq 'msstore') { 'Microsoft Store (winget)' } else { 'winget' }
    $info = @("$origem  ·  $($r.Pacote)$(if ($r.Editor) { "  ·  $($r.Editor)" })")
    if ($r.Descricao) { $info += $r.Descricao }
    $ja = $r.JaNaLista
    if ($ja -and -not $ja.Oculto) { $info += "Já está na lista, em $($ja.Categoria), como $($ja.Nome)." }
    elseif ($ja) { $info += "Está na lista padrão, mas você tinha tirado: volta pro lugar dele ($($ja.Categoria))." }
    if (@($script:KFilaPacotes).Count -gt 1) { $info += "Depois deste: mais $(@($script:KFilaPacotes).Count - 1)." }
    $u.TxtPacInfo.Text = $info -join "`n"
    $u.GrdPacIcone.Children.Clear()
    [void]$u.GrdPacIcone.Children.Add((New-KIconeLista (Get-KIconePacote $r) (Get-KLetra $r.Nome) 40))

    $u.PnlPacCategorias.Children.Clear()
    foreach ($c in Get-KCategoriasPacotes) {
        $rb = New-Object Windows.Controls.RadioButton
        $rb.Style = $u.Janela.FindResource('Escolha'); $rb.GroupName = 'CategoriaPacote'; $rb.Content = $c
        $rb.IsChecked = ($c -eq $r.Categoria)
        $rb.Add_Checked({ $script:KUi.TxtPacCategoriaNova.Text = ''; Update-KBotaoSalvarPacote })
        [void]$u.PnlPacCategorias.Children.Add($rb)
    }
    $u.TxtPacCategoriaNova.Text = ''
    $u.PnlPacResultado.Visibility = 'Visible'
    $u.BtnPacSalvar.Content = if ($ja -and $ja.Oculto) { 'Trazer de volta' } else { 'Pôr na lista' }
    Update-KBotaoSalvarPacote
    $u.TxtPacNome.Focus() | Out-Null
}

function Get-KCategoriaEscolhida {
    $u = $script:KUi
    $nova = $u.TxtPacCategoriaNova.Text.Trim()
    if ($nova) { return $nova }
    ($u.PnlPacCategorias.Children | Where-Object IsChecked | Select-Object -First 1).Content
}

function Update-KBotaoSalvarPacote {
    $u = $script:KUi
    $r = @($script:KFilaPacotes)[0]
    $u.BtnPacSalvar.IsEnabled = [bool]($r -and (Get-KCategoriaEscolhida) -and $u.TxtPacNome.Text.Trim() -and -not ($r.JaNaLista -and -not $r.JaNaLista.Oculto))
}

function Hide-KAdicionarPacote {
    $u = $script:KUi
    $script:KFilaPacotes = @()
    $u.PnlAddPacote.Visibility = 'Collapsed'
    $u.PnlPacResultado.Visibility = 'Collapsed'
    $u.TxtPacLinha.Text = ''
}

function Find-KPacoteGui {
    $t = $script:KUi.TxtPacLinha.Text.Trim()
    if (-not $t) { Set-KStatus 'Cole a linha do winget ou do Chocolatey'; return }
    $script:KUi.PnlPacResultado.Visibility = 'Collapsed'
    Start-KTarefaGui 'Buscando pacote' -Parametros @{ Texto = $t } -Script {
        param($Texto)
        $achados = @(Find-KPacote $Texto)
        Save-KIconesSites @($achados | ForEach-Object { Get-KDominio $_.Site })
        $achados
    } -AoConcluir {
        param($res)
        $script:KFilaPacotes = @($res | Where-Object { $_ -and $_.PSObject.Properties['Pacote'] })
        if (-not $script:KFilaPacotes) { Set-KStatus 'Não achei esse pacote. Confira o Id (winget search / choco search).'; return }
        Show-KPacoteAchado
    }
}

function Save-KPacoteGui {
    $u = $script:KUi
    $r = @($script:KFilaPacotes)[0]
    $cat = Get-KCategoriaEscolhida
    if (-not $r -or -not $cat) { return }
    Add-KPacotePersonalizado -Pacote $r.Pacote -Fonte $r.Fonte -Nome $u.TxtPacNome.Text.Trim() -Descricao "$($r.Descricao)" -Categoria $cat -Site "$($r.Site)" | Out-Null
    $script:KFilaPacotes = @($script:KFilaPacotes | Select-Object -Skip 1)
    $script:KEditor = $null
    if ($script:KFilaPacotes) { Show-KPacoteAchado } else { Hide-KAdicionarPacote }
    Start-KCarregarPacotes   # relê a situação (o novo pode já estar instalado)
}

function Initialize-KPaginaPacotes {
    $ui = $script:KUi
    Register-KBotaoAcao 'BtnPacVerificar', 'BtnPacInstalar', 'BtnPacBuscar'
    $ui.NavPacotes.Add_Checked({ if (-not $script:KSituacaoPacotes -or $script:KPacotesDesatualizados) { Start-KCarregarPacotes } })
    $ui.BtnPacVerificar.Add_Click({ Start-KVerificarPacotes })
    $ui.TxtBuscaPac.Add_TextChanged({
        $t = $script:KUi.TxtBuscaPac.Text
        $script:KUi.TxtBuscaPacDica.Visibility = if ($t) { 'Collapsed' } else { 'Visible' }
        if ($script:KGruposPacotes) { Set-KFiltroPacotes $t }
    })
    $marcarPreset = {
        param($rb)
        foreach ($l in $script:KLinhasPacotes) {
            if ($l.Programa.Instalado -or -not $l.Interruptor.IsEnabled) { continue }
            $l.Interruptor.IsChecked = $l.Programa.Presets -contains $rb.Tag
        }
    }
    foreach ($rb in 'RbPresetBasico', 'RbPresetMC', 'RbPresetTecnico', 'RbPresetDev', 'RbPresetRuntimes') { $ui[$rb].Add_Click($marcarPreset) }
    $ui.BtnPacMarcar.Add_Click({
        # Só o que está aparecendo (respeita o filtro)
        foreach ($l in $script:KLinhasPacotes) { if ($l.Interruptor.IsEnabled -and $l.Linha.Visibility -eq 'Visible') { $l.Interruptor.IsChecked = $true } }
    })
    $ui.BtnPacDesmarcar.Add_Click({
        foreach ($l in $script:KLinhasPacotes) { $l.Interruptor.IsChecked = $false }
        foreach ($rb in 'RbPresetBasico', 'RbPresetMC', 'RbPresetTecnico', 'RbPresetDev', 'RbPresetRuntimes') { $script:KUi[$rb].IsChecked = $false }
    })
    $ui.BtnPacOcultos.Add_Click({
        Restore-KPacotesOcultos
        foreach ($s in $script:KSituacaoPacotes) { $s.Oculto = $false }
        $script:KEditor = $null
        Update-KListaPacotes
    })
    $ui.BtnPacInstalar.Add_Click({
        $instalar = @($script:KLinhasPacotes | Where-Object { $_.Interruptor.IsChecked -and $_.Interruptor.IsEnabled } | ForEach-Object Programa)
        if (-not $instalar) { Set-KStatus 'Marque ao menos um pacote'; return }
        $msg = "Instalar $($instalar.Count) pacote(s)?`n`n$(Format-KListaCurta @($instalar | ForEach-Object Nome))"
        if ($instalar | Where-Object Fonte -eq 'odt') { $msg += "`n`nO Microsoft 365 baixa uns 3 GB e leva de 10 a 30 min." }
        if ($instalar | Where-Object Fonte -eq 'choco') { $msg += "`n`nPacotes do Chocolatey: se ele não estiver no PC, é instalado antes (instalador oficial)." }
        if ((Confirm-KGui $msg 'Pacotes') -ne 'Yes') { return }
        Start-KTarefaGui 'Instalando pacotes' -Fila Instalador -Parametros @{ Instalar = @($instalar | ForEach-Object Id) } -Script {
            param($Instalar)
            Write-KLog 'Pacotes' Titulo
            Invoke-KProgramas -Instalar $Instalar
            @(Get-KSituacaoProgramas)
        } -AoConcluir {
            param($res)
            if ($res) { Update-KListaPacotes @($res) }
            $script:KApps = $null   # a página Programas relê ao entrar
        }
    })

    # Adicionar
    $ui.BtnPacAdicionar.Add_Click({
        $u = $script:KUi
        if ($u.PnlAddPacote.Visibility -eq 'Visible') { Hide-KAdicionarPacote; return }
        $u.PnlAddPacote.Visibility = 'Visible'
        $u.TxtPacLinha.Focus() | Out-Null
    })
    $ui.BtnPacCancelar.Add_Click({ Hide-KAdicionarPacote })
    $ui.BtnPacBuscar.Add_Click({ Find-KPacoteGui })
    $ui.TxtPacLinha.Add_KeyDown({
        param($s, $e)
        if ($e.Key -eq 'Return') { Find-KPacoteGui }
        if ($e.Key -eq 'Escape') { Hide-KAdicionarPacote }
    })
    $ui.TxtPacNome.Add_TextChanged({ Update-KBotaoSalvarPacote })
    $ui.TxtPacCategoriaNova.Add_TextChanged({
        if ($script:KUi.TxtPacCategoriaNova.Text.Trim()) { foreach ($rb in $script:KUi.PnlPacCategorias.Children) { $rb.IsChecked = $false } }
        Update-KBotaoSalvarPacote
    })
    $ui.BtnPacSalvar.Add_Click({ Save-KPacoteGui })
}
