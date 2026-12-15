# ============================================================
#  winget: achar/instalar o próprio winget, rodar comandos,
#  ler o que está instalado, as atualizações e os dados de um pacote.
#  A saída de texto do winget muda com o idioma do Windows: as tabelas
#  são lidas pela posição das colunas (linha de traços), não pelos títulos.
# ============================================================

function Get-KCaminhoWinget {
    $c = Get-Command winget.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    $a = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    if (Test-Path $a) { return $a }
    # Admin sem o alias no PATH: roda direto da pasta do pacote
    $pk = Get-AppxPackage Microsoft.DesktopAppInstaller -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
    if ($pk) { $e = Join-Path $pk.InstallLocation 'winget.exe'; if (Test-Path $e) { return $e } }
}

# Windows recém-instalado às vezes tem o winget provisionado mas não registrado; LTSC não tem nenhum.
function Install-KWinget {
    if (Get-KCaminhoWinget) { return $true }
    Write-KLog 'winget não encontrado: registrando o Instalador de Aplicativos' Info
    try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop } catch {}
    if (Get-KCaminhoWinget) { Write-KLog 'winget pronto' OK; return $true }

    Write-KLog 'Baixando o winget da Microsoft' Info
    $dir = Join-Path $KB.Raiz 'cache\winget'
    try {
        $deps = @(
            Get-KDownload 'https://aka.ms/Microsoft.VCLibs.x64.14.00.Desktop.appx' (Join-Path $dir 'VCLibs.appx')
            Get-KDownload 'https://github.com/microsoft/microsoft-ui-xaml/releases/download/v2.8.6/Microsoft.UI.Xaml.2.8.x64.appx' (Join-Path $dir 'UIXaml.appx')
        )
        foreach ($d in $deps) { try { Add-AppxPackage -Path $d -ErrorAction Stop } catch {} }   # já instalada = erro inofensivo
        Add-AppxPackage -Path (Get-KDownload 'https://aka.ms/getwinget' (Join-Path $dir 'winget.msixbundle')) -ErrorAction Stop
    } catch { Write-KLog "Não deu pra instalar o winget: $($_.Exception.Message)" Erro }
    if (Get-KCaminhoWinget) { Write-KLog 'winget instalado' OK; return $true }
    Write-KLog 'Instale o "Instalador de Aplicativos" pela Microsoft Store e tente de novo.' Aviso
    try { Start-Process 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1' } catch {}
    $false
}

function Get-KCodigoWinget([int]$Codigo) {
    $hex = '0x{0:X8}' -f [BitConverter]::ToUInt32([BitConverter]::GetBytes($Codigo), 0)
    $r = switch ($hex) {
        '0x00000000' { 'OK' }
        '0x8A15002B' { 'Atual' }          # nenhuma atualização aplicável
        '0x8A150061' { 'JaInstalado' }
        '0x8A150109' { 'Reinicio' }       # instalado, falta reiniciar
        '0x8A15010A' { 'Reinicio' }
        '0x00000BC2' { 'Reinicio' }       # 3010 do MSI
        '0x00000669' { 'Reinicio' }       # 1641
        '0x8A150014' { 'NaoEncontrado' }  # desinstalar algo que não está instalado
        '0x8A150010' { 'SemInstalador' }  # não há instalador pro escopo pedido (ex.: só existe por usuário)
        '0x8A15007D' { 'EscopoUsuario' }  # instalado só pro usuário: admin não consegue mexer
        '0x8A150113' { 'NaoSuporta' }     # "a configuração do sistema não suporta": em geral, MSIX pedido pra máquina toda
        '0x8A150056' { 'RecusaAdmin' }    # o instalador não roda como administrador (ex.: Spotify)
        default      { 'Erro' }
    }
    [pscustomobject]@{ Resultado = $r; Hex = $hex }
}

