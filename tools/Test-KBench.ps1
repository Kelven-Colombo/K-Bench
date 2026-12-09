# ============================================================
#  Verificação rápida pra desenvolvimento (não altera o sistema):
#  sintaxe, codificação, XAML, injeção no runspace, diagnóstico e build.
#    powershell -ExecutionPolicy Bypass -File .\tools\Test-KBench.ps1
# ============================================================
param([string]$Saida = (Join-Path $env:TEMP 'kbench-teste'))

$raiz = Split-Path $PSScriptRoot
$falhas = 0
function Test-Passo($nome, [scriptblock]$teste) {
    try { $r = & $teste; Write-Host "  [OK] $nome $(if ($r) { "- $r" })" -ForegroundColor Green }
    catch { $script:falhas++; Write-Host "  [X]  $nome - $($_.Exception.Message)" -ForegroundColor Red }
}

Write-Host "`n== K-Bench: testes ==" -ForegroundColor Cyan
New-Item -ItemType Directory -Path $Saida -Force | Out-Null

$ps1 = Get-ChildItem $raiz -Recurse -Filter *.ps1 | Where-Object FullName -notmatch '\\dist\\'
Test-Passo 'Sintaxe dos .ps1' {
    foreach ($a in $ps1) {
        $e = $null
        [Management.Automation.Language.Parser]::ParseFile($a.FullName, [ref]$null, [ref]$e) | Out-Null
        if ($e) { throw "$($a.Name):$($e[0].Extent.StartLineNumber) $($e[0].Message)" }
    }
    "$($ps1.Count) arquivos"
}
Test-Passo 'UTF-8 com BOM (acentos no PS 5.1)' {
    $sem = $ps1 | Where-Object { $b = [IO.File]::ReadAllBytes($_.FullName); -not ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) }
    if ($sem) { throw "sem BOM: $($sem.Name -join ', ')" }
}

foreach ($a in Get-ChildItem (Join-Path $raiz 'src') -Recurse -Filter *.ps1 | Sort-Object FullName) { . $a.FullName }
$KB.LogDir = $Saida
$KXaml = Get-Content (Join-Path $raiz 'gui\MainWindow.xaml') -Raw -Encoding UTF8

Test-Passo 'XAML carrega' {
    Add-Type -AssemblyName PresentationFramework
    [xml]$x = $KXaml
    $j = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
    $nomes = $x.SelectNodes('//*[@Name]') | ForEach-Object { $_.GetAttribute('Name') }
    $faltando = $nomes | Where-Object { -not $j.FindName($_) }
    if ($faltando) { throw "não encontrados: $faltando" }
    "$(@($nomes).Count) controles"
}

