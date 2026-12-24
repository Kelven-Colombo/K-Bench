# ── Página Pacotes: catálogo pra instalar ──
# Lista por categoria, com ícone do site oficial, presets e filtro.
# O usuário pode tirar qualquer pacote da lista e adicionar outros
# colando a linha do winget ou do Chocolatey.

function Update-KListaPacotes {
    param($Situacoes)
    $u = $script:KUi
    if ($null -ne $Situacoes) { $script:KSituacaoPacotes = @($Situacoes) }
    # Mantém o que estava marcado ao redesenhar (tirar/adicionar pacote)
    Complete-KDesenho 'Pacotes'
    $marcados = @($script:KLinhasPacotes | Where-Object { $_.Interruptor.IsChecked -and $_.Interruptor.IsEnabled } | ForEach-Object { $_.Programa.Id })
    $u.PnlPacotes.Children.Clear()
    $script:KLinhasPacotes = New-Object System.Collections.Generic.List[object]
    $script:KGruposPacotes = New-Object System.Collections.Generic.List[object]
    $visiveis = @($script:KSituacaoPacotes | Where-Object { -not $_.Oculto })
    $ni = @($visiveis | Where-Object Instalado).Count
    $nOcultos = @($script:KSituacaoPacotes | Where-Object { $_.Oculto }).Count
    $u.TxtResumoPacotes.Text = "$($visiveis.Count) pacotes  ·  $ni já instalado(s)  ·  marque o que instalar (pra remover ou atualizar, use Programas)"
    $u.BtnPacOcultos.Content = "Mostrar ocultos ($nOcultos)"
    $u.BtnPacOcultos.Visibility = if ($nOcultos) { 'Visible' } else { 'Collapsed' }
    foreach ($rb in 'RbPresetBasico', 'RbPresetMC', 'RbPresetTecnico', 'RbPresetDev', 'RbPresetRuntimes') { $u[$rb].IsChecked = $false }
    Update-KBotaoPacotes
    Start-KDesenho 'Pacotes' @($visiveis | Group-Object Categoria | ForEach-Object { $_.Group }) -Estado @{ Marcados = $marcados; Grupo = $null; Nome = $null } `
        -Cada { param($s, $e) Add-KLinhaPacote $s $e } -Fim { if ($script:KUi.TxtBuscaPac.Text.Trim()) { Set-KFiltroPacotes $script:KUi.TxtBuscaPac.Text }; Update-KBotaoPacotes }
}

function Add-KLinhaPacote($s, [hashtable]$Estado) {
    $u = $script:KUi
    $primeira = $Estado.Nome -ne $s.Categoria
    if ($primeira) {
        $sec = Add-KSecaoCartao $u.PnlPacotes $s.Categoria '16,4,8,4'
        $Estado.Nome = $s.Categoria
        $Estado.Grupo = @{ Titulo = $sec.Titulo; Cartao = $sec.Cartao; Painel = $sec.Painel; Linhas = (New-Object System.Collections.Generic.List[object]) }
        $script:KGruposPacotes.Add($Estado.Grupo)
    }
    $fonte = @{ msstore = 'Microsoft Store'; feat = 'Recurso do Windows'; odt = 'Download da Microsoft'; choco = 'Chocolatey' }
    $etq, $cor = switch ($s.Situacao) {
        'Instalado'  { 'Instalado', 'Ok' }
        'Parcial'    { 'Instalado em parte', 'Atencao' }
        'Sem winget' { 'Precisa do winget', 'Neutro' }
        default      { $null, $null }
    }
    # Interruptor = "instalar". Tudo começa desligado; o que já está instalado fica travado (remover é na página Programas)
    $l = New-KLinhaInterruptor $s.Nome $s.Descricao $s ($Estado.Marcados -contains $s.Id) $etq $cor $primeira $fonte[$s.Fonte] 'Neutro' -TextoLigar 'Vai instalar' `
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

    [void]$Estado.Grupo.Painel.Children.Add($l.Linha)
    $linha = @{ Linha = $l.Linha; Interruptor = $l.Interruptor; Programa = $s; Icone = $l.Icone }
    $script:KLinhasPacotes.Add($linha)
    $Estado.Grupo.Linhas.Add($linha)
}

function Update-KBotaoPacotes {
    $n = @($script:KLinhasPacotes | Where-Object { $_.Interruptor.IsChecked -and $_.Interruptor.IsEnabled }).Count
    $script:KUi.BtnPacInstalar.Content = if ($n) { "Instalar ($n)" } else { 'Instalar selecionados' }
}

