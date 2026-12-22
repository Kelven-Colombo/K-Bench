# ============================================================
#  Rastros profundos e registro da instalação (complementa o
#  Desinstalador.ps1).
#
#  1. Por caminho: tudo no sistema que aponta pra pasta do programa,
#     mesmo sem o nome dele: componentes COM, tipos de arquivo e
#     protocolos, itens do menu do botão direito, extensões do
#     Explorer, "Abrir com", App Paths, serviços e drivers, regras do
#     firewall, PATH, entradas órfãs em Programas instalados e o
#     histórico que o Windows guarda de cada .exe.
#  2. Registro da instalação: o que a aba Pacotes instala é
#     fotografado antes e depois (pastas, chaves, serviços, tarefas,
#     atalhos, firewall). Na desinstalação, o que foi criado ali entra
#     na lista mesmo sem relação de nome ou caminho.
# ============================================================

# ── Registro pela API do .NET (bem mais rápido que o provedor HKLM:) ──
function Open-KReg([string]$Caminho, [switch]$Escrita) {
    $h, $resto = $Caminho -split '\\', 2
    $b = switch ($h) {
        'HKEY_LOCAL_MACHINE' { [Microsoft.Win32.Registry]::LocalMachine }
        'HKEY_CURRENT_USER'  { [Microsoft.Win32.Registry]::CurrentUser }
        'HKEY_USERS'         { [Microsoft.Win32.Registry]::Users }
    }
    if (-not $b) { return $null }
    try { if ($resto) { $b.OpenSubKey($resto, [bool]$Escrita) } else { $b } } catch { $null }
}

function Read-KValorReg($Chave, [string]$Sub, [string]$Nome = '') {
    if (-not $Chave) { return '' }
    try {
        $k = if ($Sub) { $Chave.OpenSubKey($Sub) } else { $Chave }
        if (-not $k) { return '' }
        $v = $k.GetValue($Nome, $null, 'DoNotExpandEnvironmentNames')
        if ($Sub) { $k.Close() }
        [string]$v
    } catch { '' }
}

function Get-KSubChavesReg($Chave, [string]$Sub = '') {
    if (-not $Chave) { return @() }
    try {
        $k = if ($Sub) { $Chave.OpenSubKey($Sub) } else { $Chave }
        if (-not $k) { return @() }
        $n = $k.GetSubKeyNames()
        if ($Sub) { $k.Close() }
        $n
    } catch { @() }
}

