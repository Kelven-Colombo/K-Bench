# ============================================================
#  Pacotes (catálogo + os que o usuário adicionou): instalar,
#  desinstalar e atualizar. winget e Chocolatey pros pacotes,
#  recurso do Windows pro .NET 3.5 e Office Deployment Tool
#  (CDN oficial da Microsoft) pro Microsoft 365.
#  O winget em si fica em Winget.ps1; o Chocolatey em Chocolatey.ps1.
# ============================================================

function Get-KOfficeInstalado {
    $ids = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -Name ProductReleaseIds -ErrorAction SilentlyContinue).ProductReleaseIds
    @("$ids" -split ',' | Where-Object { $_ })
}

function Test-KRecursoAtivo([string]$Nome) {
    # .NET 3.5 pelo registro: o Win32_OptionalFeature leva ~3 s
    if ($Nome -eq 'NetFx3') {
        return ((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v3.5' -Name Install -ErrorAction SilentlyContinue).Install -eq 1)
    }
    $f = Get-CimInstance Win32_OptionalFeature -Filter "Name='$Nome'" -ErrorAction SilentlyContinue
    [bool]($f -and $f.InstallState -eq 1)
}

# ── Situação ───────────────────────────────────────────────────
function Get-KSituacaoProgramas {
    $temWinget = [bool](Get-KCaminhoWinget)
    $inst = Get-KPacotesInstalados
    $office = Get-KOfficeInstalado
    foreach ($p in Get-KProgramas) {
        $pacotes = @($p.Pacote -split ',')
        $n = switch ($p.Fonte) {
            'odt'   { [int]($office -contains $p.Pacote) }
            'feat'  { [int](Test-KRecursoAtivo $p.Pacote) }
            'choco' { [int](Test-KChocoInstalado $p.Pacote) }
            default {
                if ($p.Arquivo -and (Test-Path ([Environment]::ExpandEnvironmentVariables($p.Arquivo)))) { $pacotes.Count }
                else { @($pacotes | Where-Object { $inst.Contains($_) }).Count }
            }
        }
        $sit = if ($n -ge $pacotes.Count) { 'Instalado' } elseif ($n -gt 0) { 'Parcial' }
               elseif ($p.Fonte -in 'winget', 'msstore' -and -not $temWinget) { 'Sem winget' } else { 'Não instalado' }
        $o = $p.PSObject.Copy()
        $o | Add-Member NoteProperty Situacao $sit
        $o | Add-Member NoteProperty Instalado ($sit -eq 'Instalado')
        $o
    }
}

# ── Microsoft 365 (ODT) ────────────────────────────────────────
function Invoke-KOffice {
    param([Parameter(Mandatory)][string]$Produto, [switch]$Remover)
    $dir = Join-Path $KB.Raiz 'cache\odt'
    try { $setup = Get-KDownload 'https://officecdn.microsoft.com/pr/wsus/setup.exe' (Join-Path $dir 'setup.exe') -Assinatura }
    catch { Write-KLog "Office Deployment Tool: $($_.Exception.Message)" Erro; return $false }

    $cfg = Join-Path $dir 'config.xml'
    $xml = if ($Remover) {
        '<Configuration><Remove All="TRUE"/><Display Level="None" AcceptEULA="TRUE"/></Configuration>'
    } else {
        # Sem OneDrive/Teams/Skype/Access/Publisher; idioma do Windows (português se não achar)
        @"
<Configuration>
  <Add OfficeClientEdition="64" Channel="Current">
    <Product ID="$Produto">
      <Language ID="MatchOS" Fallback="pt-br"/>
      <ExcludeApp ID="Access"/><ExcludeApp ID="Groove"/><ExcludeApp ID="Lync"/><ExcludeApp ID="OneDrive"/>
      <ExcludeApp ID="Publisher"/><ExcludeApp ID="Teams"/><ExcludeApp ID="Bing"/>
    </Product>
  </Add>
  <Updates Enabled="TRUE" Channel="Current"/>
  <Display Level="None" AcceptEULA="TRUE"/>
  <Property Name="FORCEAPPSHUTDOWN" Value="TRUE"/>
</Configuration>
"@
    }
    Set-Content -LiteralPath $cfg -Value $xml -Encoding UTF8
    Write-KLog "$(if ($Remover) { 'Removendo' } else { 'Baixando e instalando' }) o Microsoft 365 (pode levar 10-30 min)" Info
    $r = Invoke-KNativo $setup @('/configure', "`"$cfg`"") -TimeoutMin 120
    $tem = (Get-KOfficeInstalado) -contains $Produto
    if ($Remover) { -not (Get-KOfficeInstalado) } else {
        if ($tem) { Write-KLog 'Microsoft 365 instalado. Abra o Word e entre com a conta do cliente pra ativar.' OK }
        else { Write-KLog "Microsoft 365 não instalou (código $($r.Codigo)). Detalhes em %TEMP%\<PC>-*.log do Office." Erro }
        $tem
    }
}

# ── Instalar / desinstalar ─────────────────────────────────────
function Get-KProgramaPorId([string]$Id) {
    $p = Get-KProgramas | Where-Object Id -eq $Id
    if (-not $p) { Write-KLog "Programa desconhecido: $Id (veja -ListarProgramas)" Erro }
    $p
}

function Install-KPrograma {
    param([Parameter(Mandatory)]$Programa)
    $p = if ($Programa -is [string]) { Get-KProgramaPorId $Programa } else { $Programa }
    if (-not $p) { return 'Erro' }
    Write-KLog "Instalando $($p.Nome)" Info
    switch ($p.Fonte) {
        'odt' { return $(if (Invoke-KOffice $p.Pacote) { 'OK' } else { 'Erro' }) }
        'feat' {
            try {
                $r = Enable-WindowsOptionalFeature -Online -FeatureName $p.Pacote -All -NoRestart -ErrorAction Stop
                Write-KLog "$($p.Nome): instalado" OK
                return $(if ($r.RestartNeeded) { 'Reinicio' } else { 'OK' })
            } catch { Write-KLog "$($p.Nome): $($_.Exception.Message)" Erro; return 'Erro' }
        }
    }
    $final = 'OK'
    foreach ($pk in $p.Pacote -split ',') {
        if ($p.Fonte -eq 'choco') {
            $r = Invoke-KChoco install $pk
        } elseif ($p.Fonte -eq 'winget') {
            # Pra máquina toda (vale pra todas as contas e o admin consegue desinstalar depois),
            # menos quando o instalador "da máquina" é o portátil: um zip solto numa pasta do winget,
            # sem atalho nenhum (o Telegram é assim). Aí vai o instalador normal, pro usuário.
            $tipoMaquina = Get-KTipoInstaladorWinget $pk $p.Fonte 'machine'
            $r = if ($tipoMaquina -eq 'portable') {
                Write-KLog "$pk pra máquina toda é só a versão portátil (sem atalho): instalando pro usuário" Detalhe
                [pscustomobject]@{ Resultado = 'SemInstalador'; Hex = '' }
            } else { Invoke-KWinget install $pk $p.Fonte -Escopo machine -Custom $p.Custom -Override $p.Override }
            # Instalação pro usuário: se o K-Bench roda elevado com OUTRA conta (admin do técnico), iria pro perfil errado
            $comoUsuario = (Test-KAdmin) -and (Test-KOutraContaLogada)
            if ($r.Resultado -in 'SemInstalador', 'NaoSuporta' -and -not $comoUsuario) {
                Write-KLog "$pk não instala pra máquina toda: instalando pro usuário" Detalhe
                $r = Invoke-KWinget install $pk $p.Fonte -Custom $p.Custom -Override $p.Override
            }
            # Instalador que recusa administrador, ou instalação por usuário com outra conta elevada:
            # roda como o usuário logado, sem elevação
            if (($r.Resultado -in 'RecusaAdmin', 'NaoSuporta' -or ($comoUsuario -and $r.Resultado -eq 'SemInstalador')) -and (Test-KAdmin)) {
                Write-KLog "$pk`: instalando como o usuário logado ($((Get-CimInstance Win32_ComputerSystem).UserName))" Detalhe
                $arg = @('install', '--id', "`"$pk`"", '--exact', '--source', $p.Fonte)
                if ($p.Override) { $arg += '--override', "`"$($p.Override)`"" } elseif ($p.Custom) { $arg += '--custom', "`"$($p.Custom)`"" }
                $u = Invoke-KWingetComoUsuario ($arg + @('--silent', '--disable-interactivity', '--accept-source-agreements', '--accept-package-agreements'))
                if ($u) { $r = $u }
            }
        } else { $r = Invoke-KWinget install $pk $p.Fonte }
        switch ($r.Resultado) {
            { $_ -in 'OK', 'JaInstalado', 'Atual' } { break }
            'Reinicio' { if ($final -eq 'OK') { $final = 'Reinicio' } }
            default { $final = 'Erro'; Write-KLog "$pk`: falhou ($($r.Hex))" Erro }
        }
    }
    if ($final -ne 'Erro') { Write-KLog "$($p.Nome): instalado$(if ($final -eq 'Reinicio') { ' (falta reiniciar)' })" OK }
    $final
}

