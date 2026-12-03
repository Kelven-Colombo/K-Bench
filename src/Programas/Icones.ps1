# ============================================================
#  Ícones das listas de programas, guardados em
#  C:\ProgramData\K-Bench\cache\icones (só extrai/baixa uma vez).
#   - Instalados: o ícone do próprio programa (DisplayIcon do registro,
#     ícone do MSI, executável da pasta) ou o logo do app da Store.
#   - Pacotes (ainda não instalados): o ícone do site oficial.
#  Sem ícone, a lista mostra a inicial do nome.
# ============================================================

function Get-KPastaIcones {
    $d = Join-Path $KB.Raiz 'cache\icones'
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    $d
}

function Get-KHashCurto([string]$Texto) {
    $md5 = [Security.Cryptography.MD5]::Create()
    try { ([BitConverter]::ToString($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($Texto))) -replace '-', '').Substring(0, 16).ToLower() }
    finally { $md5.Dispose() }
}

function Get-KLetra([string]$Nome) {
    $m = [regex]::Match("$Nome", '[\p{L}\p{N}]')
    if ($m.Success) { $m.Value.ToUpper() } else { '?' }
}

# ── Ícone de arquivo (.exe/.dll/.ico) em PNG de 48 px ──
function Initialize-KExtratorIcone {
    if ('KBench.Icone' -as [type]) { return }
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace KBench {
    public static class Icone {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        static extern int SHDefExtractIconW(string arquivo, int indice, uint flags, out IntPtr grande, out IntPtr pequeno, uint tamanho);
        [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);
        public static bool Salvar(string arquivo, int indice, string png, int tam) {
            IntPtr g, p;
            if (SHDefExtractIconW(arquivo, indice, 0, out g, out p, (uint)(tam | (16 << 16))) != 0 || g == IntPtr.Zero) return false;
            try {
                using (var ic = System.Drawing.Icon.FromHandle(g))
                using (var bmp = ic.ToBitmap()) bmp.Save(png, System.Drawing.Imaging.ImageFormat.Png);
                return true;
            } catch { return false; }
            finally { DestroyIcon(g); if (p != IntPtr.Zero) DestroyIcon(p); }
        }
    }
}
'@
}

# "C:\x\app.exe",0  /  C:\x\app.exe,-101  /  C:\x\app.ico  →  caminho, índice
function Split-KCaminhoIcone([string]$Texto) {
    $t = [Environment]::ExpandEnvironmentVariables("$Texto".Trim())
    if (-not $t) { return $null }
    $i = 0
    if ($t -match '^"?(.+?)"?\s*,\s*(-?\d+)\s*$') { $t = $Matches[1]; $i = [int]$Matches[2] }
    $t = $t.Trim('"', ' ')
    if (-not $t -or $t -match '^[a-z]+://' -or -not (Test-Path -LiteralPath $t -PathType Leaf)) { return $null }
    @{ Arquivo = $t; Indice = $i }
}

# {12345678-ABCD-...} → chave do MSI em Installer\Products (o GUID "empacotado")
function ConvertTo-KGuidMsi([string]$Guid) {
    $g = $Guid.Trim('{', '}') -replace '-', ''
    if ($g.Length -ne 32) { return $null }
    $inv = { param($s) -join $s.ToCharArray()[($s.Length - 1)..0] }
    $r = (& $inv $g.Substring(0, 8)) + (& $inv $g.Substring(8, 4)) + (& $inv $g.Substring(12, 4))
    for ($i = 16; $i -lt 32; $i += 2) { $r += $g[$i + 1] + $g[$i] }
    $r.ToUpper()
}

# De onde tirar o ícone de um programa instalado (pela ordem: registro, MSI, executável da pasta, desinstalador)
function Get-KFontesIconeApp($App) {
    if ($App.IconeFonte) { Split-KCaminhoIcone $App.IconeFonte }
    if ($App.Msi -and $App.Codigo -match '^\{[0-9A-Fa-f-]{36}\}$') {
        $pk = ConvertTo-KGuidMsi $App.Codigo
        if ($pk) { Split-KCaminhoIcone (Get-ItemProperty "HKLM:\SOFTWARE\Classes\Installer\Products\$pk" -Name ProductIcon -ErrorAction SilentlyContinue).ProductIcon }
    }
    if ($App.Pasta -and (Test-Path -LiteralPath $App.Pasta)) {
        $exes = @(Get-ChildItem -LiteralPath $App.Pasta -Filter *.exe -File -ErrorAction SilentlyContinue |
                  Where-Object { $_.Name -notmatch '^(unins|uninst|uninstall|update|updater|crash|helper|setup|installer|elevate|notification)' })
        $palavras = @(($App.Nome -replace '[^\p{L}\p{N} ]', ' ').ToLower() -split '\s+' | Where-Object { $_.Length -ge 3 })
        $e = $exes | Where-Object { $n = $_.BaseName.ToLower(); @($palavras | Where-Object { $n -like "*$_*" }).Count } | Select-Object -First 1
        if (-not $e -and $exes.Count -eq 1) { $e = $exes[0] }
        if ($e) { @{ Arquivo = $e.FullName; Indice = 0 } }
    }
    $u = (Split-KLinhaComando "$($App.Desinstalar)")[0]
    if ($u -and $u -notmatch 'msiexec' -and (Test-Path -LiteralPath $u -PathType Leaf)) { @{ Arquivo = $u; Indice = 0 } }
}