function Invoke-KWinget {
    param(
        [Parameter(Mandatory)][ValidateSet('install', 'uninstall', 'upgrade')][string]$Acao,
        [string]$Pacote,             # vazio + upgrade = atualizar tudo
        [string]$Fonte = 'winget',
        [string]$Escopo,
        [string]$Custom,
        [string]$Override
    )
    $wg = Get-KCaminhoWinget
    if (-not $wg) { return [pscustomobject]@{ Resultado = 'Erro'; Hex = 'sem winget'; Saida = @() } }
    $a = @($Acao)
    if ($Pacote) {
        $a += '--id', "`"$Pacote`"", '--exact'
        if ($Acao -ne 'uninstall' -and $Fonte) { $a += '--source', $Fonte }
        if ($Escopo) { $a += '--scope', $Escopo }
        if ($Acao -eq 'install' -and $Override) { $a += '--override', "`"$Override`"" }
        elseif ($Acao -eq 'install' -and $Custom) { $a += '--custom', "`"$Custom`"" }
    } else { $a += '--all' }
    $a += '--silent', '--disable-interactivity', '--accept-source-agreements'
    if ($Acao -ne 'uninstall') { $a += '--accept-package-agreements' }
    $r = Invoke-KNativo $wg $a -Utf8 -TimeoutMin 45
    $c = Get-KCodigoWinget $r.Codigo
    [pscustomobject]@{ Resultado = $c.Resultado; Hex = $c.Hex; Saida = $r.Saida }
}

# Tipo do instalador que o winget escolheria pra esse escopo (inno, msi, exe, msix, portable…); $null = não tem
function Get-KTipoInstaladorWinget([string]$Id, [string]$Fonte = 'winget', [string]$Escopo) {
    $wg = Get-KCaminhoWinget
    if (-not $wg) { return $null }
    $a = @('show', '--id', "`"$Id`"", '--exact', '--accept-source-agreements', '--disable-interactivity')
    if ($Fonte) { $a += '--source', $Fonte }
    if ($Escopo) { $a += '--scope', $Escopo }
    $r = Invoke-KNativo $wg $a -Utf8 -SemLog -TimeoutMin 2
    foreach ($l in $r.Saida) { if ($l -match '^\s*(Tipo de instalador|Tipo do instalador|Installer Type)\s*:\s*(\S+)') { return $Matches[2].ToLower() } }
    $null
}

# O K-Bench está elevado com uma conta diferente da que está logada (ex.: admin do técnico no PC do cliente)?
function Test-KOutraContaLogada {
    $logado = (Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).UserName
    if (-not $logado) { return $false }
    $logado -ne "$env:USERDOMAIN\$env:USERNAME"
}

# Pacote instalado só pro usuário não sai (nem atualiza) com o winget elevado (0x8A15007D):
# roda o winget como o usuário logado, sem elevação, por uma tarefa agendada temporária.
function Invoke-KWingetComoUsuario {
    param([Parameter(Mandatory)][string[]]$Argumentos)
    $usuario = (Get-CimInstance Win32_ComputerSystem).UserName
    if (-not $usuario) { Write-KLog 'Nenhum usuário logado pra rodar o winget sem elevação' Aviso; return $null }
    $saida = Join-Path $env:PUBLIC "kbench-winget-$PID.txt"
    $nome = "K-Bench winget $PID"
    $cmd = "/c `"`"%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe`" $($Argumentos -join ' ') > `"$saida`" 2>&1`""
    try {
        $acao = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument $cmd
        $princ = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Limited
        Register-ScheduledTask -TaskName $nome -Action $acao -Principal $princ -Force -ErrorAction Stop | Out-Null
        Start-ScheduledTask -TaskName $nome -ErrorAction Stop
        $limite = (Get-Date).AddMinutes(20)
        Start-Sleep -Seconds 2
        while ((Get-ScheduledTask -TaskName $nome).State -in 'Running', 'Queued' -and (Get-Date) -lt $limite) { Start-Sleep -Milliseconds 700 }
        $cod = [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32](Get-ScheduledTaskInfo -TaskName $nome).LastTaskResult), 0)
        if (Test-Path $saida) {
            foreach ($l in Get-Content $saida -Encoding UTF8) {
                $l = $l.Trim()
                if ($l -and $l.Length -gt 2 -and $l -notmatch '[█▒]|\d\s?[KMG]B\s/\s|^\s*[-\\|/]\s*$') { Write-KLog $l Detalhe }
            }
        }
        Get-KCodigoWinget $cod
    } catch {
        Write-KLog "Não deu pra rodar como usuário: $($_.Exception.Message)" Erro
        $null
    } finally {
        Unregister-ScheduledTask -TaskName $nome -Confirm:$false -ErrorAction SilentlyContinue
        Remove-Item $saida -Force -ErrorAction SilentlyContinue
    }
}