Test-Passo 'Funções no conjunto de runspaces da GUI' {
    $KB.LogSink = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    $p = New-KPowerShell { param($N) Start-KEtapas 2 'Teste'; Step-KEtapa 'um'; Write-KProgresso 'x' '50%' 50; Get-KDiagSistema; Get-KReparos | Measure-Object | % Count; $N } @{ N = 7 } $false
    $r = $p.Invoke()
    if ($p.Streams.Error) { throw $p.Streams.Error[0] }
    $p.Dispose()
    if (-not $r -or $r[-1] -ne 7) { throw 'sem retorno' }
    $item = $null; $pct = -1
    while ($KB.LogSink.TryDequeue([ref]$item)) { if ($item.Tipo -eq 'Progresso') { $pct = $item.Pct } }
    $KB.LogSink = $null
    Stop-KTarefas; $script:KPool = $null
    if ($pct -ne 25) { throw "progresso chegou $pct% (esperado 25%)" }
    "$($r.Count) objetos, progresso 25%"
}
Test-Passo 'Progresso: etapas aninhadas e % das linhas' {
    $global:KEtapas = $null; $global:KSubPct = -1; $global:KSemProgresso = $true
    Start-KEtapas 4 'A'; Step-KEtapa 'a'; Step-KEtapa 'b'; Start-KEtapas 2 'B'; Step-KEtapa 'x'; $global:KSubPct = 50
    $g = Get-KPctGeral; Stop-KEtapas; Stop-KEtapas; $global:KSemProgresso = $false
    if ($g -ne 31.3 -and $g -ne 31.2) { throw "aninhado deu $g" }
    $l = @((Get-KPctLinha '  45%'), (Get-KPctLinha '[====  45.2% ]'), (Get-KPctLinha '12 MB / 48 MB'), (Get-KPctLinha 'nada'))
    if ($l[0] -ne 45 -or $l[1] -ne 45.2 -or $l[2] -ne 25 -or $l[3] -ne -1) { throw "linhas: $($l -join ', ')" }
    "aninhado $g%"
}
Test-Passo 'Linha do winget/choco e tabela do winget' {
    $a = @(ConvertFrom-KLinhaPacote 'winget install --id=Obsidian.Obsidian -e --source winget')
    $b = @(ConvertFrom-KLinhaPacote 'choco install vlc 7zip -y')
    $c = @(ConvertFrom-KLinhaPacote 'winget install 9NBLGGH4NNS1')
    if ($a[0].Id -ne 'Obsidian.Obsidian' -or $a[0].Fonte -ne 'winget') { throw "winget: $($a | ConvertTo-Json -Compress)" }
    if ($b.Count -ne 2 -or $b[1].Id -ne '7zip' -or $b[0].Fonte -ne 'choco') { throw "choco: $($b | ConvertTo-Json -Compress)" }
    if ($c[0].Fonte -ne 'msstore') { throw 'Store não reconhecida' }
    $t = @('Nome            ID               Versão   Disponível Origem', '-----------------------------------------------------------', 'Programa Um     Fab.Um           1.0      1.1        winget', 'Outro Programa  Fab.Outro        2.3.4    2.4        winget', '2 atualizações disponíveis.')
    $r = @(ConvertFrom-KTabelaWinget $t 'Nome', 'Id', 'Versao', 'Disponivel', 'Fonte')
    if ($r.Count -ne 2 -or $r[1].Id -ne 'Fab.Outro' -or $r[1].Disponivel -ne '2.4') { throw "tabela: $($r | ConvertTo-Json -Compress)" }
    'ok'
}
Test-Passo 'Rastros profundos: referência a pasta e foto do sistema' {
    $p = @('c:\program files\app')
    $casos = @{ '"C:\Program Files\App\app.exe" "%1"' = $true; 'C:\Program Files\App' = $true; 'C:\PROGRAM FILES\APP\x.dll,0' = $true
                '"C:\Program Files\Apple\a.exe"' = $false; 'C:\Program Files\App2\a.exe' = $false; '' = $false; '%ProgramFiles%\App\a.exe' = ($env:ProgramFiles -eq 'C:\Program Files') }
    foreach ($c in $casos.Keys) { if ((Test-KRefPastas $c $p) -ne $casos[$c]) { throw "Test-KRefPastas '$c' deveria ser $($casos[$c])" } }
    if ((Read-KValorReg (Open-KReg 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion') '' 'SystemRoot') -notmatch '\\Windows$') { throw 'leitura do registro' }
    $t = [Diagnostics.Stopwatch]::StartNew()
    $f = Get-KFotoSistema
    if ($f.Count -lt 100 -or -not $f.Contains('Serviço|EventLog')) { throw "foto com $($f.Count) itens" }
    "$($f.Count) itens na foto em $($t.ElapsedMilliseconds) ms"
}
Test-Passo 'Drivers: o mais novo pela data e pela versão' {
    $casos = @(
        , @('23/11/2026', '32.0.101.7095', '22/02/2023', '31.0.101.4146', 1)    # Intel do site x Windows Update velho
        , @('02/04/2025', '32.0.101.6733', '23/11/2026', '32.0.101.7095', -1)
        , @('01/01/2025', '1.2', '01/01/2025', '1.10', -1)                      # mesma data: decide a versão
        , @('', '2.0', '', '2.0', 0)
    )
    foreach ($c in $casos) { if ((Compare-KDriver $c[0] $c[1] $c[2] $c[3]) -ne $c[4]) { throw "Compare-KDriver $($c[0..3] -join ' ') deveria dar $($c[4])" } }
    "$($casos.Count) casos"
}

Test-Passo 'Pacotes: lê o resultado do winget search' {
    $linhas = @(
        'Nome                 ID                             Versão       Correspondência           Origem'
        '--------------------------------------------------------------------------------------------------'
        'Obsidian             Obsidian.Obsidian              1.15.1                                 winget'
        'Slogs Obsidian Drive Dimohy.SlogsObsidianDrive      0.1.1        Tag: obsidian             winget'
        'Obsidian Island      9NBDTWDQG5GH                   Unknown                                msstore'
        'Nome cortado…        Fulano.IdMuitoComprido…        1.0                                    winget'
    )
    $r = @(ConvertFrom-KBuscaWinget $linhas)
    if ($r.Count -ne 3) { throw "$($r.Count) resultados (esperava 3: o de Id cortado fica de fora)" }
    if ($r[1].Nome -ne 'Slogs Obsidian Drive' -or $r[1].Id -ne 'Dimohy.SlogsObsidianDrive' -or $r[1].Versao -ne '0.1.1' -or $r[1].Fonte -ne 'winget') { throw "linha 2 errada: $($r[1] | Out-String)" }
    if ($r[2].Fonte -ne 'msstore' -or $r[2].Versao) { throw 'Microsoft Store: versão Unknown deveria ficar vazia' }
    "$($r.Count) pacotes lidos"
}

Test-Passo 'Pacotes: o oficial vem antes das variantes' {
    $p = { param($id, $nome, $fonte = 'winget', $corr) [pscustomobject]@{ Id = $id; Nome = $nome; Fonte = $fonte; Correspondencia = $corr } }
    $casos = @(
        , @('canva', (& $p 'Canva.Canva' 'Canva'), (& $p 'Canva.Canva.CN' 'Canva'))
        , @('canva', (& $p 'Canva.Canva' 'Canva'), (& $p 'XP8K17RNMM8MTN' 'Canva' 'msstore'))
        , @('vlc', (& $p 'VideoLAN.VLC' 'VLC media player' 'winget' 'Moniker: vlc'), (& $p 'VideoLAN.VLC.Nightly' 'VLC media player (Nightly)'))
        , @('firefox', (& $p 'Mozilla.Firefox.pt-BR' 'Mozilla Firefox (pt-BR)' 'winget' 'Moniker: firefox'), (& $p 'Mozilla.Firefox.be' 'Mozilla Firefox (be)' 'winget' 'Moniker: firefox'))
        , @('spotify', (& $p 'Spotify.Spotify' 'Spotify'), (& $p 'KRTirtho.Spotube' 'Spotube' 'winget' 'Tag: spotify'))
    )
    foreach ($c in $casos) {
        $a = Get-KNotaPacote $c[0] $c[1]; $b = Get-KNotaPacote $c[0] $c[2]
        if ($a.Nota -le $b.Nota) { throw "$($c[0]): $($c[1].Id) ($($a.Nota)) deveria vir antes de $($c[2].Id) ($($b.Nota))" }
    }
    if ((Get-KNotaPacote 'canva' (& $p 'Canva.Canva.CN' 'Canva')).Avisos -notcontains 'Versão chinesa') { throw 'Canva.Canva.CN sem o aviso de versão chinesa' }
    "$($casos.Count) casos"
}

Test-Passo 'Impressoras: modelo pelo nome' {
    $casos = @{ 'EPSON L6170 Series' = 'EpsonL6171'; 'EPSON L4150 Series' = 'EpsonL4150'; 'EPSON3A1B2C (L6170 Series)' = 'EpsonL6171'
                'EPSON L3251 Series' = 'EpsonL3250'; 'EPSON L41500 Series' = $null; 'HP LaserJet 1020' = $null }
    foreach ($c in $casos.Keys) {
        $r = Get-KModeloPorNome $c
        $id = if ($r) { $r.Id } else { $null }
        if ($id -ne $casos[$c]) { throw "'$c' deu '$id', esperado '$($casos[$c])'" }
    }
    "$($casos.Count) nomes"
}

Test-Passo 'Limpeza: alvo dos comandos, apagar e inicialização órfã' {
    $casos = @{ '"C:\Riot Games\Riot Client\RiotClientServices.exe" --launch-background-mode' = 'C:\Riot Games\Riot Client\RiotClientServices.exe'
                'C:\Program Files\X Y\a.exe /min' = 'C:\Program Files\X Y\a.exe'; 'rundll32.exe "C:\nada\x.dll",Run' = 'C:\nada\x.dll'
                'ctfmon.exe' = $null; 'powershell -file C:\x.ps1' = $null }
    foreach ($c in $casos.Keys) { if ((Resolve-KAlvoComando $c) -ne $casos[$c]) { throw "Resolve-KAlvoComando '$c' deu '$(Resolve-KAlvoComando $c)'" } }
    # Apaga só o velho, mantém a pasta do alvo
    $d = Join-Path $env:TEMP 'kbench-teste\limpeza'
    Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory "$d\sub" -Force | Out-Null
    'x' | Set-Content "$d\velho.tmp"; 'x' | Set-Content "$d\sub\velho2.tmp"; 'x' | Set-Content "$d\novo.tmp"
    foreach ($f in "$d\velho.tmp", "$d\sub\velho2.tmp", "$d\sub") { (Get-Item $f).LastWriteTime = (Get-Date).AddDays(-5) }
    $r = Remove-KArquivosAlvos @(New-KAlvoLimpeza $d 2)
    if ($r.Itens -ne 2 -or -not (Test-Path "$d\novo.tmp") -or (Test-Path "$d\sub")) { throw "apagou $($r.Itens), sobrou: $((Get-ChildItem $d -Recurse).Name -join ', ')" }
    # Valor de inicialização apontando pra exe que não existe
    $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    Set-ItemProperty $run 'KBenchTesteOrfao' '"C:\NaoExiste\KBench\fantasma.exe" --tray'
    try {
        $o = @(Get-KInicializacaoOrfa | Where-Object Nome -eq 'KBenchTesteOrfao')
        if ($o.Count -ne 1) { throw 'órfão de teste não achado' }
        if ((Remove-KInicializacaoOrfa $o) -ne 1 -or (Get-ItemProperty $run -Name 'KBenchTesteOrfao' -ErrorAction SilentlyContinue)) { throw 'não removeu' }
    } finally { Remove-ItemProperty $run 'KBenchTesteOrfao' -ErrorAction SilentlyContinue }
    $t = [Diagnostics.Stopwatch]::StartNew()
    $m = @(Measure-KLimpeza -Ids 'Temporarios', 'Navegadores', 'VersoesAntigas', 'Inicializacao')
    $tot = 0; foreach ($x in $m) { $tot += $x.Bytes }
    "análise de $($m.Count) categorias em $([math]::Round($t.Elapsed.TotalSeconds, 1)) s, $(Format-KTamanho $tot)"
}

Test-Passo 'Download com progresso' {
    $d = Get-KDownload 'https://www.google.com/s2/favicons?domain=videolan.org&sz=64' (Join-Path $Saida 'teste-download.png')
    if ((Get-Item $d).Length -lt 100) { throw 'arquivo vazio' }
    "$((Get-Item $d).Length) bytes"
}

$achados = $null
Test-Passo 'Diagnóstico completo' {
    $t = Measure-Command { $script:achados = Get-KDiagnostico 6>$null }
    $info = @($script:achados | Where-Object { $_.Detalhe -like 'Não foi possível*' })
    $info | ForEach-Object { Write-Host "       falhou: $($_.Item) - $($_.Detalhe)" -ForegroundColor Yellow }
    "$(@($script:achados).Count) achados em $([math]::Round($t.TotalSeconds))s"
}
Test-Passo 'Diagnóstico de bateria/energia' {
    $b = @(Get-KDiagBateriaEnergia)
    $falhou = @($b | Where-Object { $_.Detalhe -like 'Não foi possível*' })
    if (-not $b) { throw 'sem achados' }
    "$($b.Count) achados$(if ($falhou) { ", $($falhou.Count) sem verificar" })"
}
Test-Passo 'Situação dos programas' {
    $s = @(Get-KSituacaoProgramas)
    if ($s.Count -ne @(Get-KProgramas).Count) { throw 'contagem não bate' }
    if (@($s | Where-Object { -not $_.PSObject.Properties['Oculto'] })) { throw 'falta o campo Oculto' }
    $dup = @(Get-KProgramas | Group-Object Id | Where-Object Count -gt 1)
    if ($dup) { throw "Id repetido: $($dup.Name -join ', ')" }
    "$(@($s | Where-Object Instalado).Count) instalado(s) de $($s.Count)"
}
Test-Passo 'Programas instalados (desinstalador)' {
    $a = @(Get-KAppsInstalados)
    if (-not $a) { throw 'lista vazia' }
    $perigo = @($a | Where-Object { $_.Pasta -and (Test-KPastaProtegida $_.Pasta) })
    if ($perigo) { throw "pasta protegida como pasta de programa: $($perigo[0].Pasta)" }
    "$($a.Count) programas, $(@($a | Where-Object Pasta).Count) com pasta conhecida"
}
Test-Passo 'Drivers (inventário, sem internet)' {
    $m = Get-KFabricante
    $d = @(Get-KSituacaoDrivers -Todos)
    if (-not $d) { throw 'nenhum dispositivo lido' }
    if ((Get-KVersaoNvidia '32.0.16.2124') -ne '621.24') { throw 'conversão de versão NVIDIA errada' }
    "$($m.Marca) $($m.Modelo)  ·  $($d.Count) dispositivos, $(@($d | Where-Object { -not $_.Oculto }).Count) visíveis, $(@($d | Where-Object Problema).Count) com problema"
}
Test-Passo 'Perfis padrão' {
    $ids = @(Get-KTweaks | ForEach-Object Id) + @(Get-KProgramas | ForEach-Object Id)
    $mods = @(Get-KModelosImpressora | ForEach-Object Id)
    foreach ($p in Get-KPerfisPadrao) {
        $x = @(@($p.Tweaks) + @($p.Programas) | Where-Object { $_ -notin $ids }) + @($p.Impressoras.Drivers | Where-Object { $_ -notin $mods })
        if ($x) { throw "perfil $($p.Id) com Id inexistente: $($x -join ', ')" }
        $j = ConvertFrom-KPerfilJson (ConvertTo-KPerfilJson $p)
        if (@($j.Tweaks).Count -ne @($p.Tweaks).Count -or @($j.Programas).Count -ne @($p.Programas).Count) { throw "JSON de $($p.Id) não volta igual" }
    }
    ((Get-KPerfisPadrao | ForEach-Object { "$($_.Nome): $(Get-KResumoPerfil $_)" }) -join ' | ')
}
Test-Passo 'Situação das correções de energia' {
    $s = @(Get-KSituacaoCorrecoes)
    if ($s.Count -ne @(Get-KCorrecoesEnergia).Count) { throw 'contagem não bate' }
    "$(@($s | Where-Object Recomendada).Count) recomendada(s) de $($s.Count)"
}
Test-Passo 'Relatório HTML' { Export-KRelatorioHtml -Achados $achados -Caminho (Join-Path $Saida 'diagnostico.html') 6>$null }
Test-Passo 'Build' { & (Join-Path $raiz 'build.ps1') -Saida (Join-Path $Saida 'kbench.ps1') 6>$null; 'dist gerado' }

if ($falhas) { Write-Host "`n$falhas falha(s)" -ForegroundColor Red; exit 1 }
Write-Host "`nTudo OK. Saída em $Saida" -ForegroundColor Green
