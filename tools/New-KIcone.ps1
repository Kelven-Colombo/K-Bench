# ============================================================
#  Gera launcher\kbench.ico a partir do logo vetorial do
#  gui\MainWindow.xaml (recurso "Logo"). Rode depois de mexer no desenho:
#    powershell -STA -ExecutionPolicy Bypass -File .\tools\New-KIcone.ps1
# ============================================================
param([string]$Saida = (Join-Path (Split-Path $PSScriptRoot) 'launcher\kbench.ico'))

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$raiz = Split-Path $PSScriptRoot
[xml]$xml = Get-Content (Join-Path $raiz 'gui\MainWindow.xaml') -Raw -Encoding UTF8
$janela = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xml))
$logo = $janela.FindResource('Logo')

$tamanhos = 16, 20, 24, 32, 40, 48, 64, 128, 256
$pngs = foreach ($t in $tamanhos) {
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen(); $dc.DrawImage($logo, [Windows.Rect]::new(0, 0, $t, $t)); $dc.Close()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap $t, $t, 96, 96, 'Pbgra32'
    $rtb.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $ms = New-Object IO.MemoryStream; $enc.Save($ms)
    , $ms.ToArray()
}

# .ico com as imagens em PNG (Windows Vista+)
$ms = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $ms
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$tamanhos.Count)
$off = 6 + 16 * $tamanhos.Count
for ($i = 0; $i -lt $tamanhos.Count; $i++) {
    $t = $tamanhos[$i] % 256
    $w.Write([byte]$t); $w.Write([byte]$t); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$off)
    $off += $pngs[$i].Length
}
foreach ($p in $pngs) { $w.Write($p) }
$w.Flush()
[IO.File]::WriteAllBytes($Saida, $ms.ToArray())
"OK: $Saida ($([math]::Round($ms.Length / 1KB)) KB)"