function Set-KFiltroPacotes([string]$Texto) {
    $t = "$Texto".Trim()
    Complete-KDesenho 'Pacotes'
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
        Update-KListaPacotes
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
    $u.ScrPacBusca.Visibility = 'Collapsed'; $u.TxtPacBuscaResumo.Visibility = 'Collapsed'
    $u.PnlPacResultado.Visibility = 'Visible'
    Start-KEntrada $u.PnlPacResultado -Y 6 -Ms 160
    $u.BtnPacSalvar.Visibility = 'Visible'
    $u.BtnPacCancelar.Content = if ($script:KBuscaPacotes) { 'Voltar aos resultados' } else { 'Cancelar' }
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
    $script:KBuscaPacotes = @()
    $u.PnlAddPacote.Visibility = 'Collapsed'
    $u.PnlPacResultado.Visibility = 'Collapsed'
    $u.BtnPacSalvar.Visibility = 'Collapsed'
    $u.ScrPacBusca.Visibility = 'Collapsed'; $u.TxtPacBuscaResumo.Visibility = 'Collapsed'
    $u.PnlPacBusca.Children.Clear()
    $u.TxtPacLinha.Text = ''
}

# Fecha o formulário de "pôr na lista" e volta pros resultados da busca (se tiver)
function Hide-KFormPacote {
    $u = $script:KUi
    $script:KFilaPacotes = @()
    if (-not $script:KBuscaPacotes) { Hide-KAdicionarPacote; return }
    $u.PnlPacResultado.Visibility = 'Collapsed'
    $u.BtnPacSalvar.Visibility = 'Collapsed'
    $u.BtnPacCancelar.Content = 'Fechar'
    Show-KBuscaPacotes
}

function Open-KBuscaPacotes([string]$Texto) {
    $u = $script:KUi
    $u.PnlAddPacote.Visibility = 'Visible'
    Start-KEntrada $u.PnlAddPacote -Y 6 -Ms 160
    if ($Texto) { $u.TxtPacLinha.Text = $Texto; Find-KPacoteGui } else { $u.TxtPacLinha.Focus() | Out-Null }
}

