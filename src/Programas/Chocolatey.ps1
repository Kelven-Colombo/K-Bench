# ============================================================
#  Chocolatey: pros pacotes que o usuário adiciona com "choco install".
#  O próprio Chocolatey só é instalado na primeira vez que precisar,
#  pelo instalador oficial (community.chocolatey.org).
# ============================================================

function Get-KPastaChoco {
    if ($env:ChocolateyInstall) { return $env:ChocolateyInstall }
    Join-Path $env:ProgramData 'chocolatey'
}

function Get-KCaminhoChoco {
    $c = Join-Path (Get-KPastaChoco) 'bin\choco.exe'
    if (Test-Path $c) { return $c }
    $g = Get-Command choco.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($g) { $g.Source }
}

function Install-KChoco {
    if (Get-KCaminhoChoco) { return $true }
    Write-KLog 'Instalando o Chocolatey (instalador oficial de community.chocolatey.org)' Info
    $cmd = "[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072; " +
           "iex ((New-Object Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))"
    Invoke-KNativo "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "`"$cmd`"") -TimeoutMin 10 | Out-Null
    if (Get-KCaminhoChoco) { Write-KLog 'Chocolatey pronto' OK; return $true }
    Write-KLog 'Não deu pra instalar o Chocolatey (sem internet?)' Erro
    $false
}

# Instalado pelo Chocolatey = existe a pasta lib\<id> (bem mais rápido que "choco list")
function Test-KChocoInstalado([string]$Id) {
    Test-Path -LiteralPath (Join-Path (Get-KPastaChoco) "lib\$Id")
}

function Invoke-KChoco {
    param([Parameter(Mandatory)][ValidateSet('install', 'uninstall', 'upgrade')][string]$Acao, [Parameter(Mandatory)][string]$Pacote)
    $ch = Get-KCaminhoChoco
    if (-not $ch) { return [pscustomobject]@{ Resultado = 'Erro'; Hex = 'sem Chocolatey' } }
    $r = Invoke-KNativo $ch @($Acao, $Pacote, '-y', '--limit-output') -Utf8 -TimeoutMin 45
    $res = switch ($r.Codigo) { 0 { 'OK' } { $_ -in 1641, 3010 } { 'Reinicio' } default { 'Erro' } }
    [pscustomobject]@{ Resultado = $res; Hex = "$($r.Codigo)" }
}

# Dados de um pacote pela API pública do Chocolatey (não precisa do choco instalado)
function Get-KInfoChoco([string]$Id) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        $f = "tolower(Id) eq '$($Id.ToLower() -replace "'", "''")' and IsLatestVersion"
        $r = Invoke-WebRequest "https://community.chocolatey.org/api/v2/Packages()?`$filter=$([uri]::EscapeDataString($f))" -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop
        [xml]$x = $r.Content
        $e = @($x.feed.entry)[0]
        if (-not $e) { return $null }
        $p = $e.properties
        $desc = "$($p.Summary)".Trim()
        if (-not $desc) { $desc = (("$($p.Description)" -split '(?<=\.)\s|\r?\n')[0]).Trim() }
        [pscustomobject]@{
            Id = $(if ($e.title -is [string]) { $e.title } else { "$($e.title.'#text')" }); Nome = "$($p.Title)".Trim(); Editor = "$($p.Authors)".Trim(); Descricao = $desc
            Site = "$($p.ProjectUrl)".Trim(); Tags = @("$($p.Tags)" -split '\s+' | Where-Object { $_ }); Versao = "$($p.Version)"
        }
    } catch { Write-KLog "Chocolatey: $($_.Exception.Message)" Detalhe; $null }
}

# Busca pelo nome na API pública do Chocolatey (ordem de relevância do próprio site)
function Search-KChoco([string]$Texto, [int]$Max = 10) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        $q = [uri]::EscapeDataString("'$($Texto -replace "'", "''")'")
        $r = Invoke-WebRequest "https://community.chocolatey.org/api/v2/Search()?searchTerm=$q&targetFramework=''&includePrerelease=false&`$filter=IsLatestVersion&`$top=$Max" -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop
        [xml]$x = $r.Content
        foreach ($e in @($x.feed.entry)) {
            if (-not $e) { continue }
            $p = $e.properties
            $desc = "$($p.Summary)".Trim()
            if (-not $desc) { $desc = (("$($p.Description)" -split '(?<=\.)\s|\r?\n')[0]).Trim() }
            $id = if ($e.title -is [string]) { $e.title } else { "$($e.title.'#text')" }
            [pscustomobject]@{ Nome = $(if ("$($p.Title)".Trim()) { "$($p.Title)".Trim() } else { $id }); Id = $id; Versao = "$($p.Version)"; Fonte = 'choco'
                               Descricao = $desc; Site = "$($p.ProjectUrl)".Trim(); Downloads = [int]"0$($p.DownloadCount.'#text')" }
        }
    } catch { Write-KLog "Chocolatey: $($_.Exception.Message)" Detalhe }
}
