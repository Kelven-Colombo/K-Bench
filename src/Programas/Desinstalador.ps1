# ============================================================
#  Desinstalador completo (tipo Revo): roda o desinstalador do
#  programa e depois caça rastros (pastas, registro, atalhos,
#  serviços, tarefas, inicialização). Tudo que sai tem backup:
#  registro e tarefas em estado\desinstalados\, arquivos na Lixeira.
# ============================================================

# ── Lista de instalados (a mesma do Painel de Controle + apps da Store) ──
# Lê o registro pela API do .NET: o Get-ItemProperty chave por chave levava ~1 s.
function Get-KAppsInstalados {
    param([switch]$SemStore)   # só os do registro (na hora)
    $raizes = @(
        @{ H = [Microsoft.Win32.Registry]::LocalMachine; C = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; E = 'Máquina' }
        @{ H = [Microsoft.Win32.Registry]::LocalMachine; C = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; E = 'Máquina (32 bits)' }
        @{ H = [Microsoft.Win32.Registry]::CurrentUser; C = 'Software\Microsoft\Windows\CurrentVersion\Uninstall'; E = 'Usuário' }
    )
    $campos = 'DisplayName', 'DisplayVersion', 'Publisher', 'SystemComponent', 'ParentKeyName', 'ReleaseType', 'UninstallString', 'QuietUninstallString',
              'EstimatedSize', 'InstallDate', 'InstallLocation', 'WindowsInstaller', 'DisplayIcon'
    $vistos = @{}
    $lista = foreach ($r in $raizes) {
        $raiz = $r.H.OpenSubKey($r.C)
        if (-not $raiz) { continue }
        foreach ($nomeChave in $raiz.GetSubKeyNames()) {
            $k = $raiz.OpenSubKey($nomeChave)
            if (-not $k) { continue }
            $v = @{}; foreach ($c in $campos) { $v[$c] = $k.GetValue($c) }
            $caminho = $k.Name; $k.Close()
            if (-not $v.DisplayName -or $v.SystemComponent -eq 1 -or $v.ParentKeyName -or
                "$($v.ReleaseType)" -match 'Update|Hotfix' -or -not ($v.UninstallString -or $v.QuietUninstallString)) { continue }
            $chaveDup = "$($v.DisplayName)|$($v.DisplayVersion)"
            if ($vistos[$chaveDup]) { continue }
            $vistos[$chaveDup] = $true
            $v = [pscustomobject]$v
            $pasta = Get-KPastaApp $v
            $exe = (Split-KLinhaComando "$($v.UninstallString)")[0]
            $data = if ("$($v.InstallDate)" -match '^(\d{4})(\d{2})(\d{2})$') { "$($Matches[3])/$($Matches[2])/$($Matches[1])" } else { '' }
            $nome = "$($v.DisplayName)".Trim()
            [pscustomobject]@{
                Nome = $nome; Versao = "$($v.DisplayVersion)"; Editor = "$($v.Publisher)".Trim()
                Tamanho = if ($v.EstimatedSize) { Format-KTamanho ([double]$v.EstimatedSize * 1KB) } else { '' }
                Bytes = [double]$v.EstimatedSize * 1KB
                Data = $data; Escopo = $r.E; Tipo = 'Win32'
                Chave = $caminho; ChavePS = "Registry::$caminho"; Codigo = $nomeChave
                Pasta = $pasta; Local = $null
                Desinstalar = "$($v.UninstallString)"; Silencioso = "$($v.QuietUninstallString)"
                Msi = ($v.WindowsInstaller -eq 1)
                Quebrado = [bool]($exe -and $exe -notmatch 'msiexec' -and -not (Test-Path -LiteralPath $exe))
                IconeFonte = "$($v.DisplayIcon)"; Icone = $null; Letra = (Get-KLetra $nome)
                Atualizacao = $null; WingetId = $null; WingetFonte = $null
            }
        }
        $raiz.Close()
    }
    if ($SemStore) { return @($lista) }
    # Apps da Microsoft Store instalados pelo usuário (nome bonito vem do Menu Iniciar)
    $nomes = @{}
    foreach ($s in Get-StartApps -ErrorAction SilentlyContinue) { $pfn = ($s.AppID -split '!')[0]; if (-not $nomes[$pfn]) { $nomes[$pfn] = $s.Name } }
    $store = foreach ($a in Get-AppxPackage -ErrorAction SilentlyContinue) {
        if ($a.IsFramework -or $a.NonRemovable -or $a.SignatureKind -ne 'Store' -or $a.IsResourcePackage) { continue }
        $n = $nomes[$a.PackageFamilyName]
        if (-not $n) { continue }   # sem atalho no Iniciar = componente, não app
        [pscustomobject]@{
            Nome = $n; Versao = "$($a.Version)"; Editor = $(if ($a.Publisher -match '^CN=([^,]+)' -and $Matches[1] -notmatch '^[0-9A-Fa-f-]{36}$') { $Matches[1] } else { '' }); Tamanho = ''; Bytes = 0
            Data = ''; Escopo = 'Microsoft Store'; Tipo = 'Store'; Chave = $null; ChavePS = $null; Codigo = $a.PackageFullName
            Pasta = $null; Local = $a.InstallLocation; Desinstalar = ''; Silencioso = ''; Msi = $false; Quebrado = $false
            IconeFonte = ''; Icone = $null; Letra = (Get-KLetra $n)
            Atualizacao = $null; WingetId = $null; WingetFonte = $null
        }
    }
    @($lista) + @($store) | Sort-Object Nome
}

# Junta as atualizações do winget com a lista de instalados (pelo nome, que o winget tira do mesmo registro).
# O que o winget achou e não está na lista (componente escondido etc.) entra como linha própria.
function Merge-KAtualizacoesApps([object[]]$Apps, [object[]]$Atualizacoes) {
    $extras = foreach ($u in @($Atualizacoes | Where-Object { $_ })) {
        $nome = $u.Nome.TrimEnd('…', '.', ' ')
        $cands = @($Apps | Where-Object { $_.Tipo -ne 'Winget' -and ($_.Nome -eq $u.Nome -or ($u.Nome -match '…$' -and $_.Nome.StartsWith($nome, [StringComparison]::OrdinalIgnoreCase))) })
        if ($cands.Count -gt 1) { $mesma = @($cands | Where-Object Versao -eq $u.Versao); if ($mesma) { $cands = $mesma } }
        if ($cands) {
            foreach ($a in $cands) { $a.Atualizacao = $u.Disponivel; $a.WingetId = $u.Id; $a.WingetFonte = $u.Fonte }
            continue
        }
        [pscustomobject]@{
            Nome = $u.Nome; Versao = $u.Versao; Editor = ''; Tamanho = ''; Bytes = 0; Data = ''; Escopo = 'winget'; Tipo = 'Winget'
            Chave = $null; ChavePS = $null; Codigo = $u.Id; Pasta = $null; Local = $null; Desinstalar = ''; Silencioso = ''; Msi = $false; Quebrado = $false
            IconeFonte = ''; Icone = $null; Letra = (Get-KLetra $u.Nome); Atualizacao = $u.Disponivel; WingetId = $u.Id; WingetFonte = $u.Fonte
        }
    }
    @($extras)
}