# ── Resultados da busca na internet ──
function Show-KBuscaPacotes {
    $u = $script:KUi
    $u.PnlPacBusca.Children.Clear()
    $res = @($script:KBuscaPacotes)
    $nW = @($res | Where-Object Fonte -ne 'choco').Count; $nC = @($res | Where-Object Fonte -eq 'choco').Count
    $u.TxtPacBuscaResumo.Text = if ($res) { "`"$($script:KBuscaTexto)`": $nW no winget e na Microsoft Store  ·  $nC no Chocolatey" } else { "Nada encontrado pra `"$($script:KBuscaTexto)`". Tente outro nome (em inglês costuma achar mais)." }
    $u.TxtPacBuscaResumo.Visibility = 'Visible'
    $u.ScrPacBusca.Visibility = if ($res) { 'Visible' } else { 'Collapsed' }
    $origem = @{ winget = 'winget'; msstore = 'Microsoft Store'; choco = 'Chocolatey' }
    foreach ($g in @(@('WINGET E MICROSOFT STORE', @($res | Where-Object Fonte -ne 'choco')), @('CHOCOLATEY', @($res | Where-Object Fonte -eq 'choco')))) {
        if (-not $g[1]) { continue }
        $tt = New-Object Windows.Controls.TextBlock
        $tt.Text = $g[0]; $tt.Style = $u.Janela.FindResource('Secao'); $tt.Margin = '0,10,0,2'
        [void]$u.PnlPacBusca.Children.Add($tt)
        $primeira = $true
        foreach ($r in $g[1]) {
            $sit = if ($r.NaLista) { @($script:KSituacaoPacotes | Where-Object Id -eq $r.NaLista.Id)[0] }
            $grade = New-Object Windows.Controls.Grid
            $grade.Margin = '0,8'
            foreach ($w in 'Auto', '*', 'Auto') { [void]$grade.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = $w })) }
            $ic = New-KIconeLista (Get-KIconePacote $r) (Get-KLetra $r.Nome) 32
            $ic.Margin = '0,0,12,0'; $ic.VerticalAlignment = 'Top'
            [void]$grade.Children.Add($ic)

            $sp = New-Object Windows.Controls.StackPanel
            $l1 = New-Object Windows.Controls.WrapPanel
            $nm = New-Object Windows.Controls.TextBlock
            $nm.Text = $r.Nome; $nm.FontWeight = 'SemiBold'; $nm.Margin = '0,0,8,2'; $nm.VerticalAlignment = 'Center'
            [void]$l1.Children.Add($nm)
            if ($r.Recomendado) { [void]$l1.Children.Add((New-KPilula 'Recomendado' 'Ok')) }
            [void]$l1.Children.Add((New-KPilula $origem[$r.Fonte] 'Neutro'))
            foreach ($a in @($r.Avisos)) { if ($a) { [void]$l1.Children.Add((New-KPilula $a 'Atencao')) } }
            if ($sit -and $sit.Instalado) { [void]$l1.Children.Add((New-KPilula 'Instalado' 'Ok')) }
            elseif ($r.NaLista) { [void]$l1.Children.Add((New-KPilula 'Já está na lista' 'Marca')) }
            [void]$sp.Children.Add($l1)
            $l2 = New-Object Windows.Controls.TextBlock
            $l2.Text = (@($r.Pacote, $(if ($r.Versao) { "versão $($r.Versao)" })) | Where-Object { $_ }) -join '  ·  '
            $l2.FontSize = 12; Set-KCor $l2 Foreground 'Texto3'
            [void]$sp.Children.Add($l2)
            if ($r.Descricao) {
                $l3 = New-Object Windows.Controls.TextBlock
                $l3.Text = $r.Descricao; $l3.FontSize = 12.5; $l3.TextTrimming = 'CharacterEllipsis'; $l3.ToolTip = $r.Descricao; $l3.Margin = '0,2,0,0'
                Set-KCor $l3 Foreground 'Texto2'
                [void]$sp.Children.Add($l3)
            }
            [Windows.Controls.Grid]::SetColumn($sp, 1)
            [void]$grade.Children.Add($sp)

            $bts = New-Object Windows.Controls.StackPanel
            $bts.Orientation = 'Horizontal'; $bts.VerticalAlignment = 'Center'; $bts.Margin = '12,0,0,0'
            if (-not $r.NaLista) {
                $bl = New-Object Windows.Controls.Button
                $bl.Style = $u.Janela.FindResource('BtnMini'); $bl.Content = 'Pôr na lista'; $bl.Tag = $r; $bl.Margin = '0,0,6,0'
                $bl.ToolTip = 'Guarda na lista de pacotes (e nos perfis), na categoria que você escolher'
                $bl.Add_Click({ Find-KPacoteGui (Get-KLinhaPacote $args[0].Tag.Pacote $args[0].Tag.Fonte) })
                [void]$bts.Children.Add($bl)
            }
            $bi = New-Object Windows.Controls.Button
            $bi.Style = $u.Janela.FindResource('BtnMini'); $bi.Content = 'Instalar'; $bi.Tag = $r; $bi.Margin = '0'
            $bi.IsEnabled = -not ($sit -and $sit.Instalado)
            [Windows.Automation.AutomationProperties]::SetName($bi, "Instalar $($r.Nome)")
            $bi.Add_Click({ Install-KPacoteBuscaGui $args[0].Tag })
            [void]$bts.Children.Add($bi)
            [Windows.Controls.Grid]::SetColumn($bts, 2)
            [void]$grade.Children.Add($bts)

            $bd = New-Object Windows.Controls.Border
            if (-not $primeira) { Set-KCor $bd BorderBrush 'Linha'; $bd.BorderThickness = '0,1,0,0' }
            $primeira = $false
            $bd.Child = $grade
            [void]$u.PnlPacBusca.Children.Add($bd)
        }
    }
}

function Install-KPacoteBuscaGui($R) {
    $origem = @{ winget = 'winget'; msstore = 'Microsoft Store'; choco = 'Chocolatey' }[$R.Fonte]
    $msg = "Instalar $($R.Nome)?`n`n$($R.Pacote)  ·  $origem$(if ($R.Versao) { "  ·  versão $($R.Versao)" })"
    if ($R.Fonte -eq 'choco') { $msg += "`n`nSe o Chocolatey não estiver no PC, é instalado antes (instalador oficial)." }
    if ((Confirm-KGui $msg 'Pacotes') -ne 'Yes') { return }
    $id = if ($R.NaLista) { $R.NaLista.Id } else { "$($R.Fonte):$($R.Pacote)" }
    $avulso = if ($R.NaLista) { $null } else { @{ Nome = $R.Nome; Pacote = $R.Pacote; Fonte = $R.Fonte; Site = "$($R.Site)" } }
    Start-KTarefaGui "Instalando $($R.Nome)" -Fila Instalador -Parametros @{ Id = $id; Avulso = $avulso } -Script {
        param($Id, $Avulso)
        Write-KLog 'Pacotes' Titulo
        Invoke-KProgramas -Instalar @($Id) -Avulsos @($Avulso)
        @(Get-KSituacaoProgramas)
    } -AoConcluir {
        param($res)
        if ($res) { Update-KListaPacotes @($res) }
        $script:KApps = $null   # a página Programas relê ao entrar
        if ($script:KBuscaPacotes -and $script:KUi.ScrPacBusca.Visibility -eq 'Visible') { Show-KBuscaPacotes }
    }
}