# Ids instalados que o winget reconhece (winget export: JSON, não depende do idioma)
function Get-KPacotesInstalados {
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $wg = Get-KCaminhoWinget
    if (-not $wg) { return , $set }
    $arq = Join-Path $env:TEMP "kbench-winget-$PID-$([guid]::NewGuid().ToString('N').Substring(0, 6)).json"
    Invoke-KNativo $wg @('export', '-o', "`"$arq`"", '--accept-source-agreements', '--disable-interactivity') -Utf8 -SemLog | Out-Null
    if (Test-Path $arq) {
        try {
            $j = Get-Content $arq -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($s in $j.Sources) { foreach ($pk in $s.Packages) { [void]$set.Add($pk.PackageIdentifier) } }
        } catch {}
        Remove-Item $arq -ErrorAction SilentlyContinue
    }
    , $set
}

# Tabelas do winget (list/upgrade): os títulos mudam com o idioma, mas a linha de traços
# embaixo deles marca onde começa cada coluna.
function ConvertFrom-KTabelaWinget([string[]]$Linhas, [string[]]$Campos) {
    for ($i = 1; $i -lt $Linhas.Count; $i++) {
        if ($Linhas[$i] -notmatch '^-{10,}\s*$') { continue }
        $ini = @([regex]::Matches($Linhas[$i - 1], '\S+') | ForEach-Object Index)
        if ($ini.Count -lt $Campos.Count) { continue }
        for ($j = $i + 1; $j -lt $Linhas.Count; $j++) {
            $l = $Linhas[$j]
            if (-not $l.Trim() -or $l -match '^-{10,}') { break }
            if ($l.Length -le $ini[1]) { break }
            $o = [ordered]@{}
            for ($c = 0; $c -lt $Campos.Count; $c++) {
                $de = $ini[$c]
                $ate = if ($c + 1 -lt $ini.Count -and $c + 1 -lt $Campos.Count) { $ini[$c + 1] } else { $l.Length }
                $o[$Campos[$c]] = if ($de -lt $l.Length) { $l.Substring($de, [math]::Min($ate, $l.Length) - $de).Trim() } else { '' }
            }
            # Linha de resumo ("3 atualizações disponíveis.") não tem Id de verdade
            if (-not $o.Id -or $o.Id -match '\s' -or ($o.Contains('Versao') -and -not $o.Versao)) { break }
            [pscustomobject]$o
        }
    }
}

# Resultado do "winget search": Nome | Id | Versão | [Correspondência] | Origem.
# O nome pode ter espaço, então corta pelas posições do cabeçalho; a origem é a última palavra.
function ConvertFrom-KBuscaWinget([string[]]$Linhas) {
    for ($i = 1; $i -lt $Linhas.Count; $i++) {
        if ($Linhas[$i] -notmatch '^-{10,}\s*$') { continue }
        $ini = @([regex]::Matches($Linhas[$i - 1], '\S+') | ForEach-Object Index)
        if ($ini.Count -lt 4) { return }
        for ($j = $i + 1; $j -lt $Linhas.Count; $j++) {
            $l = $Linhas[$j].TrimEnd()
            if ($l.Length -le $ini[2]) { break }
            $id = $l.Substring($ini[1], $ini[2] - $ini[1]).Trim()
            $resto = @($l.Substring($ini[2]).Trim() -split '\s+')
            if (-not $id -or $id -match '\s|…' -or $resto.Count -lt 2) { continue }   # Id cortado pelo winget: não dá pra usar
            [pscustomobject]@{
                Nome = $l.Substring(0, $ini[1]).Trim().TrimEnd('…'); Id = $id
                Versao = $(if ($resto[0] -notin 'Unknown', 'Desconhecido') { $resto[0] }); Fonte = $resto[-1]
                Correspondencia = $(if ($resto.Count -gt 2) { $resto[1..($resto.Count - 2)] -join ' ' })   # "Tag: x": achou pela marca, não pelo nome
            }
        }
        return
    }
}

function Search-KWinget([string]$Texto) {
    $wg = Get-KCaminhoWinget
    if (-not $wg) { return }
    $r = Invoke-KNativo $wg @('search', "`"$($Texto -replace '"', '')`"", '--accept-source-agreements', '--disable-interactivity') -Utf8 -SemLog -TimeoutMin 2
    ConvertFrom-KBuscaWinget $r.Saida | Where-Object { $_.Fonte -in 'winget', 'msstore' }
}

# Programas com atualização no winget (inclui os que pedem "segmentação explícita")
function Get-KAtualizacoesWinget {
    $wg = Get-KCaminhoWinget
    if (-not $wg) { return }
    $r = Invoke-KNativo $wg @('upgrade', '--accept-source-agreements', '--disable-interactivity') -Utf8 -SemLog -TimeoutMin 3
    $vistos = @{}
    foreach ($u in ConvertFrom-KTabelaWinget $r.Saida 'Nome', 'Id', 'Versao', 'Disponivel', 'Fonte') {
        if ($vistos[$u.Id] -or -not $u.Disponivel) { continue }
        $vistos[$u.Id] = $true
        $u
    }
}

# Dados de um pacote (winget show). Os rótulos vêm no idioma do Windows: aceita português e inglês.
function Get-KInfoWinget([string]$Id, [string]$Fonte, [switch]$SoExato) {
    $wg = Get-KCaminhoWinget
    if (-not $wg) { return $null }
    $a = @('show', '--id', "`"$Id`"", '--exact', '--accept-source-agreements', '--disable-interactivity')
    if ($Fonte) { $a += '--source', $Fonte }
    $r = Invoke-KNativo $wg $a -Utf8 -SemLog -TimeoutMin 2
    if ($r.Codigo -ne 0 -and -not $SoExato) {
        # Sem --exact pega também por nome ("winget install vlc")
        $a = @('show', "`"$Id`"", '--accept-source-agreements', '--disable-interactivity')
        if ($Fonte) { $a += '--source', $Fonte }
        $r = Invoke-KNativo $wg $a -Utf8 -SemLog -TimeoutMin 2
        # Vários resultados: fica com o de nome igual (ou o primeiro do winget)
        $varios = @(ConvertFrom-KTabelaWinget $r.Saida 'Nome', 'Id', 'Fonte')
        if ($varios) {
            $e = @($varios | Where-Object { $_.Nome -eq $Id -and $_.Fonte -eq 'winget' }) + @($varios | Where-Object Fonte -eq 'winget') + $varios | Select-Object -First 1
            return Get-KInfoWinget $e.Id $e.Fonte -SoExato
        }
    }
    $info = @{ Tags = @() }
    $chave = $null
    foreach ($l in $r.Saida) {
        if (-not $info.Id -and $l -match '^\S+\s+(.+?)\s+\[(\S+)\]\s*$') { $info.Nome = $Matches[1]; $info.Id = $Matches[2]; continue }
        if ($l -match '^(\S[^:]*?):\s*(.*)$') {
            $chave = $Matches[1].Trim(); $v = $Matches[2].Trim()
            switch -Regex ($chave) {
                '^(Fornecedor|Publisher|Editor)$' { $info.Editor = $v }
                '^(Descrição|Description|Descricao)$' { $info.Descricao = $v }
                '^(Página inicial|Homepage|Home page|Pagina inicial)$' { $info.Site = $v }
                '^(URL do Fornecedor|Publisher Url)$' { if (-not $info.SiteEditor) { $info.SiteEditor = $v } }
            }
            continue
        }
        if ($chave -match '^(Marcas|Tags)$' -and $l -match '^\s+(\S.*)$') { $info.Tags += $Matches[1].Trim() }
    }
    if (-not $info.Id) { return $null }
    $info.Nome = $info.Nome -replace '\s*\([a-z]{2}(-[A-Za-z]{2,4})?\)\s*$', ''   # "Mozilla Firefox (en-US)"
    if (-not $info.Site) { $info.Site = $info.SiteEditor }
    [pscustomobject]$info
}