# Logo de um app da Store (Square44x44Logo, sem fundo, no tamanho mais próximo de 48)
function Get-KLogoStore([string]$Local) {
    $man = Join-Path $Local 'AppxManifest.xml'
    if (-not (Test-Path -LiteralPath $man)) { return $null }
    try { [xml]$x = Get-Content -LiteralPath $man -Raw -Encoding UTF8 } catch { return $null }
    $rel = @($x.Package.Applications.Application | ForEach-Object { $_.VisualElements.Square44x44Logo } | Where-Object { $_ })[0]
    if (-not $rel) { $rel = $x.Package.Properties.Logo }
    if (-not $rel) { return $null }
    $base = Join-Path $Local $rel
    $dir = Split-Path $base; $nome = [IO.Path]::GetFileNameWithoutExtension($base); $ext = [IO.Path]::GetExtension($base)
    foreach ($v in '.targetsize-48_altform-unplated', '.targetsize-48_altform-lightunplated', '.targetsize-64_altform-unplated', '.targetsize-32_altform-unplated', '.targetsize-48', '.scale-200', '.scale-150', '.scale-100', '') {
        $c = Join-Path $dir "$nome$v$ext"
        if (Test-Path -LiteralPath $c) { return $c }
    }
    Get-ChildItem -LiteralPath $dir -Filter "$nome*$ext" -ErrorAction SilentlyContinue | Sort-Object Length -Descending | Select-Object -First 1 -ExpandProperty FullName
}

# Preenche .Icone (PNG em cache) de cada programa instalado
function Add-KIconesApps([object[]]$Apps) {
    $pasta = Get-KPastaIcones
    Initialize-KExtratorIcone
    foreach ($a in $Apps) {
        if (-not $a -or $a.Icone) { continue }
        try {
            if ($a.Tipo -eq 'Store') {
                if (-not $a.Local) { continue }
                $png = Join-Path $pasta "store-$(Get-KHashCurto $a.Local).png"
                if (-not (Test-Path -LiteralPath $png)) {
                    $logo = Get-KLogoStore $a.Local
                    if ($logo) { Copy-Item -LiteralPath $logo -Destination $png -ErrorAction Stop }
                }
                if (Test-Path -LiteralPath $png) { $a.Icone = $png }
                continue
            }
            foreach ($f in Get-KFontesIconeApp $a) {
                if (-not $f) { continue }
                $data = (Get-Item -LiteralPath $f.Arquivo -ErrorAction SilentlyContinue).LastWriteTimeUtc.Ticks
                $png = Join-Path $pasta "app-$(Get-KHashCurto "$($f.Arquivo)|$($f.Indice)|$data").png"
                if ((Test-Path -LiteralPath $png) -or [KBench.Icone]::Salvar($f.Arquivo, $f.Indice, $png, 48)) { $a.Icone = $png; break }
            }
        } catch {}
    }
}

# ── Ícone pelo site (pacotes do catálogo ainda não instalados) ──
function Get-KDominio([string]$Site) {
    $s = "$Site".Trim()
    if (-not $s) { return $null }
    if ($s -notmatch '://') { $s = "https://$s" }
    try { ([uri]$s).Host.ToLower() } catch { $null }
}

function Get-KArquivoIconeSite([string]$Dominio) { Join-Path (Get-KPastaIcones) "site-$($Dominio -replace '[^\w.-]', '_').png" }

# Baixa em paralelo o que ainda não está em cache. Fonte: favicon do Google (64 px); se falhar, o do DuckDuckGo.
# Domínio que não tem ícone fica marcado por 7 dias pra não tentar de novo a cada abertura.
function Save-KIconesSites([string[]]$Dominios) {
    $Dominios = @($Dominios | Where-Object { $_ } | Select-Object -Unique)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $falta = @(foreach ($d in $Dominios) {
        $png = Get-KArquivoIconeSite $d
        $sem = "$png.sem"
        if (Test-Path -LiteralPath $png) { continue }
        if ((Test-Path -LiteralPath $sem) -and (Get-Item -LiteralPath $sem).LastWriteTime -gt (Get-Date).AddDays(-7)) { continue }
        $d
    })
    foreach ($fonte in @({ param($d) "https://www.google.com/s2/favicons?domain=$d&sz=64" }, { param($d) "https://icons.duckduckgo.com/ip3/$d.ico" })) {
        if (-not $falta) { break }
        $tarefas = @(foreach ($d in $falta) {
            $wc = New-Object Net.WebClient
            $wc.Headers.Add('User-Agent', 'K-Bench')
            @{ D = $d; WC = $wc; T = $wc.DownloadDataTaskAsync((& $fonte $d)) }
        })
        try { [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($tarefas | ForEach-Object T), 20000) } catch {}
        $falta = @(foreach ($t in $tarefas) {
            $ok = $false
            if ($t.T.Status -eq 'RanToCompletion' -and $t.T.Result.Length -gt 100) {
                # .ico do DuckDuckGo vira PNG (o WPF lê os dois, mas o cache fica num formato só)
                try {
                    $ms = New-Object IO.MemoryStream (, $t.T.Result)
                    $dec = [Windows.Media.Imaging.BitmapDecoder]::Create($ms, 'PreservePixelFormat', 'OnLoad')
                    $fr = $dec.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
                    if ($fr.PixelWidth -ge 16) {
                        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
                        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($fr))
                        $fs = [IO.File]::Create((Get-KArquivoIconeSite $t.D)); $enc.Save($fs); $fs.Close()
                        $ok = $true
                    }
                } catch {}
            }
            $t.WC.Dispose()
            if (-not $ok) { $t.D }
        })
    }
    foreach ($d in $falta) { try { [IO.File]::WriteAllText("$(Get-KArquivoIconeSite $d).sem", '') } catch {} }
}

# Caminho do ícone de um pacote do catálogo (ou $null)
function Get-KIconePacote($Programa) {
    $d = Get-KDominio $Programa.Site
    if (-not $d) { return $null }
    $png = Get-KArquivoIconeSite $d
    if (Test-Path -LiteralPath $png) { $png }
}