# Pastas em minúsculas, sem a barra final
function Get-KListaPastas([string[]]$Pastas) {
    @($Pastas | Where-Object { $_ -and -not (Test-KPastaProtegida $_) } | ForEach-Object { $_.TrimEnd('\').ToLowerInvariant() } | Sort-Object -Unique)
}

# O texto (linha de comando, caminho de ícone, ImagePath...) aponta pra dentro de alguma das pastas?
function Test-KRefPastas([string]$Valor, [string[]]$Pastas) {
    if (-not $Valor -or -not $Pastas) { return $false }
    $v = [Environment]::ExpandEnvironmentVariables($Valor).ToLowerInvariant() -replace '/', '\' -replace '^\\\?\?\\', ''
    foreach ($p in $Pastas) {
        $i = $v.IndexOf($p)
        if ($i -lt 0) { continue }
        $fim = $i + $p.Length
        # tem que ser a pasta inteira (C:\App não casa C:\Apple)
        if ($fim -eq $v.Length -or $v[$fim] -in '\', '"', ',', ' ', ';') { return $true }
    }
    $false
}

# Verbos de um tipo (shell\<verbo>\command), com DelegateExecute (CLSID) quando não há comando
function Get-KVerbosReg($Raiz, [string]$Tipo) {
    $sh = try { $Raiz.OpenSubKey("$Tipo\shell") } catch { $null }
    if (-not $sh) { return }
    foreach ($v in $sh.GetSubKeyNames()) {
        [pscustomobject]@{
            Verbo = $v
            Cmd   = (Read-KValorReg $sh "$v\command")
            Delegado = (Read-KValorReg $sh "$v\command" 'DelegateExecute')
        }
    }
    $sh.Close()
}

function Get-KRastrosProfundos {
    param([string[]]$Pastas, [string[]]$PastasMedia, [string[]]$Palavras)
    $pa = Get-KListaPastas $Pastas
    $pm = @(Get-KListaPastas $PastasMedia | Where-Object { $_ -notin $pa })
    if (-not ($pa + $pm)) { return }
    $out = New-Object System.Collections.Generic.List[object]
    # Confiança de uma referência: Alta se aponta pra pasta de instalação, Média se só pra pasta de dados
    $conf = { param($v) if (Test-KRefPastas $v $pa) { 'Alta' } elseif (Test-KRefPastas $v $pm) { 'Média' } else { $null } }
    # Pré-filtro: dezenas de milhares de valores no registro; só os que citam uma das pastas (depois de expandir %variáveis%)
    # passam pela conferência completa. Os laços quentes abaixo leem o registro direto, sem chamar função.
    $rx = New-Object regex ((@(@($pa) + @($pm) | ForEach-Object { [regex]::Escape($_) -replace '\\\\', '[\\/]' })) -join '|'), 'IgnoreCase, Compiled'
    $r = { param($Tipo, $Caminho, $Obs, $Confianca = 'Alta', $Extra) $o = [pscustomobject]@{ Tipo = $Tipo; Caminho = $Caminho; Confianca = $Confianca; Obs = $Obs }; if ($Extra) { foreach ($k in $Extra.Keys) { $o | Add-Member $k $Extra[$k] } }; $out.Add($o) }
    $clsids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $progids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $classes = 'HKEY_LOCAL_MACHINE\SOFTWARE\Classes', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes', 'HKEY_CURRENT_USER\Software\Classes'
    $especiais = '*', 'Directory', 'Directory\Background', 'Folder', 'Drive', 'AllFilesystemObjects', 'DesktopBackground', 'LibraryFolder\background'
    $padraoWin = @{ '.zip' = 'CompressedFolder'; '.cab' = 'CABFolder'; '.txt' = 'txtfile'; '.log' = 'txtfile'; '.ini' = 'inifile'; '.inf' = 'inffile'; '.bat' = 'batfile'; '.cmd' = 'cmdfile'; '.reg' = 'regfile'; '.htm' = 'htmlfile'; '.html' = 'htmlfile'; '.xml' = 'xmlfile'; '.vbs' = 'VBSFile'; '.js' = 'JSFile' }
    # Nomes que identificam o programa: as palavras do nome + a pasta e os .exe dele (VLC → vlc, Chrome Beta → chrome)
    $genericos = 'bin', 'app', 'application', 'program', 'programs', 'uninstall', 'uninst', 'unins000', 'setup', 'update', 'updater', 'helper', 'launcher', 'crashpadhandler', 'crashhandler', 'elevationservice', 'notificationhelper', 'service', 'x64', 'x86'
    $nomesProg = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($w in $Palavras) { if ($w.Length -ge 3) { [void]$nomesProg.Add($w) } }
    foreach ($p in $Pastas) {
        if (-not $p -or (Test-KPastaProtegida $p)) { continue }
        [void]$nomesProg.Add((ConvertTo-KChaveNome (Split-Path $p -Leaf)))
        foreach ($e in @(Get-ChildItem -LiteralPath $p -Filter *.exe -Depth 1 -File -ErrorAction SilentlyContinue | Select-Object -First 60)) { [void]$nomesProg.Add((ConvertTo-KChaveNome $e.BaseName)) }
    }
    $nomesProg = @($nomesProg | Where-Object { $_.Length -ge 3 -and $_ -notin $genericos })
    $dono = { param($n) $cn = ConvertTo-KChaveNome $n; [bool]@($nomesProg | Where-Object { $cn.Contains($_) }).Count }

    # 1. Componentes COM (DLL/EXE registrados) e bibliotecas de tipos
    foreach ($c in $classes) {
        $k = Open-KReg "$c\CLSID"
        if ($k) {
            foreach ($g in $k.GetSubKeyNames()) {
                foreach ($s in 'InprocServer32', 'LocalServer32', 'InprocHandler32') {
                    $sk = try { $k.OpenSubKey("$g\$s") } catch { $null }
                    if (-not $sk) { continue }
                    $v = "$($sk.GetValue('', $null, 'DoNotExpandEnvironmentNames'))"; $sk.Close()
                    if (-not $v -or -not $rx.IsMatch([Environment]::ExpandEnvironmentVariables($v))) { continue }
                    $cf = & $conf $v
                    if ($cf) { [void]$clsids.Add($g); & $r 'Chave' "$c\CLSID\$g" 'componente COM' $cf; break }
                }
            }
            $k.Close()
        }
        $k = Open-KReg "$c\TypeLib"
        if ($k) {
            foreach ($g in $k.GetSubKeyNames()) {
                foreach ($ver in Get-KSubChavesReg $k $g) {
                    $cf = & $conf "$(Read-KValorReg $k "$g\$ver\0\win32") $(Read-KValorReg $k "$g\$ver\0\win64")"
                    if ($cf) { & $r 'Chave' "$c\TypeLib\$g" 'biblioteca de tipos (COM)' $cf; break }
                }
            }
            $k.Close()
        }
    }

    # 2. Tipos de arquivo e protocolos (ProgIDs), "Abrir com" e itens do menu do botão direito
    $tipos = New-Object System.Collections.Generic.List[string]
    foreach ($c in $classes) {
        $k = Open-KReg $c
        if (-not $k) { continue }
        foreach ($n in $k.GetSubKeyNames()) {
            if ($n.StartsWith('.') -or $n -in 'CLSID', 'Interface', 'TypeLib', 'AppID', 'Wow6432Node', 'Installer', 'Local Settings', 'Applications', 'SystemFileAssociations') { continue }
            # Verbos (shell\<verbo>\command) que apontam pro programa; conta os com comando pra saber se são "todos"
            $verbos = [System.Collections.Generic.List[object]]::new()
            $nCmd = 0; $nCasa = 0; $abrir = 0
            $sh = try { $k.OpenSubKey("$n\shell") } catch { $null }
            if ($sh) {
                foreach ($vn in $sh.GetSubKeyNames()) {
                    $ck = try { $sh.OpenSubKey("$vn\command") } catch { $null }
                    if (-not $ck) { continue }
                    $cmd = "$($ck.GetValue('', $null, 'DoNotExpandEnvironmentNames'))"; $del = "$($ck.GetValue('DelegateExecute'))"; $ck.Close()
                    $cf = $null
                    if ($cmd) { $nCmd++; if ($rx.IsMatch([Environment]::ExpandEnvironmentVariables($cmd))) { $cf = & $conf $cmd } }
                    if ($cf) { $nCasa++; if ($vn -eq 'open') { $abrir++ } }
                    elseif ($del -and $clsids.Contains($del)) { $cf = 'Alta' }
                    if ($cf) { $verbos.Add([pscustomobject]@{ Verbo = $vn; Cf = $cf }) }
                }
                $sh.Close()
            }
            if ($n -notin $especiais) {
                $icone = $null
                $ik = try { $k.OpenSubKey("$n\DefaultIcon") } catch { $null }
                if ($ik) { $iv = "$($ik.GetValue('', $null, 'DoNotExpandEnvironmentNames'))"; $ik.Close(); if ($iv -and $rx.IsMatch([Environment]::ExpandEnvironmentVariables($iv))) { $icone = & $conf $iv } }
                $comCasa = $false
                if ($clsids.Count) { $ck = try { $k.OpenSubKey("$n\CLSID") } catch { $null }; if ($ck) { $comCasa = $clsids.Contains("$($ck.GetValue(''))"); $ck.Close() } }
                $todos = $nCmd -and $nCasa -eq $nCmd
                # O tipo é do programa quando usa um componente dele, ou leva o nome dele e aponta pra ele (ícone,
                # comandos). Um tipo do Windows (txtfile, DVD, AudioCD) que o programa só "pegou" não sai inteiro:
                # sai só o que aponta pro programa (os verbos, abaixo).
                if ($comCasa -or (($icone -or $todos -or $abrir) -and (& $dono $n))) {
                    [void]$progids.Add($n)
                    $cfT = if ($icone) { $icone } elseif ($comCasa -or $todos) { 'Alta' } else { 'Média' }
                    if ($cfT -eq 'Alta') { $tipos.Add("$c\$n") } else { & $r 'Chave' "$c\$n" 'tipo de arquivo ou protocolo' $cfT }
                    continue
                }
            }
            foreach ($v in $verbos) {
                $tipoWin = $n -notin $especiais -and $v.Verbo -eq 'open'
                & $r 'Chave' "$c\$n\shell\$($v.Verbo)" $(if ($tipoWin) { "abrir $n com este programa (o Windows volta a perguntar)" } else { 'item do menu do botão direito' }) $(if ($tipoWin) { 'Média' } else { $v.Cf })
            }
        }
        foreach ($e in 'Directory\Background', 'LibraryFolder\background') {
            foreach ($v in Get-KVerbosReg $k $e) { $cf = & $conf $v.Cmd; if ($cf) { & $r 'Chave' "$c\$e\shell\$($v.Verbo)" 'item do menu do botão direito' $cf } }
        }
        # "Abrir com" (Applications\programa.exe)
        foreach ($a in Get-KSubChavesReg $k 'Applications') {
            $cf = & $conf (@(Get-KVerbosReg $k "Applications\$a" | ForEach-Object Cmd) -join ' ')
            if (-not $cf) { $cf = & $conf (Read-KValorReg $k "Applications\$a\DefaultIcon") }
            if ($cf) { & $r 'Chave' "$c\Applications\$a" 'programa no "Abrir com"' $cf }
        }
        # Verbos por tipo de arquivo (SystemFileAssociations\.pdf\shell\...)
        foreach ($s in Get-KSubChavesReg $k 'SystemFileAssociations') {
            foreach ($v in Get-KVerbosReg $k "SystemFileAssociations\$s") { $cf = & $conf $v.Cmd; if ($cf) { & $r 'Chave' "$c\SystemFileAssociations\$s\shell\$($v.Verbo)" "item do menu do botão direito ($s)" $cf } }
        }
        # Extensões do Explorer (menu, propriedades, arrastar) que usam um componente do programa
        foreach ($e in $especiais + @('lnkfile', 'exefile')) {
            foreach ($h in 'ContextMenuHandlers', 'PropertySheetHandlers', 'DragDropHandlers', 'CopyHookHandlers', 'ColumnHandlers') {
                $hk = try { $k.OpenSubKey("$e\shellex\$h") } catch { $null }
                if (-not $hk) { continue }
                foreach ($sub in $hk.GetSubKeyNames()) {
                    $id = if ($sub -match '^\{.+\}$') { $sub } else { Read-KValorReg $hk $sub }
                    if ($id -and $clsids.Contains([string]$id)) { & $r 'Chave' "$c\$e\shellex\$h\$sub" 'extensão do Explorer' }
                }
                $hk.Close()
            }
        }
        $k.Close()
    }
    # Extensões (.xyz) que abrem com um tipo que vai sair: tira a associação, não a extensão.
    # Viram uma linha só na lista (um player de vídeo associa dezenas de extensões).
    $assoc = New-Object System.Collections.Generic.List[object]
    $exts = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $valor = { param($Chave, [string[]]$Nomes, $Obs, $Confianca = 'Alta', $Padrao)
        $assoc.Add([pscustomobject]@{ Chave = $Chave; Nomes = $Nomes; Padrao = $Padrao; Obs = $Obs })
        [void]$exts.Add((Split-Path ($Chave -replace '\\OpenWithProgids$', '') -Leaf)) }
    foreach ($c in $(if ($progids.Count) { $classes })) {
        $k = Open-KReg $c
        if (-not $k) { continue }
        foreach ($n in $k.GetSubKeyNames()) {
            if (-not $n.StartsWith('.')) { continue }
            $pad = Read-KValorReg $k $n
            if ($pad -and $progids.Contains([string]$pad)) {
                # Tipos que o próprio Windows abre (zip como pasta, txt no Bloco de Notas): volta pro padrão em vez de ficar sem nada
                $win = $padraoWin[$n.ToLowerInvariant()]
                if ($win -and $c -like 'HKEY_LOCAL_MACHINE\SOFTWARE\Classes' -and $k.OpenSubKey($win)) {
                    & $valor "$c\$n" @('') "associação de $n (volta pro padrão do Windows: $win)" 'Alta' $win
                }
                else { & $valor "$c\$n" @('') "associação de $n" }
            }
            $ow = try { $k.OpenSubKey("$n\OpenWithProgids") } catch { $null }
            if ($ow) {
                $nomes = @($ow.GetValueNames() | Where-Object { $_ -and $progids.Contains([string]$_) })
                if ($nomes) { & $valor "$c\$n\OpenWithProgids" $nomes "opção em ""Abrir com"" ($n)" }
                $ow.Close()
            }
        }
        $k.Close()
    }

    # Os tipos do programa (VLC.mp3.Document, VLC.mp4.Document...) também viram uma linha só
    if ($tipos.Count -le 3) { foreach ($t in $tipos) { & $r 'Chave' $t 'tipo de arquivo ou protocolo' } }
    else {
        $nm = @($tipos | ForEach-Object { Split-Path $_ -Leaf } | Sort-Object -Unique)
        & $r 'Chave' "$($tipos.Count) tipos de arquivo e protocolos do programa: $(($nm | Select-Object -First 8) -join '  ')$(if ($nm.Count -gt 8) { '  …' })" 'tipos de arquivo ou protocolos' 'Alta' @{ Lista = $tipos.ToArray() }
    }
    if ($assoc.Count -eq 1) { $a = $assoc[0]; & $r 'Valor' "$($a.Chave)  →  $(if ($a.Nomes[0]) { $a.Nomes[0] } else { '(padrão)' })" $a.Obs 'Alta' @{ Chave = $a.Chave; Nomes = $a.Nomes; Padrao = $a.Padrao } }
    elseif ($assoc.Count) {
        $l = @($exts | Sort-Object)
        & $r 'Valor' "Associações de $($l.Count) tipo(s) de arquivo: $(($l | Select-Object -First 12) -join ' ')$(if ($l.Count -gt 12) { ' …' })" 'os arquivos voltam a abrir com o padrão do Windows (ou ele pergunta)' 'Alta' @{ Lista = $assoc.ToArray() }
    }
    $valor = { param($Chave, [string[]]$Nomes, $Obs, $Confianca = 'Alta')
        $rot = if ($Nomes.Count -eq 1) { "$Chave  →  $(if ($Nomes[0]) { $Nomes[0] } else { '(padrão)' })" } else { "$Chave  →  $($Nomes.Count) valores" }
        & $r 'Valor' $rot $Obs $Confianca @{ Chave = $Chave; Nomes = $Nomes } }

    # 3. Extensões do Explorer aprovadas, ícones sobrepostos (OneDrive, Dropbox...) e complementos antigos do IE
    foreach ($b in 'HKEY_LOCAL_MACHINE\SOFTWARE', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node', 'HKEY_CURRENT_USER\Software') {
        $ap = Open-KReg "$b\Microsoft\Windows\CurrentVersion\Shell Extensions\Approved"
        if ($ap) {
            $nomes = @($ap.GetValueNames() | Where-Object { $clsids.Contains([string]$_) })
            if ($nomes) { & $valor "$b\Microsoft\Windows\CurrentVersion\Shell Extensions\Approved" $nomes 'extensão do Explorer aprovada' }
            $ap.Close()
        }
        foreach ($lista in 'ShellIconOverlayIdentifiers', 'Browser Helper Objects', 'ShellServiceObjects') {
            $kk = Open-KReg "$b\Microsoft\Windows\CurrentVersion\Explorer\$lista"
            if (-not $kk) { continue }
            foreach ($sub in $kk.GetSubKeyNames()) {
                $id = if ($sub -match '^\{.+\}$') { $sub } else { Read-KValorReg $kk $sub }
                if ($id -and $clsids.Contains([string]$id)) { & $r 'Chave' "$b\Microsoft\Windows\CurrentVersion\Explorer\$lista\$sub" $(if ($lista -eq 'ShellIconOverlayIdentifiers') { 'ícone sobreposto no Explorer' } else { 'complemento do Explorer' }) }
            }
            $kk.Close()
        }
        # App Paths (o "Executar" acha o programa pelo nome)
        $kk = Open-KReg "$b\Microsoft\Windows\CurrentVersion\App Paths"
        if ($kk) {
            foreach ($sub in $kk.GetSubKeyNames()) { $cf = & $conf (Read-KValorReg $kk $sub); if ($cf) { & $r 'Chave' "$b\Microsoft\Windows\CurrentVersion\App Paths\$sub" 'atalho do Executar (App Paths)' $cf } }
            $kk.Close()
        }
        # Navegadores e clientes registrados (Clients\StartMenuInternet\...)
        $kk = Open-KReg "$b\Clients"
        if ($kk) {
            foreach ($t in $kk.GetSubKeyNames()) {
                foreach ($sub in Get-KSubChavesReg $kk $t) {
                    $cf = & $conf "$(Read-KValorReg $kk "$t\$sub\shell\open\command") $(Read-KValorReg $kk "$t\$sub\DefaultIcon")"
                    if ($cf) { & $r 'Chave' "$b\Clients\$t\$sub" "programa registrado como $t" $cf }
                }
            }
            $kk.Close()
        }
        # Entradas órfãs em Programas instalados (componentes do mesmo programa cujo desinstalador sumiu)
        $kk = Open-KReg "$b\Microsoft\Windows\CurrentVersion\Uninstall"
        if ($kk) {
            foreach ($sub in $kk.GetSubKeyNames()) {
                $loc = Read-KValorReg $kk $sub 'InstallLocation'
                $un = Read-KValorReg $kk $sub 'UninstallString'
                $cf = & $conf "$loc $un"
                if (-not $cf) { continue }
                $exe = (Split-KLinhaComando $un)[0]
                if ($exe -match 'msiexec' -or ($exe -and (Test-Path -LiteralPath $exe) -and -not (Test-KRefPastas $exe $pa))) { continue }   # outro programa, ainda instalado
                $dn = Read-KValorReg $kk $sub 'DisplayName'
                # Outro nome (ex.: apps web que o Chrome instala): é do programa, mas confirme
                if ($dn -and -not (& $dono $dn)) { $cf = 'Média' }
                & $r 'Chave' "$b\Microsoft\Windows\CurrentVersion\Uninstall\$sub" "entrada em Programas instalados ($dn)" $cf
            }
            $kk.Close()
        }
    }

    # 4. Serviços e drivers (pelo registro: pega também drivers, que o Win32_Service não lista)
    $sv = Open-KReg 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services'
    if ($sv) {
        foreach ($s in $sv.GetSubKeyNames()) {
            $cf = & $conf (Read-KValorReg $sv $s 'ImagePath')
            if ($cf) {
                $tipo = try { [int]$sv.OpenSubKey($s).GetValue('Type', 0) } catch { 0 }
                & $r 'Serviço' $s $(if ($tipo -in 1, 2) { 'driver do programa' } else { Read-KValorReg $sv $s 'DisplayName' }) $cf
            }
        }
        $sv.Close()
    }

    # 5. Regras do firewall pro programa
    try {
        $fw = New-Object -ComObject HNetCfg.FwPolicy2
        $vistas = @{}
        foreach ($regra in $fw.Rules) {
            $cf = & $conf $regra.ApplicationName
            if (-not $cf) { continue }
            $chave = "$($regra.Name)|$($regra.ApplicationName)"
            if ($vistas[$chave]) { continue }
            $vistas[$chave] = $true
            & $r 'Firewall' $chave "regra do firewall ($(if ($regra.Direction -eq 1) { 'entrada' } else { 'saída' }))" $cf
        }
    } catch {}

    # 6. PATH do sistema e do usuário
    foreach ($esc in @(@('Máquina', 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'), @('Usuário', 'HKEY_CURRENT_USER\Environment'))) {
        $kk = Open-KReg $esc[1]
        foreach ($p in ((Read-KValorReg $kk '' 'Path') -split ';')) {
            $cf = if ($p.Trim()) { & $conf $p.Trim() }
            if ($cf) { & $r 'PATH' "$($esc[0])|$($p.Trim())" 'pasta no PATH' $cf }
        }
        if ($kk) { $kk.Close() }
    }

    # 7. O que o Windows guarda de cada .exe (nome no Explorer, assistente de compatibilidade)
    foreach ($h in @(
            @('HKEY_CURRENT_USER\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache', 'nome do programa guardado pelo Explorer'),
            @('HKEY_CURRENT_USER\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store', 'histórico do assistente de compatibilidade'),
            @('HKEY_CURRENT_USER\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers', 'modo de compatibilidade'),
            @('HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers', 'modo de compatibilidade'))) {
        $kk = Open-KReg $h[0]
        if (-not $kk) { continue }
        $nomes = @($kk.GetValueNames() | Where-Object { Test-KRefPastas $_ ($pa + $pm) })
        if ($nomes) { & $valor $h[0] $nomes $h[1] }
        $kk.Close()
    }
    $out
}

# ── Registro da instalação (foto antes/depois) ──
function Get-KPastaInstalacoes { Join-Path $KB.Raiz 'estado\instalacoes' }

function Get-KFotoSistema {
    $f = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $pular = '^(Microsoft|Windows|Packages|Temp|Package Cache|K-Bench|chocolatey|NuGet|CrashDumps|D3DSCache|Comms|ConnectedDevicesPlatform|PeerDistRepub|regid\..*)$'
    $raizes = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:APPDATA, $env:LOCALAPPDATA, "$env:LOCALAPPDATA\Programs",
                "$env:USERPROFILE\AppData\LocalLow", "$env:ProgramFiles\Common Files", "${env:ProgramFiles(x86)}\Common Files") | Where-Object { $_ -and (Test-Path $_) }
    foreach ($r in $raizes) {
        foreach ($d in [IO.Directory]::EnumerateDirectories($r)) {
            $n = [IO.Path]::GetFileName($d)
            if ($n -match $pular) { continue }
            [void]$f.Add("Pasta|$d")
            try { foreach ($d2 in [IO.Directory]::EnumerateDirectories($d)) { [void]$f.Add("Pasta|$d2") } } catch {}
        }
    }
    foreach ($b in 'HKEY_LOCAL_MACHINE\SOFTWARE', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node', 'HKEY_CURRENT_USER\Software') {
        $k = Open-KReg $b
        foreach ($n in Get-KSubChavesReg $k) {
            if ($n -match '^(Microsoft|Classes|Policies|Wow6432Node|Windows|Clients|RegisteredApplications|K-Bench)$') { continue }
            [void]$f.Add("Chave|$b\$n")
            foreach ($n2 in Get-KSubChavesReg $k $n) { [void]$f.Add("Chave|$b\$n\$n2") }
        }
        if ($k) { $k.Close() }
        foreach ($sub in 'Microsoft\Windows\CurrentVersion\Uninstall', 'Microsoft\Windows\CurrentVersion\App Paths') {
            foreach ($n in Get-KSubChavesReg (Open-KReg "$b\$sub")) { [void]$f.Add("Chave|$b\$sub\$n") }
        }
        $run = Open-KReg "$b\Microsoft\Windows\CurrentVersion\Run"
        if ($run) { foreach ($v in $run.GetValueNames()) { [void]$f.Add("Inicialização|$($run.Name)|$v") }; $run.Close() }
    }
    foreach ($c in 'HKEY_LOCAL_MACHINE\SOFTWARE\Classes', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes', 'HKEY_CURRENT_USER\Software\Classes') {
        $k = Open-KReg $c
        foreach ($n in Get-KSubChavesReg $k) { if ($n -notin 'CLSID', 'Interface', 'TypeLib', 'Installer', 'Local Settings', 'Wow6432Node') { [void]$f.Add("Chave|$c\$n") } }
        foreach ($g in Get-KSubChavesReg $k 'CLSID') { [void]$f.Add("Chave|$c\CLSID\$g") }
        if ($k) { $k.Close() }
    }
    foreach ($s in Get-KSubChavesReg (Open-KReg 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services')) { [void]$f.Add("Serviço|$s") }
    try {
        $sch = New-Object -ComObject Schedule.Service; $sch.Connect()
        $fila = New-Object System.Collections.Queue; $fila.Enqueue($sch.GetFolder('\'))
        while ($fila.Count) {
            $pasta = $fila.Dequeue()
            if ($pasta.Path -like '\Microsoft*') { continue }
            foreach ($t in $pasta.GetTasks(1)) { [void]$f.Add("Tarefa|$($t.Path)") }
            foreach ($sub in $pasta.GetFolders(0)) { $fila.Enqueue($sub) }
        }
    } catch {}
    foreach ($l in @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs", "$env:PUBLIC\Desktop", [Environment]::GetFolderPath('Desktop'))) {
        if (-not (Test-Path $l)) { continue }
        foreach ($a in [IO.Directory]::EnumerateFiles($l, '*.lnk', 'AllDirectories')) { [void]$f.Add("Atalho|$a") }
        foreach ($d in [IO.Directory]::EnumerateDirectories($l, '*', 'AllDirectories')) { [void]$f.Add("Pasta|$d") }
    }
    try { foreach ($regra in (New-Object -ComObject HNetCfg.FwPolicy2).Rules) { if ($regra.ApplicationName) { [void]$f.Add("Firewall|$($regra.Name)|$($regra.ApplicationName)") } } } catch {}
    , $f
}

# Diferença entre as fotos → arquivo em estado\instalacoes (o que já existia antes nunca entra)
function Save-KRegistroInstalacao {
    param([Parameter(Mandatory)]$Antes, [Parameter(Mandatory)]$Depois, [Parameter(Mandatory)]$Programa)
    $novos = @($Depois | Where-Object { -not $Antes.Contains([string]$_) } | Sort-Object)
    # Sai o que está dentro de outro item novo (a pasta/chave de cima já leva)
    $itens = New-Object System.Collections.Generic.List[object]
    $topo = New-Object System.Collections.Generic.List[string]
    foreach ($s in $novos) {
        $tipo, $cam = $s -split '\|', 2
        if ($tipo -in 'Pasta', 'Chave', 'Atalho' -and @($topo | Where-Object { Test-KDentro $cam $_ }).Count) { continue }
        if ($tipo -in 'Pasta', 'Chave') { $topo.Add($cam) }
        $itens.Add([pscustomobject]@{ Tipo = $tipo; Caminho = $cam })
    }
    $desinst = @($itens | Where-Object { $_.Tipo -eq 'Chave' -and $_.Caminho -match '\\CurrentVersion\\Uninstall\\' } | ForEach-Object { Split-Path $_.Caminho -Leaf })
    if (-not $itens.Count) { return }
    $pasta = Get-KPastaInstalacoes
    New-Item -ItemType Directory -Path $pasta -Force | Out-Null
    $arq = Join-Path $pasta "$(($Programa.Id -replace '[^\w\-.]', '_')).json"
    [pscustomobject]@{
        Id = $Programa.Id; Nome = $Programa.Nome; Pacote = $Programa.Pacote; Fonte = $Programa.Fonte
        Data = (Get-Date).ToString('s'); Desinstalar = $desinst; Itens = $itens.ToArray()
    } | ConvertTo-Json -Depth 4 | Set-Content $arq -Encoding UTF8
    Write-KLog "$($Programa.Nome): $($itens.Count) item(ns) anotado(s) pra desinstalação completa" Detalhe
}

function Test-KItemExiste($Item) {
    switch ($Item.Tipo) {
        'Pasta'   { return [IO.Directory]::Exists($Item.Caminho) }
        'Atalho'  { return [IO.File]::Exists($Item.Caminho) }
        'Chave'   { $k = Open-KReg $Item.Caminho; if ($k) { $k.Close(); return $true }; return $false }
        'Serviço' { $k = Open-KReg "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\$($Item.Caminho)"; if ($k) { $k.Close(); return $true }; return $false }
        'Inicialização' { $kn, $v = $Item.Caminho -split '\|', 2; $k = Open-KReg $kn; if (-not $k) { return $false }; $ok = $k.GetValueNames() -contains $v; $k.Close(); return $ok }
        'Tarefa'  { try { $s = New-Object -ComObject Schedule.Service; $s.Connect(); [void]$s.GetFolder('\').GetTask($Item.Caminho); return $true } catch { return $false } }
        'Firewall' {
            $n, $a = $Item.Caminho -split '\|', 2
            try { foreach ($regra in (New-Object -ComObject HNetCfg.FwPolicy2).Rules) { if ($regra.Name -eq $n -and $regra.ApplicationName -eq $a) { return $true } } } catch {}
            return $false
        }
    }
    $false
}

# Itens anotados na instalação deste programa que ainda existem
function Get-KRastrosInstalacao($App, $Palavras) {
    $pasta = Get-KPastaInstalacoes
    if (-not (Test-Path $pasta)) { return }
    $chave = if ($App.Chave) { Split-Path $App.Chave -Leaf }
    foreach ($a in Get-ChildItem $pasta -Filter *.json -ErrorAction SilentlyContinue) {
        $reg = try { Get-Content $a.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $null }
        if (-not $reg) { continue }
        $casa = ($chave -and @($reg.Desinstalar) -contains $chave) -or ($App.WingetId -and $reg.Pacote -eq $App.WingetId) -or
                ($Palavras -and $Palavras -contains (ConvertTo-KChaveNome $reg.Nome))
        if (-not $casa) { continue }
        $nomes = @(@($Palavras) + @(ConvertTo-KChaveNome $reg.Nome) + @(ConvertTo-KChaveNome ($reg.Pacote -replace '^.*\.', '')) | Where-Object { $_ -and $_.Length -ge 3 } | Sort-Object -Unique)
        foreach ($i in @($reg.Itens)) {
            if (-not (Test-KItemExiste $i)) { continue }
            $user = $i.Tipo -eq 'Pasta' -and ($i.Caminho -like "$env:APPDATA\*" -or $i.Caminho -like "$env:LOCALAPPDATA\*" -or $i.Caminho -like "$env:USERPROFILE\AppData\LocalLow\*")
            # Outro programa pode ter criado algo no mesmo minuto (uma atualização automática): sem o nome do programa, confira
            $cn = ConvertTo-KChaveNome $i.Caminho
            $doNome = @($nomes | Where-Object { $cn.Contains($_) }).Count -or ($i.Tipo -eq 'Chave' -and @($reg.Desinstalar) -contains (Split-Path $i.Caminho -Leaf))
            [pscustomobject]@{ Tipo = $i.Tipo; Caminho = $i.Caminho; Confianca = $(if ($user -or -not $doNome) { 'Média' } else { 'Alta' })
                               Classe = $(if (-not $doNome) { 'Conferir' } elseif ($user) { 'Dados' } else { 'Certo' })
                               Obs = $(if ($doNome) { 'criado na instalação (anotado pelo K-Bench)' } else { 'criado durante a instalação, sem o nome do programa (confira)' }) }
        }
    }
}