# Caminho dentro de outro (sem curingas: colchetes em nome de pasta quebrariam o -like)
function Test-KDentro([string]$Caminho, [string]$Pasta) {
    $Caminho.StartsWith($Pasta.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Format-KTamanho([double]$Bytes) {
    if ($Bytes -ge 1GB) { '{0:N1} GB' -f ($Bytes / 1GB) } elseif ($Bytes -ge 1MB) { '{0:N0} MB' -f ($Bytes / 1MB) } elseif ($Bytes -gt 0) { '{0:N0} KB' -f ($Bytes / 1KB) } else { '' }
}

# "C:\x\unins000.exe" /arg  →  exe, argumentos   (com ou sem aspas)
function Split-KLinhaComando([string]$Linha) {
    $l = [Environment]::ExpandEnvironmentVariables($Linha.Trim())
    if (-not $l) { return @('', '') }
    if ($l.StartsWith('"')) {
        $i = $l.IndexOf('"', 1)
        if ($i -gt 0) { return @($l.Substring(1, $i - 1), $l.Substring($i + 1).Trim()) }
    }
    $m = [regex]::Match($l, '^(.+?\.exe)(\s+.*)?$', 'IgnoreCase')
    if ($m.Success) { return @($m.Groups[1].Value, $m.Groups[2].Value.Trim()) }
    @($l, '')
}

# Pastas que nunca são "a pasta do programa", mesmo que o registro diga
function Test-KPastaProtegida([string]$Pasta) {
    if (-not $Pasta -or $Pasta.Length -lt 6) { return $true }
    $p = $Pasta.TrimEnd('\')
    $prot = @($env:SystemDrive, $env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:APPDATA, $env:LOCALAPPDATA,
              "$env:LOCALAPPDATA\Programs", "$env:LOCALAPPDATA\Temp", $env:USERPROFILE, $env:PUBLIC, (Split-Path $env:USERPROFILE),
              "$env:ProgramFiles\Common Files", "${env:ProgramFiles(x86)}\Common Files", "$env:ProgramData\Package Cache",
              "$env:SystemRoot\Installer", "$env:USERPROFILE\Desktop", "$env:USERPROFILE\Documents", "$env:USERPROFILE\Downloads") |
            Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    if ($prot -contains $p) { return $true }
    if ($p -like "$env:SystemRoot\*") { return $true }
    if (($p -split '\\').Count -lt 2) { return $true }   # raiz de unidade
    $false
}

function Get-KPastaApp($v) {
    $cands = @("$($v.InstallLocation)")
    # Sem InstallLocation: a pasta do desinstalador ou do ícone, se não for genérica
    # só se for um desinstalador de verdade (app do Chrome desinstala com chrome.exe: a pasta seria a do Chrome!)
    $e = (Split-KLinhaComando "$($v.UninstallString)")[0]
    if ($e -and (Split-Path $e -Leaf) -match '^(unins|uninst|uninstall|remove|_?setup)' -and $e -notmatch '\\Installer\\|Package Cache|\\Temp\\') {
        $cands += (Split-Path $e -Parent)
    }
    foreach ($c in $cands) {
        $c = [Environment]::ExpandEnvironmentVariables($c.Trim('"', ' ')).TrimEnd('\')
        if ($c -and -not (Test-KPastaProtegida $c)) { return $c }
    }
    $null
}

# ── Rodar o desinstalador ──────────────────────────────────────
function Test-KNsis([string]$Exe) {
    try {
        $fs = [IO.File]::OpenRead($Exe)
        $buf = New-Object byte[] ([Math]::Min($fs.Length, 2MB)); [void]$fs.Read($buf, 0, $buf.Length); $fs.Close()
        [Text.Encoding]::ASCII.GetString($buf).Contains('Nullsoft')
    } catch { $false }
}

function Get-KComandoDesinstalar($App, [bool]$Silencioso) {
    $modo = if ($Silencioso) { '/qn' } else { '/qb' }
    if ($App.Msi -and $App.Codigo -match '^\{[0-9A-Fa-f-]{36}\}$') {
        return @{ Exe = "$env:SystemRoot\System32\msiexec.exe"; Args = "/x $($App.Codigo) $modo /norestart"; Tipo = 'MSI' }
    }
    $exe, $arg = Split-KLinhaComando $App.Desinstalar
    if ($exe -match 'msiexec') {
        $g = [regex]::Match($arg, '\{[0-9A-Fa-f-]{36}\}').Value
        if ($g) { return @{ Exe = "$env:SystemRoot\System32\msiexec.exe"; Args = "/x $g $modo /norestart"; Tipo = 'MSI' } }
    }
    if ($Silencioso -and $App.Silencioso) {
        $e2, $a2 = Split-KLinhaComando $App.Silencioso
        return @{ Exe = $e2; Args = $a2; Tipo = 'Silencioso do fabricante' }
    }
    if ($Silencioso -and (Split-Path $exe -Leaf) -match '^unins\d{3}\.exe$') {
        return @{ Exe = $exe; Args = "$arg /VERYSILENT /SUPPRESSMSGBOXES /NORESTART".Trim(); Tipo = 'Inno Setup' }
    }
    if ($Silencioso -and (Test-Path -LiteralPath $exe) -and (Test-KNsis $exe)) {
        # _?= faz o NSIS rodar no lugar (sem se copiar pro TEMP), então dá pra esperar ele terminar
        return @{ Exe = $exe; Args = "$arg /S _?=$(Split-Path $exe -Parent)".Trim(); Tipo = 'NSIS' }
    }
    @{ Exe = $exe; Args = $arg; Tipo = 'Interativo' }
}

# Espera o processo e os filhos (Inno e outros se relançam de uma cópia no TEMP)
function Wait-KArvoreProcesso([int]$Id, [int]$TimeoutMin = 30) {
    $arvore = New-Object 'System.Collections.Generic.HashSet[int]'
    [void]$arvore.Add($Id)
    $limite = (Get-Date).AddMinutes($TimeoutMin)
    do {
        Start-Sleep -Milliseconds 300
        $procs = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId -ErrorAction SilentlyContinue)
        foreach ($p in $procs) { if ($arvore.Contains([int]$p.ParentProcessId)) { [void]$arvore.Add([int]$p.ProcessId) } }
        $vivos = @($procs | Where-Object { $arvore.Contains([int]$_.ProcessId) })
    } while ($vivos -and (Get-Date) -lt $limite)
}

function Test-KAppAindaInstalado($App) {
    if ($App.Tipo -eq 'Winget') { return (Get-KPacotesInstalados).Contains($App.Codigo) }
    if ($App.Tipo -eq 'Store') { return [bool](Get-AppxPackage | Where-Object PackageFullName -eq $App.Codigo) }
    Test-Path -LiteralPath $App.ChavePS
}

# Passo 1: desinstalador oficial. Devolve 'Removido', 'AindaInstalado' ou 'SemDesinstalador'.
function Invoke-KDesinstaladorApp {
    param([Parameter(Mandatory)]$App, [bool]$Silencioso = $true)
    # Antes de sair: os .exe e o fabricante gravado neles, que depois ajudam a achar os rastros
    $App | Add-Member Pistas (Get-KPistasApp $App) -Force
    Write-KLog "Desinstalando $($App.Nome) $($App.Versao)" Info
    if ($App.Tipo -eq 'Winget') {
        $r = Invoke-KWinget uninstall $App.Codigo
        if ($r.Resultado -notin 'OK', 'NaoEncontrado', 'Reinicio') { Write-KLog "winget não desinstalou ($($r.Hex))" Erro }
        return $(if (Test-KAppAindaInstalado $App) { 'AindaInstalado' } else { 'Removido' })
    }
    if ($App.Tipo -eq 'Store') {
        try { Remove-AppxPackage -Package $App.Codigo -ErrorAction Stop; Write-KLog 'App da Store removido' OK }
        catch { Write-KLog "Não deu pra remover: $($_.Exception.Message)" Erro }
        return $(if (Test-KAppAindaInstalado $App) { 'AindaInstalado' } else { 'Removido' })
    }
    if ($App.Quebrado) {
        Write-KLog 'O desinstalador do programa não existe mais (instalação quebrada): vou direto pros rastros' Aviso
        return 'SemDesinstalador'
    }
    $cmd = Get-KComandoDesinstalar $App $Silencioso
    Write-KLog "Desinstalador: $($cmd.Tipo)$(if ($cmd.Tipo -eq 'Interativo') { ' (siga as telas dele)' })" Detalhe
    try {
        $p = if ($cmd.Args) { Start-Process -FilePath $cmd.Exe -ArgumentList $cmd.Args -PassThru -ErrorAction Stop }
             else { Start-Process -FilePath $cmd.Exe -PassThru -ErrorAction Stop }
        Wait-KArvoreProcesso $p.Id
        Start-Sleep -Seconds 1
        if ($p.HasExited -and $p.ExitCode -notin 0, 3010, 1641, $null) { Write-KLog "Desinstalador terminou com código $($p.ExitCode)" Detalhe }
    } catch { Write-KLog "Não deu pra iniciar o desinstalador: $($_.Exception.Message)" Erro }
    if (Test-KAppAindaInstalado $App) {
        Write-KLog "$($App.Nome) ainda aparece como instalado (desinstalação cancelada ou falhou)" Aviso
        return 'AindaInstalado'
    }
    Write-KLog 'Desinstalador concluído' OK
    'Removido'
}

# ── Caça aos rastros ───────────────────────────────────────────
function ConvertTo-KChaveNome([string]$t) { ($t.ToLowerInvariant() -replace '[^a-z0-9]', '') }

function Get-KPalavrasApp($App) {
    $genericos = 'microsoft', 'microsoftcorporation', 'windows', 'common', 'commonfiles', 'temp', 'programs', 'packages', 'update', 'updater',
                 'installer', 'setup', 'app', 'apps', 'data', 'cache', 'default', 'system', 'users', 'public', 'software', 'tools', 'games',
                 'intel', 'nvidia', 'amd', 'google', 'apple', 'adobe', 'oracle', 'acer', 'lenovo', 'dell', 'hp', 'asus', 'samsung', 'realtek', 'mozilla'
    $nome = $App.Nome -replace '\(.*?\)', '' -replace '[®™©]', ''
    $nome = $nome -replace '\s+v?\d+([.\-_]\d+)+.*$', '' -replace '\s+(x64|x86|64-bit|32-bit|64 bits|32 bits)\s*$', ''
    $nome = $nome.Trim(' ', '-')
    $editor = ($App.Editor -replace ',?\s+(Inc\.?|LLC|Ltd\.?|Limited|Corporation|Corp\.?|GmbH|Co\.?|S\.A\.|AB|B\.V\.|Software|Technologies|Team)\b.*$', '').Trim()
    $produto = @($nome, ($nome -replace '\s+\d+$', ''))
    if ($editor -and $nome -like "$editor *") { $produto += $nome.Substring($editor.Length).Trim() }   # "Google Chrome" → "Chrome"
    if ($App.Pasta) { $produto += (Split-Path $App.Pasta -Leaf) }
    [pscustomobject]@{
        Produto = @($produto | ForEach-Object { ConvertTo-KChaveNome $_ } | Where-Object { $_.Length -ge 4 -and $_ -notin $genericos } | Sort-Object -Unique)
        Editor  = @(@($editor, $(if ($App.Pasta -and -not (Test-KPastaProtegida (Split-Path $App.Pasta -Parent))) { Split-Path (Split-Path $App.Pasta -Parent) -Leaf })) |
                    ForEach-Object { ConvertTo-KChaveNome $_ } | Where-Object { $_.Length -ge 3 } | Sort-Object -Unique)
    }
}

function Get-KTamanhoPasta([string]$Pasta) {
    try {
        $t = [long]0
        foreach ($f in ([IO.DirectoryInfo]$Pasta).EnumerateFiles('*', 'AllDirectories')) { $t += $f.Length }
        return $t
    } catch {}   # alguma subpasta sem acesso: vai pelo caminho lento, que pula
    try { (Get-ChildItem -LiteralPath $Pasta -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum } catch { 0 }
}

# .exe do programa e fabricantes gravados neles (só dá pra ler com ele ainda instalado)
function Get-KPistasApp($App) {
    $genericos = '^(unins|uninst|uninstall|setup|update|updater|helper|crash|launcher|vc_?redist|dotnet|node|python|java|7z|curl|ffmpeg|msiexec|rundll32|cmd|electron|elevate|squirrel)'
    $exes = @(if ($App.Pasta -and (Test-Path -LiteralPath $App.Pasta) -and -not (Test-KPastaProtegida $App.Pasta)) {
        Get-ChildItem -LiteralPath $App.Pasta -Filter *.exe -Depth 1 -File -ErrorAction SilentlyContinue | Select-Object -First 40 })
    $nomes = @($exes | ForEach-Object BaseName)
    if ("$($App.IconeFonte)" -match '([^\\"]+)\.exe') { $nomes += $Matches[1] }
    $marcas = @($exes | Where-Object { $_.BaseName -notmatch $genericos } | Select-Object -First 8 | ForEach-Object { $_.VersionInfo.CompanyName })
    [pscustomobject]@{
        Exes   = @($nomes | Where-Object { $_ -and $_.Length -ge 4 -and $_ -notmatch $genericos } | Sort-Object -Unique)
        Marcas = @($marcas | Where-Object { $_ -and $_ -notmatch 'Microsoft' } | Sort-Object -Unique)
    }
}

# O nome (pasta, chave, arquivo) é deste programa? Além do nome igual, reconhece:
#   "Silhouette Studio 8", "Silhouette_Studio-v4.5"            versão no fim
#   "Silhouette Studio Cache", "Silhouette Studio (backup)"    complemento conhecido
#   "com.aspexsoftware.Silhouette_Studio.8"                    identificador de fabricante (macOS, Java, Store)
# Qualquer outra palavra a mais quer dizer outro programa ("Visual Studio Code" não é o "Visual Studio").
function Test-KNomeRastro([string]$Nome, [string[]]$Produto) {
    if (-not $Nome -or -not $Produto) { return $false }
    # A maioria dos nomes nem contém o do programa: sai logo (são milhares por busca)
    $junto = $Nome.ToLowerInvariant() -replace '[^a-z0-9]', ''
    $tem = $false
    foreach ($p in $Produto) { if ($junto -eq $p) { return $true }; if ($junto.Contains($p)) { $tem = $true } }
    if (-not $tem) { return $false }
    $extra = '^(v?\d+|x64|x86|win|win32|win64|windows|cache|caches|data|dados|log|logs|setting|settings|config|configs|configuration|preferences|prefs|user|users|backup|backups|bak|old|temp|tmp|crash|crashes|crashpad|crashreports|reports|dumps|updater|update|updates|installer|setup|helper|profile|profiles|app|application|beta|alpha|trial|roaming|local|default)$'
    $casa = {
        param([string[]]$Partes)
        $junto = ''
        for ($i = 0; $i -lt $Partes.Count; $i++) {
            $junto += $Partes[$i]
            if ($junto.Length -lt 5 -or $Produto -notcontains $junto) { continue }
            if (-not @($Partes | Select-Object -Skip ($i + 1) | Where-Object { $_ -notmatch $extra }).Count) { return $true }
        }
        $false
    }
    $min = $Nome.ToLowerInvariant()
    if (& $casa @($min -split '[^a-z0-9]+' | Where-Object { $_ })) { return $true }
    # Identificador com pontos: a partir de cada segmento (o primeiro é com/org/net ou o fabricante)
    $seg = @($min -split '\.')
    for ($s = 1; $s -lt $seg.Count; $s++) {
        if (& $casa @(($seg[$s..($seg.Count - 1)] -join ' ') -split '[^a-z0-9]+' | Where-Object { $_ })) { return $true }
    }
    $false
}

# Confiança: Alta = sai marcado. Média = revise. Classe separa o porquê do Média:
#   Dados = configurações, presets e cache deste programa (o botão "Limpeza total" marca)
#   Conferir = documentos, item sem o nome do programa ou dividido com outro (só à mão)
function Get-KRastrosApp {
    param([Parameter(Mandatory)]$App, [switch]$Forcado)
    $pal = Get-KPalavrasApp $App
    $pistas = if ($App.PSObject.Properties['Pistas'] -and $App.Pistas) { $App.Pistas } else { Get-KPistasApp $App }
    $editores = @(@($pal.Editor) + @($pistas.Marcas | ForEach-Object { ConvertTo-KChaveNome ($_ -replace ',?\s+(Inc\.?|LLC|Ltd\.?|Limited|Corporation|Corp\.?|GmbH|Co\.?|S\.A\.)\s*$', '') } | Where-Object { $_.Length -ge 4 }) | Where-Object { $_ } | Sort-Object -Unique)
    # Outros programas instalados: as pastas deles não se tocam, e nome repetido (outra versão) fica pra conferir
    $demais = @(Get-KAppsInstalados -SemStore | Where-Object { $_.Chave -ne $App.Chave })
    $outras = @($demais | Where-Object { $_.Pasta -and $_.Pasta.TrimEnd('\') -ne "$($App.Pasta)".TrimEnd('\') } | ForEach-Object { $_.Pasta.TrimEnd('\') } | Sort-Object -Unique)
    $dosOutros = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($d in $demais) { foreach ($n in (Get-KPalavrasApp $d).Produto) { [void]$dosOutros.Add($n) } }
    $dividido = [bool]@($pal.Produto | Where-Object { $dosOutros.Contains($_) }).Count

    $achados = New-Object System.Collections.Generic.List[object]
    $vistos = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $add = {
        param($Tipo, $Caminho, $Confianca, $Obs = '', $Origem, $Classe)
        if (-not $vistos.Add("$Tipo|$Caminho")) { return }
        # Não mexe em pasta que contém (ou é) a pasta de outro programa ainda instalado
        if ($Tipo -eq 'Pasta' -and @($outras | Where-Object { $_ -eq $Caminho -or (Test-KDentro $_ $Caminho) })) { return }
        $tam = if ($Tipo -eq 'Pasta') { Get-KTamanhoPasta $Caminho } elseif ($Tipo -in 'Arquivo', 'Atalho') { (Get-Item -LiteralPath $Caminho -Force -ErrorAction SilentlyContinue).Length } else { 0 }
        if (-not $Classe) { $Classe = if ($Confianca -eq 'Alta') { 'Certo' } else { 'Conferir' } }
        $o = [pscustomobject]@{ Tipo = $Tipo; Caminho = $Caminho; Confianca = $Confianca; Classe = $Classe; Obs = $Obs; Bytes = [double]$tam; Tamanho = (Format-KTamanho $tam) }
        if ($Origem) { foreach ($p in 'Chave', 'Nomes', 'Padrao', 'Lista') { if ($Origem.PSObject.Properties[$p]) { $o | Add-Member $p $Origem.$p } } }
        $achados.Add($o)
    }
    $casa = { param($n) Test-KNomeRastro $n $pal.Produto }
    # Item com o nome do programa: $Tem = Certo, Dados ou Conferir. Com outra versão instalada, tudo vira Conferir.
    $porNome = {
        param($Tipo, $Caminho, $Tem, $Obs)
        if ($dividido) { & $add $Tipo $Caminho 'Média' 'outra versão deste programa continua instalada e pode usar' $null 'Conferir' }
        elseif ($Tem -eq 'Certo') { & $add $Tipo $Caminho 'Alta' $Obs }
        else { & $add $Tipo $Caminho 'Média' $Obs $null $Tem }
    }
    $sub = { param($p) try { [IO.Directory]::GetDirectories($p) } catch { @() } }
    $arqs = { param($p) try { [IO.Directory]::GetFiles($p) } catch { @() } }

    # Pasta de instalação
    if ($App.Pasta -and (Test-Path -LiteralPath $App.Pasta) -and -not (Test-KPastaProtegida $App.Pasta)) { & $add 'Pasta' $App.Pasta 'Alta' 'pasta de instalação' }

    # Pastas e arquivos com o nome do programa, em todas as contas do PC
    $dadosTxt = 'configurações, presets e cache do programa'
    $raizes = New-Object System.Collections.Generic.List[object]
    $raiz = { param($Pasta, $Tem, $Obs, $Fundo) if ($Pasta -and (Test-Path -LiteralPath $Pasta)) { $raizes.Add(@{ Pasta = $Pasta; Tem = $Tem; Obs = $Obs; Fundo = $Fundo; Pessoal = ($Pasta -match '^[A-Z]:\\Users\\[^\\]+$') }) } }
    foreach ($p in $env:ProgramFiles, ${env:ProgramFiles(x86)}, "$env:ProgramFiles\Common Files", "${env:ProgramFiles(x86)}\Common Files") { & $raiz $p 'Certo' '' $false }
    & $raiz $env:ProgramData 'Certo' 'dados do programa (todas as contas)' $true
    & $raiz "$env:PUBLIC\Documents" 'Conferir' 'documentos públicos: podem ter arquivos seus' $false
    & $raiz "$env:SystemRoot\Temp" 'Certo' 'temporários' $false
    foreach ($u in @(@(Get-KPastasUsuarios) + @($env:USERPROFILE) | Sort-Object -Unique)) {
        $de = if ($u -ne $env:USERPROFILE) { " (conta $(Split-Path $u -Leaf))" } else { '' }
        & $raiz "$u\AppData\Roaming" 'Dados' "$dadosTxt$de" $true
        & $raiz "$u\AppData\Local" 'Dados' "$dadosTxt$de" $true
        & $raiz "$u\AppData\LocalLow" 'Dados' "$dadosTxt$de" $true
        & $raiz "$u\AppData\Local\Programs" 'Certo' "instalação só pra uma conta$de" $false
        & $raiz "$u\AppData\Local\Temp" 'Certo' "temporários$de" $false
        foreach ($v in 'Program Files', 'Program Files (x86)', 'ProgramData') { & $raiz "$u\AppData\Local\VirtualStore\$v" 'Dados' "configurações que o Windows desviou (VirtualStore)$de" $true }
        & $raiz $u 'Dados' "$dadosTxt$de" $false
        & $raiz "$u\Documents" 'Conferir' "Documentos: pode ter projetos seus$de" $false
    }
    # "Documentos" pode estar no OneDrive ou em outra unidade
    $docs = [Environment]::GetFolderPath('MyDocuments')
    if ($docs -and $docs -ne "$env:USERPROFILE\Documents") { & $raiz $docs 'Conferir' 'Documentos: pode ter projetos seus' $false }

    $pularFundo = 'Microsoft', 'Packages', 'Temp', 'Programs', 'VirtualStore', 'Package Cache', 'K-Bench', 'CrashDumps', 'D3DSCache', 'Application Data', 'Dados de Aplicativos', 'Temporary Internet Files', 'History', 'Histórico'
    foreach ($r in $raizes) {
        foreach ($d in & $sub $r.Pasta) {
            $n = [IO.Path]::GetFileName($d)
            if (& $casa $n) {
                # Solta na pasta pessoal: ".programa" é configuração; "Programa" pode ser do usuário (um cofre do Obsidian)
                if ($r.Pessoal -and -not $n.StartsWith('.')) { & $porNome 'Pasta' $d 'Conferir' 'na sua pasta pessoal: pode ter arquivos seus' }
                else { & $porNome 'Pasta' $d $r.Tem $r.Obs }
                continue
            }
            $doFabricante = $editores -contains (ConvertTo-KChaveNome $n)
            if (-not $doFabricante -and (-not $r.Fundo -or $n -in $pularFundo)) { continue }
            # Dentro da pasta do fabricante; nas de dados, também dentro de qualquer outra (o nome do fabricante lá nem sempre é o do registro)
            $filhos = @(& $sub $d)
            $doApp = @($filhos | Where-Object { & $casa ([IO.Path]::GetFileName($_)) })
            foreach ($f in $doApp) { & $porNome 'Pasta' $f $(if ($doFabricante -or $r.Tem -ne 'Certo') { $r.Tem } else { 'Dados' }) $r.Obs }
            # Pasta do fabricante que vai ficar vazia
            if ($doFabricante -and $doApp.Count -eq $filhos.Count -and -not @(& $arqs $d).Count) {
                & $add 'Pasta' $d 'Média' 'pasta do fabricante (ficaria vazia)' $null $(if ($dividido) { 'Conferir' } else { 'Dados' })
            }
        }
        # Arquivo solto (Programa.ini, Programa_settings.xml). Em Documentos, Program Files e pasta pessoal, não.
        if ($r.Fundo -or $r.Obs -like 'temporários*') {
            foreach ($f in & $arqs $r.Pasta) { if (& $casa ([IO.Path]::GetFileNameWithoutExtension($f))) { & $porNome 'Arquivo' $f $r.Tem $r.Obs } }
        }
    }

    # App da Store do mesmo programa que já saiu, mas deixou os dados
    $pacotes = $null
    foreach ($d in & $sub "$env:LOCALAPPDATA\Packages") {
        $fam = [IO.Path]::GetFileName($d)
        if (-not (& $casa (($fam -split '_')[0]))) { continue }
        if ($null -eq $pacotes) { $pacotes = @(Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object PackageFamilyName) }
        if ($pacotes -notcontains $fam) { & $porNome 'Pasta' $d 'Dados' 'dados da versão da Microsoft Store' }
    }

    # O que o Windows guarda por .exe: despejos de erro, relatórios de falha e o Prefetch
    $exes = @(@($pistas.Exes) + @($App.Nome) | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() } | Sort-Object -Unique)
    foreach ($u in @(Get-KPastasUsuarios)) {
        foreach ($f in & $arqs "$u\AppData\Local\CrashDumps") { if ([IO.Path]::GetFileName($f) -match '^(.+)\.exe\.\d+\.dmp$' -and $exes -contains $Matches[1].ToLowerInvariant()) { & $porNome 'Arquivo' $f 'Certo' 'despejo de erro do programa' } }
    }
    foreach ($w in "$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportArchive", "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportQueue") {
        foreach ($d in & $sub $w) {
            # AppCrash_<exe cortado em ~20 letras>_<hash>_...
            if ([IO.Path]::GetFileName($d) -notmatch '^\w+?_(.{6,}?)_[0-9a-f]{16,}') { continue }
            $x = $Matches[1].ToLowerInvariant()
            if (@($exes | Where-Object { "$_.exe" -eq $x -or ($x.Length -ge 15 -and "$_.exe".StartsWith($x)) }).Count) { & $porNome 'Pasta' $d 'Certo' 'relatório de falha do programa' }
        }
    }
    foreach ($f in & $arqs "$env:SystemRoot\Prefetch") { if ([IO.Path]::GetFileName($f) -match '^(.+)\.EXE-[0-9A-F]{8}\.pf$' -and $exes -contains $Matches[1].ToLowerInvariant()) { & $porNome 'Arquivo' $f 'Certo' 'histórico de abertura (Prefetch)' } }

    # Registro: máquina, esta conta e as outras contas que estiverem carregadas
    $regs = @('HKEY_LOCAL_MACHINE\SOFTWARE', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node', 'HKEY_CURRENT_USER\Software')
    $eu = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $regs += @([Microsoft.Win32.Registry]::Users.GetSubKeyNames() | Where-Object { $_ -match '^S-1-5-21-[\d-]+$' -and $_ -ne $eu } | ForEach-Object { "HKEY_USERS\$_\Software" })
    foreach ($b in $regs) {
        $k = Open-KReg $b
        if (-not $k) { continue }
        $tem = if ($b -like 'HKEY_LOCAL*') { 'Certo' } else { 'Dados' }
        $obs = if ($tem -eq 'Dados') { $dadosTxt } else { '' }
        foreach ($n in $k.GetSubKeyNames()) {
            if ($n -in 'Microsoft', 'Classes', 'Policies', 'Wow6432Node', 'Windows', 'Clients', 'RegisteredApplications', 'K-Bench') { continue }
            if (& $casa $n) { & $porNome 'Chave' "$b\$n" $tem $obs; continue }
            $doFabricante = $editores -contains (ConvertTo-KChaveNome $n)
            $filhos = @(Get-KSubChavesReg $k $n)
            $doApp = @($filhos | Where-Object { & $casa $_ })
            foreach ($s in $doApp) { & $porNome 'Chave' "$b\$n\$s" $(if ($doFabricante) { $tem } else { 'Dados' }) $obs }
            if ($doFabricante -and $doApp.Count -eq $filhos.Count) {
                $fk = try { $k.OpenSubKey($n) } catch { $null }
                if ($fk) { if (-not $fk.ValueCount) { & $add 'Chave' "$b\$n" 'Média' 'chave do fabricante (ficaria vazia)' $null $(if ($dividido) { 'Conferir' } else { 'Dados' }) }; $fk.Close() }
            }
        }
        $k.Close()
    }
    if ($App.ChavePS -and (Test-Path -LiteralPath $App.ChavePS)) { & $add 'Chave' $App.Chave $(if ($Forcado) { 'Alta' } else { 'Média' }) 'entrada em Programas instalados' }

    # Atalhos (Iniciar e Área de Trabalho) que apontam pra pasta do programa ou têm o nome dele
    $sh = New-Object -ComObject WScript.Shell
    $locais = @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs",
                "$env:PUBLIC\Desktop", [Environment]::GetFolderPath('Desktop')) | Where-Object { Test-Path $_ }
    foreach ($l in $locais) {
        foreach ($d in Get-ChildItem -LiteralPath $l -Directory -Recurse -Force -ErrorAction SilentlyContinue) {
            if (& $casa $d.Name) {
                # Na Área de Trabalho, uma pasta com o nome do programa é do usuário
                if ($l -like '*\Start Menu\*') { & $porNome 'Pasta' $d.FullName 'Certo' 'pasta no Menu Iniciar' }
                else { & $add 'Pasta' $d.FullName 'Média' 'pasta na Área de Trabalho: pode ter arquivos seus' }
            }
        }
        foreach ($f in Get-ChildItem -LiteralPath $l -Filter *.lnk -Recurse -Force -ErrorAction SilentlyContinue) {
            $alvo = try { $sh.CreateShortcut($f.FullName).TargetPath } catch { '' }
            if ($App.Pasta -and $alvo -and (Test-KDentro $alvo $App.Pasta)) { & $add 'Atalho' $f.FullName 'Alta' }
            elseif ((& $casa $f.BaseName) -and -not ($alvo -and (Test-Path -LiteralPath $alvo))) { & $porNome 'Atalho' $f.FullName 'Certo' '' }
        }
    }

    # Inicialização automática (os serviços saem na varredura profunda)
    foreach ($rk in 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run') {
        $k = Open-KReg $rk
        if (-not $k) { continue }
        foreach ($v in $k.GetValueNames()) {
            if ($App.Pasta -and (Test-KRefPastas "$($k.GetValue($v))" @($App.Pasta.TrimEnd('\').ToLowerInvariant()))) { & $add 'Inicialização' "$rk|$v" 'Alta' }
            elseif (& $casa $v) { & $porNome 'Inicialização' "$rk|$v" 'Certo' '' }
        }
        $k.Close()
    }
    # Tarefas agendadas que rodam algo da pasta do programa ou têm o nome dele
    foreach ($t in Get-KTarefasTerceiros) {
        $execs = @($t.Acoes | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join ' '
        if ($App.Pasta -and (Test-KRefPastas $execs @($App.Pasta.TrimEnd('\').ToLowerInvariant()))) { & $add 'Tarefa' "$($t.TaskPath)$($t.TaskName)" 'Alta' }
        elseif ((& $casa $t.TaskName) -or @($pal.Produto | Where-Object { $_.Length -ge 5 -and (ConvertTo-KChaveNome $t.TaskName).StartsWith($_) }).Count) {
            & $porNome 'Tarefa' "$($t.TaskPath)$($t.TaskName)" 'Certo' ''
        }
    }

    # Varredura profunda: tudo que aponta pra pasta do programa (COM, tipos de arquivo, menu do botão
    # direito, extensões do Explorer, App Paths, drivers, firewall, PATH, histórico do Windows)
    $deInstalacao = { $_.Tipo -eq 'Pasta' -and $_.Obs -notmatch '^(pasta n|temporários|relatório)' }
    $pastasAlta = @(@($App.Pasta) + @($achados | Where-Object $deInstalacao | Where-Object Confianca -eq 'Alta' | ForEach-Object Caminho))
    $pastasMedia = @($achados | Where-Object $deInstalacao | Where-Object Classe -eq 'Dados' | ForEach-Object Caminho)
    foreach ($x in Get-KRastrosProfundos -Pastas $pastasAlta -PastasMedia $pastasMedia -Palavras $pal.Produto) { & $add $x.Tipo $x.Caminho $x.Confianca $x.Obs $x }
    # O que o K-Bench anotou quando instalou este programa pela aba Pacotes
    foreach ($x in Get-KRastrosInstalacao $App $pal.Produto) {
        # Outro programa se atualizou no mesmo minuto: o que está na pasta dele, ou é a entrada dele, não é rastro deste
        if ($x.Tipo -in 'Pasta', 'Atalho' -and @($outras | Where-Object { Test-KDentro $x.Caminho $_ }).Count) { continue }
        if ($x.Tipo -eq 'Chave' -and @($demais | Where-Object { $_.Chave -eq $x.Caminho }).Count) { continue }
        & $add $x.Tipo $x.Caminho $x.Confianca $x.Obs $null $x.Classe
    }

    # Remove itens que estão dentro de uma pasta ou chave já listada (saem junto). Só vale se a de fora for
    # pelo menos tão certa quanto a de dentro: senão, manter a de fora esconderia um rastro certo.
    $peso = @{ Certo = 2; Dados = 1; Conferir = 0 }
    $pastas = @($achados | Where-Object Tipo -eq 'Pasta')
    $chaves = @($achados | Where-Object Tipo -eq 'Chave')
    @($achados | Where-Object {
        $c = $_.Caminho; $p = $peso[$_.Classe]
        $alvo = if ($_.Tipo -eq 'Valor') { $_.Chave } elseif ($_.Tipo -eq 'Chave') { $c }
        -not ($_.Tipo -in 'Pasta', 'Arquivo', 'Atalho' -and @($pastas | Where-Object { $peso[$_.Classe] -ge $p -and (Test-KDentro $c $_.Caminho) }).Count) -and
        -not ($alvo -and @($chaves | Where-Object { $peso[$_.Classe] -ge $p -and ((Test-KDentro $alvo $_.Caminho) -or ($_.Caminho -eq $alvo -and $c -ne $_.Caminho)) }).Count)
    })
}

# ── Remoção com backup ─────────────────────────────────────────
function Remove-KRastros {
    param([Parameter(Mandatory)][object[]]$Itens, [string]$Nome = 'programa')
    $seguro = ($Nome -replace '[^\w\- ]', '').Trim()
    $bk = Join-Path $KB.Raiz "estado\desinstalados\$(Get-Date -Format 'yyyyMMdd_HHmmss')_$seguro"
    New-Item -ItemType Directory -Path $bk -Force | Out-Null
    Add-Type -AssemblyName Microsoft.VisualBasic
    $n = 0; $erros = 0; $i = 0
    $ordem = @{ 'Serviço' = 0; 'Tarefa' = 1; 'Inicialização' = 2; 'Firewall' = 2; 'Atalho' = 3; 'Arquivo' = 4; 'Pasta' = 5; 'Valor' = 6; 'PATH' = 6; 'Chave' = 7 }

    # Processos rodando de dentro das pastas que vão sair
    $pastas = @($Itens | Where-Object Tipo -eq 'Pasta' | ForEach-Object Caminho)
    foreach ($pr in Get-Process -ErrorAction SilentlyContinue) {
        $exe = try { $pr.Path } catch { $null }
        if ($exe -and @($pastas | Where-Object { Test-KDentro $exe $_ }).Count) { Write-KLog "Encerrando $($pr.ProcessName)" Detalhe; try { $pr.Kill() } catch {} }
    }

    # Dentro de cada tipo, do mais fundo pro mais raso (a pasta do fabricante sai depois da do programa)
    foreach ($it in $Itens | Sort-Object { $ordem[$_.Tipo] }, { -"$($_.Caminho)".Length }) {
        $i++
        try {
            if ($it.Tipo -in 'Pasta', 'Arquivo', 'Atalho' -and -not (Test-Path -LiteralPath $it.Caminho)) { continue }   # já saiu junto com outra
            switch ($it.Tipo) {
                'Serviço' {
                    & reg.exe export "HKLM\SYSTEM\CurrentControlSet\Services\$($it.Caminho)" (Join-Path $bk "servico_$i.reg") /y 2>&1 | Out-Null
                    Stop-Service -Name $it.Caminho -Force -ErrorAction SilentlyContinue
                    $r = & sc.exe delete $it.Caminho 2>&1
                    if ($LASTEXITCODE -ne 0) { throw "$r" }
                }
                'Tarefa' {
                    $tp = $it.Caminho.Substring(0, $it.Caminho.LastIndexOf('\') + 1); $tn = $it.Caminho.Substring($it.Caminho.LastIndexOf('\') + 1)
                    Export-ScheduledTask -TaskPath $tp -TaskName $tn | Set-Content (Join-Path $bk "tarefa_$i.xml") -Encoding Unicode
                    Add-Content (Join-Path $bk 'tarefas.txt') "tarefa_$i.xml|$($it.Caminho)" -Encoding UTF8
                    Unregister-ScheduledTask -TaskPath $tp -TaskName $tn -Confirm:$false -ErrorAction Stop
                }
                'Inicialização' {
                    $k, $v = $it.Caminho -split '\|', 2
                    & reg.exe export $k (Join-Path $bk "inicializacao_$i.reg") /y 2>&1 | Out-Null
                    Remove-ItemProperty -Path "Registry::$k" -Name $v -ErrorAction Stop
                }
                'Valor' {
                    # Um valor, ou uma lista deles (associações de várias extensões)
                    $j = 0
                    foreach ($v in $(if ($it.PSObject.Properties['Lista'] -and $it.Lista) { @($it.Lista) } else { @($it) })) {
                        $j++
                        & reg.exe export $v.Chave (Join-Path $bk "valor_${i}_$j.reg") /y 2>&1 | Out-Null
                        if ($LASTEXITCODE -ne 0) { throw "backup de $($v.Chave) falhou; não removido" }
                        $k = Open-KReg $v.Chave -Escrita
                        if (-not $k) { throw "$($v.Chave) não abriu pra escrita" }
                        if ($v.Padrao) { $k.SetValue('', [string]$v.Padrao) }
                        else { foreach ($nv in @($v.Nomes)) { $k.DeleteValue("$nv", $false) } }
                        $k.Close()
                    }
                }
                'Firewall' {
                    $nm, $ap = $it.Caminho -split '\|', 2
                    $fw = New-Object -ComObject HNetCfg.FwPolicy2
                    $regras = @($fw.Rules | Where-Object { $_.Name -eq $nm -and $_.ApplicationName -eq $ap })
                    $regras | Select-Object Name, Description, ApplicationName, ServiceName, Protocol, LocalPorts, RemotePorts, LocalAddresses, RemoteAddresses,
                        Direction, Action, Enabled, Profiles, Grouping, InterfaceTypes, EdgeTraversal |
                        ConvertTo-Json -Depth 2 | Set-Content (Join-Path $bk "firewall_$i.json") -Encoding UTF8
                    # Remove pelo nome só enquanto a próxima regra com esse nome for deste programa
                    foreach ($x in $regras) {
                        $prox = @($fw.Rules | Where-Object { $_.Name -eq $nm }) | Select-Object -First 1
                        if (-not $prox -or $prox.ApplicationName -ne $ap) { break }
                        $fw.Rules.Remove($nm)
                    }
                    if (@($fw.Rules | Where-Object { $_.Name -eq $nm -and $_.ApplicationName -eq $ap }).Count) { throw 'outra regra com o mesmo nome na frente: remova pelo Firewall do Windows' }
                }
                'PATH' {
                    $esc, $ent = $it.Caminho -split '\|', 2
                    $kn = if ($esc -eq 'Máquina') { 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' } else { 'HKEY_CURRENT_USER\Environment' }
                    $k = Open-KReg $kn -Escrita
                    $atual = "$($k.GetValue('Path', '', 'DoNotExpandEnvironmentNames'))"
                    Add-Content (Join-Path $bk 'path.txt') "$esc|$ent" -Encoding UTF8
                    $novo = @($atual -split ';' | Where-Object { $_ -and $_.Trim().TrimEnd('\') -ne $ent.TrimEnd('\') }) -join ';'
                    $k.SetValue('Path', $novo, [Microsoft.Win32.RegistryValueKind]::ExpandString)
                    $k.Close()
                }
                'Chave' {
                    # Uma chave, ou uma lista delas (os tipos de arquivo do programa)
                    $j = 0
                    foreach ($ch in $(if ($it.PSObject.Properties['Lista'] -and $it.Lista) { @($it.Lista) } else { @($it.Caminho) })) {
                        $j++
                        $tk = Open-KReg $ch
                        if (-not $tk) { continue }   # já saiu (o desinstalador do programa levou)
                        $tk.Close()
                        & reg.exe export $ch (Join-Path $bk "chave_${i}_$j.reg") /y 2>&1 | Out-Null
                        if ($LASTEXITCODE -ne 0) { throw "backup de $ch falhou; não removida" }
                        Remove-Item -LiteralPath "Registry::$ch" -Recurse -Force -ErrorAction Stop
                    }
                }
                'Pasta' {
                    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($it.Caminho, 'OnlyErrorDialogs', 'SendToRecycleBin')
                }
                default {
                    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($it.Caminho, 'OnlyErrorDialogs', 'SendToRecycleBin')
                }
            }
            $n++
            Write-KLog "$($it.Tipo): $($it.Caminho)" Detalhe
        } catch {
            $erros++
            Write-KLog "$($it.Tipo) $($it.Caminho): $($_.Exception.Message.Trim())" Aviso
        }
    }
    $Itens | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $bk 'itens.json') -Encoding UTF8
    Write-KLog "$n rastro(s) removido(s)$(if ($erros) { ", $erros não (em uso ou protegido)" }). Arquivos na Lixeira; registro e tarefas em $bk" $(if ($erros) { 'Aviso' } else { 'OK' })
    $bk
}

# Desfaz a parte de registro/tarefas/serviços (os arquivos voltam pela Lixeira)
function Restore-KRastros([Parameter(Mandatory)][string]$Pasta) {
    foreach ($r in Get-ChildItem $Pasta -Filter *.reg) { & reg.exe import $r.FullName 2>&1 | Out-Null; Write-KLog "Registro restaurado: $($r.Name)" Detalhe }
    $lista = Join-Path $Pasta 'tarefas.txt'
    if (Test-Path $lista) {
        foreach ($l in Get-Content $lista -Encoding UTF8) {
            $arq, $cam = $l -split '\|', 2
            try { Register-ScheduledTask -Xml (Get-Content (Join-Path $Pasta $arq) -Raw) -TaskName $cam -Force | Out-Null; Write-KLog "Tarefa restaurada: $cam" Detalhe } catch { Write-KLog "Tarefa $cam`: $($_.Exception.Message)" Aviso }
        }
    }
    foreach ($j in Get-ChildItem $Pasta -Filter 'firewall_*.json') {
        try {
            $fw = New-Object -ComObject HNetCfg.FwPolicy2
            foreach ($d in @(Get-Content $j.FullName -Raw -Encoding UTF8 | ConvertFrom-Json)) {
                $nr = New-Object -ComObject HNetCfg.FWRule
                foreach ($p in 'Name', 'Description', 'ApplicationName', 'ServiceName', 'Protocol', 'LocalPorts', 'RemotePorts', 'LocalAddresses', 'RemoteAddresses', 'Direction', 'Action', 'Enabled', 'Profiles', 'Grouping', 'InterfaceTypes', 'EdgeTraversal') {
                    if ($null -ne $d.$p -and "$($d.$p)" -ne '') { try { $nr.$p = $d.$p } catch {} }
                }
                $fw.Rules.Add($nr)
                Write-KLog "Regra do firewall restaurada: $($d.Name)" Detalhe
            }
        } catch { Write-KLog "Firewall ($($j.Name)): $($_.Exception.Message)" Aviso }
    }
    $lp = Join-Path $Pasta 'path.txt'
    if (Test-Path $lp) {
        foreach ($l in Get-Content $lp -Encoding UTF8) {
            $esc, $ent = $l -split '\|', 2
            $kn = if ($esc -eq 'Máquina') { 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' } else { 'HKEY_CURRENT_USER\Environment' }
            $k = Open-KReg $kn -Escrita
            $atual = "$($k.GetValue('Path', '', 'DoNotExpandEnvironmentNames'))"
            if (@($atual -split ';') -notcontains $ent) { $k.SetValue('Path', ($atual.TrimEnd(';') + ";$ent"), [Microsoft.Win32.RegistryValueKind]::ExpandString); Write-KLog "PATH restaurado: $ent" Detalhe }
            $k.Close()
        }
    }
    Write-KLog 'Registro, tarefas, firewall e PATH restaurados. Pastas e atalhos: restaure pela Lixeira. Serviços voltam após reiniciar.' OK
}

# Fluxo completo pra linha de comando: desinstala, caça rastros e remove os de confiança alta
function Invoke-KDesinstalacaoCompleta {
    param([Parameter(Mandatory)][string]$Nome, [switch]$Forcar, [bool]$Silencioso = $true, [switch]$Total)   # Total: leva também configurações e presets
    $apps = @(Get-KAppsInstalados | Where-Object { $_.Nome -like $Nome -or $_.Nome -eq $Nome })
    if ($apps.Count -ne 1) {
        if (-not $apps) { Write-KLog "Nenhum programa instalado com o nome '$Nome' (veja -ListarInstalados; aceita curinga *)" Erro }
        else { Write-KLog "Mais de um programa com '$Nome': $(($apps | ForEach-Object Nome) -join ' | ')" Erro }
        return
    }
    $app = $apps[0]
    $st = Invoke-KDesinstaladorApp $app $Silencioso
    if ($st -eq 'AindaInstalado' -and -not $Forcar) { Write-KLog 'Nada removido. Use -Forcar pra limpar os rastros mesmo assim.' Aviso; return }
    if ($app.Tipo -in 'Store', 'Winget') { return }
    $r = @(Get-KRastrosApp $app -Forcado:($st -ne 'Removido'))
    foreach ($x in $r) { Write-KLog ("[{0}] {1}: {2} {3}" -f $x.Classe, $x.Tipo, $x.Caminho, $x.Obs) Detalhe }
    $alta = @($r | Where-Object { $_.Classe -eq 'Certo' -or ($Total -and $_.Classe -eq 'Dados') })
    if ($alta) { Remove-KRastros $alta $app.Nome | Out-Null } else { Write-KLog 'Nenhum rastro de confiança alta' OK }
    $dados = if ($Total) { 0 } else { @($r | Where-Object Classe -eq 'Dados').Count }
    $conf = @($r | Where-Object Classe -eq 'Conferir').Count
    if ($dados) { Write-KLog "$dados item(ns) de configurações, presets e cache ficaram. Pra reinstalar do zero, use -LimpezaTotal." Info }
    if ($conf) { Write-KLog "$conf item(ns) pra conferir ficaram (documentos ou dúvida); revise na aba Programas." Info }
}