function Find-KPacoteGui([string]$Linha) {
    $u = $script:KUi
    $t = if ($Linha) { $Linha } else { $u.TxtPacLinha.Text.Trim() }
    if (-not $t) { Set-KStatus 'Digite o nome do programa'; return }
    # Nome solto: procura nos dois gerenciadores e lista os resultados
    if (-not $Linha -and $t -notmatch '^(winget|choco|cinst)(\.exe)?\s') {
        $script:KBuscaTexto = $t
        $u.PnlPacResultado.Visibility = 'Collapsed'; $u.BtnPacSalvar.Visibility = 'Collapsed'; $u.BtnPacCancelar.Content = 'Fechar'
        $u.TxtPacBuscaResumo.Text = "Procurando `"$t`" no winget e no Chocolatey…"; $u.TxtPacBuscaResumo.Visibility = 'Visible'
        $u.ScrPacBusca.Visibility = 'Collapsed'
        Start-KTarefaGui 'Procurando pacotes' -Parametros @{ Texto = $t } -Script {
            param($Texto)
            $res = @(Search-KPacotes $Texto)
            Save-KIconesSites @($res | ForEach-Object { Get-KDominio $_.Site } | Where-Object { $_ })
            $res
        } -AoConcluir {
            param($res)
            $script:KBuscaPacotes = @($res | Where-Object { $_ -and $_.PSObject.Properties['Pacote'] })
            Show-KBuscaPacotes
        }
        return
    }
    # Linha do winget/Chocolatey (ou "Pôr na lista" de um resultado): pacote exato, vai pro formulário
    $u.PnlPacResultado.Visibility = 'Collapsed'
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
    $novo = Add-KPacotePersonalizado -Pacote $r.Pacote -Fonte $r.Fonte -Nome $u.TxtPacNome.Text.Trim() -Descricao "$($r.Descricao)" -Categoria $cat -Site "$($r.Site)"
    # O resultado da busca passa a aparecer como "já está na lista"
    foreach ($b in @($script:KBuscaPacotes | Where-Object { $_.Pacote -eq $r.Pacote -and $_.Fonte -eq $r.Fonte })) { $b.NaLista = [pscustomobject]@{ Id = $novo } }
    $script:KFilaPacotes = @($script:KFilaPacotes | Select-Object -Skip 1)
    $script:KEditor = $null
    if ($script:KFilaPacotes) { Show-KPacoteAchado } else { Hide-KFormPacote }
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
        Complete-KDesenho 'Pacotes'
        foreach ($l in $script:KLinhasPacotes) {
            if ($l.Programa.Instalado -or -not $l.Interruptor.IsEnabled) { continue }
            $l.Interruptor.IsChecked = $l.Programa.Presets -contains $rb.Tag
        }
    }
    foreach ($rb in 'RbPresetBasico', 'RbPresetMC', 'RbPresetTecnico', 'RbPresetDev', 'RbPresetRuntimes') { $ui[$rb].Add_Click($marcarPreset) }
    Initialize-KBarraSelecao $ui.BarSelPacotes { Complete-KDesenho 'Pacotes'; $script:KUi.PnlPacotes } -Depois {
        param($Modo)
        foreach ($rb in 'RbPresetBasico', 'RbPresetMC', 'RbPresetTecnico', 'RbPresetDev', 'RbPresetRuntimes') { $script:KUi[$rb].IsChecked = $false }
    }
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
        Open-KBuscaPacotes $u.TxtBuscaPac.Text.Trim()
    })
    $ui.BtnPacCancelar.Add_Click({ if ($script:KUi.PnlPacResultado.Visibility -eq 'Visible') { Hide-KFormPacote } else { Hide-KAdicionarPacote } })
    $ui.TxtBuscaPac.Add_KeyDown({
        param($s, $e)
        if ($e.Key -eq 'Return' -and $s.Text.Trim()) { Open-KBuscaPacotes $s.Text.Trim() }
    })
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