function Uninstall-KPrograma {
    param([Parameter(Mandatory)]$Programa)
    $p = if ($Programa -is [string]) { Get-KProgramaPorId $Programa } else { $Programa }
    if (-not $p) { return 'Erro' }
    if ($p.SemDesinstalar) { Write-KLog "$($p.Nome) não tem desinstalador: fica como está" Aviso; return 'Ignorado' }
    Write-KLog "Desinstalando $($p.Nome)" Info
    switch ($p.Fonte) {
        'odt' { return $(if (Invoke-KOffice $p.Pacote -Remover) { 'OK' } else { 'Erro' }) }
        'feat' {
            try { Disable-WindowsOptionalFeature -Online -FeatureName $p.Pacote -NoRestart -ErrorAction Stop | Out-Null; Write-KLog "$($p.Nome): removido" OK; return 'OK' }
            catch { Write-KLog "$($p.Nome): $($_.Exception.Message)" Erro; return 'Erro' }
        }
    }
    $final = 'OK'
    $pacotes = @($p.Pacote -split ','); [array]::Reverse($pacotes)
    foreach ($pk in $pacotes) {
        if ($p.Fonte -eq 'choco') { $r = Invoke-KChoco uninstall $pk }
        else {
            $r = Invoke-KWinget uninstall $pk $p.Fonte
            if ($r.Resultado -eq 'EscopoUsuario') {
                Write-KLog 'Instalado só pro usuário: desinstalando sem elevação' Detalhe
                $u = Invoke-KWingetComoUsuario @('uninstall', '--id', "`"$pk`"", '--exact', '--silent', '--disable-interactivity', '--accept-source-agreements')
                if ($u) { $r = $u }
            }
        }
        if ($r.Resultado -notin 'OK', 'NaoEncontrado', 'Reinicio') { $final = 'Erro'; Write-KLog "$pk`: falhou ($($r.Hex))" Erro }
    }
    if ($final -eq 'OK') { Write-KLog "$($p.Nome): desinstalado" OK }
    $final
}

# ── Atualizar ──────────────────────────────────────────────────
# Um por um (dá pra mostrar o progresso real e o que falhou). Sem lista = tudo que o winget achar.
function Update-KProgramas {
    param([object[]]$Atualizacoes)
    if (-not (Install-KWinget)) { return }
    if (-not $PSBoundParameters.ContainsKey('Atualizacoes')) {
        Write-KLog 'Procurando atualizações (winget)' Info
        $Atualizacoes = @(Get-KAtualizacoesWinget)
    }
    $Atualizacoes = @($Atualizacoes | Where-Object { $_ -and $_.Id })
    if (-not $Atualizacoes) { Write-KLog 'Tudo atualizado' OK; return }
    $res = @{ OK = 0; Erro = 0; Reinicio = 0 }
    Start-KEtapas $Atualizacoes.Count 'Atualizando'
    foreach ($u in $Atualizacoes) {
        Step-KEtapa $u.Nome
        Write-KLog "$($u.Nome): $($u.Versao) → $($u.Disponivel)" Info
        $fonte = if ($u.Fonte -in 'winget', 'msstore') { $u.Fonte } else { $null }
        $r = Invoke-KWinget upgrade $u.Id $fonte
        if ($r.Resultado -eq 'EscopoUsuario') {
            Write-KLog 'Instalado só pro usuário: atualizando sem elevação' Detalhe
            $c = Invoke-KWingetComoUsuario @('upgrade', '--id', "`"$($u.Id)`"", '--exact', '--silent', '--disable-interactivity', '--accept-source-agreements', '--accept-package-agreements')
            if ($c) { $r = $c }
        }
        switch ($r.Resultado) {
            { $_ -in 'OK', 'Atual', 'JaInstalado' } { $res.OK++; Write-KLog "$($u.Nome): atualizado" OK }
            'Reinicio' { $res.OK++; $res.Reinicio++; Write-KLog "$($u.Nome): atualizado (falta reiniciar)" OK }
            default { $res.Erro++; Write-KLog "$($u.Nome): não atualizou ($($r.Hex))" Erro }
        }
    }
    Stop-KEtapas
    if ($res.OK) { Invoke-KLimpezaPosAtualizacao }
    Write-KLog "Atualizações: $($res.OK) concluída(s)$(if ($res.Erro) { ", $($res.Erro) com erro" })" $(if ($res.Erro) { 'Aviso' } else { 'OK' })
    if ($res.Reinicio) { Write-KLog 'Reinicie o PC pra concluir algumas atualizações.' Aviso }
}

function Invoke-KProgramas {
    param([string[]]$Instalar = @(), [string[]]$Desinstalar = @(), [object[]]$Avulsos = @())
    # Avulsos: pacotes achados na busca que não estão na lista (@{ Nome; Pacote; Fonte })
    $cat = @(Get-KProgramas) + @($Avulsos | Where-Object { $_ } | ForEach-Object {
        [pscustomobject]@{ Id = "$($_.Fonte):$($_.Pacote)"; Nome = $_.Nome; Pacote = $_.Pacote; Fonte = $_.Fonte; Site = $_.Site; Descricao = ''; Categoria = 'Avulso'; Presets = @() }
    })
    $ordem = @{}; for ($i = 0; $i -lt $cat.Count; $i++) { $ordem[$cat[$i].Id] = $i }   # runtimes primeiro
    $mexe = @($cat | Where-Object { $_.Id -in ($Instalar + $Desinstalar) })
    if (@($mexe | Where-Object Fonte -in 'winget', 'msstore') -and -not (Install-KWinget)) { return }
    if (@($mexe | Where-Object Fonte -eq 'choco') -and -not (Install-KChoco)) { return }

    $res = @{ OK = 0; Erro = 0; Reinicio = 0 }
    $total = @($Instalar).Count + @($Desinstalar).Count
    Start-KEtapas $total
    foreach ($id in $Desinstalar | Sort-Object { $ordem[$_] }) {
        Step-KEtapa "Removendo $(($cat | Where-Object Id -eq $id).Nome)"
        $r = Uninstall-KPrograma $id; if ($r -eq 'Erro') { $res.Erro++ } elseif ($r -eq 'OK') { $res.OK++ }
    }
    foreach ($id in $Instalar | Sort-Object { $ordem[$_] }) {
        $prog = $cat | Where-Object Id -eq $id
        Step-KEtapa "Instalando $($prog.Nome)"
        # Foto antes/depois (tipo Revo Pro): a desinstalação completa sabe tudo que este instalador criou
        $foto = if ($prog.Fonte -in 'winget', 'choco') { try { Get-KFotoSistema } catch { $null } }
        $r = Install-KPrograma $(if ($prog) { $prog } else { $id })
        if ($foto -and $r -in 'OK', 'Reinicio') { try { Save-KRegistroInstalacao $foto (Get-KFotoSistema) $prog } catch { Write-KLog "Não deu pra anotar a instalação: $($_.Exception.Message)" Detalhe } }
        switch ($r) { 'OK' { $res.OK++ } 'Reinicio' { $res.OK++; $res.Reinicio++ } default { $res.Erro++ } }
    }
    Stop-KEtapas
    $msg = "$($res.OK) concluído(s)$(if ($res.Erro) { ", $($res.Erro) com erro" })"
    Write-KLog "Programas: $msg" $(if ($res.Erro) { 'Aviso' } else { 'OK' })
    if ($res.Reinicio) { Write-KLog 'Reinicie o PC pra concluir algumas instalações.' Aviso }
}
