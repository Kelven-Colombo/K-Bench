# ============================================================
#  Verificação rápida pra desenvolvimento (não altera o sistema):
#  sintaxe, codificação, XAML, injeção no runspace, diagnóstico e build.
#    powershell -ExecutionPolicy Bypass -File .\tools\Test-KBench.ps1
#  Os testes são divididos em grupos que rodam ao mesmo tempo, cada um num processo, e no fim confere que
#  todos os passos rodaram. Um grupo só: -Grupo Rastros (útil enquanto mexe numa parte).
# ============================================================
param([string]$Saida = (Join-Path $env:TEMP 'kbench-teste'), [ValidateSet('', 'Base', 'Gui', 'Tweaks', 'Rastros', 'Limpeza', 'Diagnostico', 'Energia', 'Programas', 'Build')][string]$Grupo = '')

$raiz = Split-Path $PSScriptRoot
$falhas = 0; $rodados = 0

# Sem -Grupo: abre um processo por grupo, mostra a saída de cada um e soma
if (-not $Grupo) {
    Write-Host "`n== K-Bench: testes ==" -ForegroundColor Cyan
    New-Item -ItemType Directory -Path $Saida -Force | Out-Null
    $relogio = [Diagnostics.Stopwatch]::StartNew()
    $ast = [Management.Automation.Language.Parser]::ParseFile($PSCommandPath, [ref]$null, [ref]$null)
    $esperados = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Test-Passo' }, $true)).Count
    $procs = foreach ($g in 'Diagnostico', 'Gui', 'Rastros', 'Limpeza', 'Energia', 'Programas', 'Tweaks', 'Build', 'Base') {
        $arq = Join-Path $Saida "grupo-$g.txt"
        $psi = New-Object Diagnostics.ProcessStartInfo 'powershell.exe', "-NoProfile -ExecutionPolicy Bypass -Command `"[Console]::OutputEncoding = [Text.Encoding]::UTF8; & '$PSCommandPath' -Saida '$Saida' -Grupo $g; exit `$LASTEXITCODE`""
        $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.StandardOutputEncoding = [Text.Encoding]::UTF8; $psi.CreateNoWindow = $true
        $pr = [Diagnostics.Process]::Start($psi)
        @{ Grupo = $g; P = $pr; Texto = $pr.StandardOutput.ReadToEndAsync() }
    }
    foreach ($x in $procs) {
        if (-not $x.P.WaitForExit(600000)) { try { $x.P.Kill() } catch {}; $falhas++; Write-Host "  [X]  $($x.Grupo): passou de 10 min" -ForegroundColor Red }
        Write-Host "`n $($x.Grupo)" -ForegroundColor Cyan
        $ok = 0; $ruim = 0
        foreach ($l in $x.Texto.Result -split "`r?`n" | Where-Object { $_.Trim() }) {
            if ($l -match '^\s*\[OK\]') { $ok++; $cor = 'Green' } elseif ($l -match '^\s*\[X\]') { $ruim++; $cor = 'Red' } else { $cor = 'Gray' }
            Write-Host $l -ForegroundColor $cor
        }
        $rodados += $ok + $ruim; $falhas += $ruim
        if (-not $ruim -and $x.P.ExitCode) { $falhas++; Write-Host "  [X]  o grupo terminou com código $($x.P.ExitCode)" -ForegroundColor Red }
    }
    if ($rodados -ne $esperados) { $falhas++; Write-Host "`n  [X]  rodaram $rodados passos de $esperados" -ForegroundColor Red }
    if ($falhas) { Write-Host "`n$falhas falha(s)" -ForegroundColor Red; exit 1 }
    Write-Host "`nTudo OK: $rodados passos em $([math]::Round($relogio.Elapsed.TotalSeconds)) s. Saída em $Saida" -ForegroundColor Green
    exit 0
}

# O grupo vem antes do passo (Use-Grupo); passo de outro grupo não roda neste processo
$grupoAtual = 'Base'
function Use-Grupo([string]$Nome) { $script:grupoAtual = $Nome }
function Test-Passo($nome, [scriptblock]$teste) {
    if ($script:grupoAtual -ne $Grupo) { return }
    try { $r = & $teste; Write-Host "  [OK] $nome $(if ($r) { "- $r" })" -ForegroundColor Green }
    catch { $script:falhas++; Write-Host "  [X]  $nome - $($_.Exception.Message)" -ForegroundColor Red }
}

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
    $ctl = $ps1 | Where-Object { [IO.File]::ReadAllText($_.FullName) -match '[\x00-\x08\x0B\x0C\x0E-\x1F]' }
    if ($ctl) { throw "caractere de controle perdido no meio do código: $($ctl.Name -join ', ')" }
}

foreach ($a in Get-ChildItem (Join-Path $raiz 'src') -Recurse -Filter *.ps1 | Sort-Object FullName) { . $a.FullName }
$KB.LogDir = $Saida
$KXaml = Get-Content (Join-Path $raiz 'gui\MainWindow.xaml') -Raw -Encoding UTF8

Use-Grupo 'Gui'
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
Use-Grupo 'Base'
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
Use-Grupo 'Rastros'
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
Use-Grupo 'Base'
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

Use-Grupo 'Limpeza'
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

Use-Grupo 'Base'
Test-Passo 'Download com progresso' {
    $d = Get-KDownload 'https://www.google.com/s2/favicons?domain=videolan.org&sz=64' (Join-Path $Saida 'teste-download.png')
    if ((Get-Item $d).Length -lt 100) { throw 'arquivo vazio' }
    "$((Get-Item $d).Length) bytes"
}

Use-Grupo 'Diagnostico'
$achados = $null
Test-Passo 'Discos: código e texto do Windows dão no mesmo' {
    $casos = @('Saude', 0, 'Healthy'), @('Saude', 'Healthy', 'Healthy'), @('Saude', 2, 'Unhealthy'), @('Midia', 3, 'HDD'), @('Midia', 'SSD', 'SSD'), @('Barramento', 17, 'NVMe'), @('Unidade', 3, 'Fixed'), @('Unidade', 'Fixed', 'Fixed')
    foreach ($c in $casos) { $r = ConvertTo-KTextoDisco $c[0] $c[1]; if ($r -ne $c[2]) { throw "$($c[0]) $($c[1]): $r (esperado $($c[2]))" } }
    "$($casos.Count) casos"
}
Test-Passo 'Diagnóstico completo' {
    $t = Measure-Command { $script:achados = Get-KDiagnostico 6>$null }
    $info = @($script:achados | Where-Object { $_.Detalhe -like 'Não foi possível*' })
    $info | ForEach-Object { Write-Host "       falhou: $($_.Item) - $($_.Detalhe)" -ForegroundColor Yellow }
    "$(@($script:achados).Count) achados em $([math]::Round($t.TotalSeconds))s"
}
Test-Passo 'Soluções: todo problema tem o que fazer' {
    # Todo achado que o código pode dar como problema precisa ter Id, e todo Id precisa de solução
    $fonte = Get-Content (Join-Path $raiz 'src\Diagnostico\Diagnostico.ps1') -Raw -Encoding UTF8
    $ids = @([regex]::Matches($fonte, '-Id (\w+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
    $acoes = @()
    foreach ($id in $ids) {
        foreach ($st in 'Critico', 'Atencao') {
            $a = New-KAchado 'X' $id $st 'd' 'r' -Id $id -Dados $(if ($id -eq 'Espaco') { 'C' } else { 'abc' })
            $sol = @(Get-KSolucoes $a)
            if (-not $sol) { throw "$id ($st) sem solução" }
            $acoes += $sol
        }
        $ok = @(Get-KSolucoes (New-KAchado 'X' $id OK 'd' -Id $id))
        if ($ok -and $id -notin 'SemSmart', 'AppsTravando') { throw "$id está bem e mesmo assim oferece $($ok.Acao -join ', ')" }
    }
    foreach ($a in $script:achados | Where-Object { $_.Status -in 'Critico', 'Atencao' }) { if (-not $a.Solucoes -or -not $a.Etapa) { throw "neste PC: $($a.Item) sem solução" } }
    # Toda ação oferecida existe em quem executa
    $motor = "$((Get-Command Invoke-KSolucao).Definition)"; $tela = "$((Get-Command Invoke-KSolucaoGui).Definition)"
    foreach ($s in $acoes | Where-Object Tipo -ne 'Peca') {
        if ($(if ($s.Tipo -eq 'Resolver') { $motor } else { $tela }) -notmatch "'$($s.Acao)'\s*\{") { throw "ninguém executa $($s.Acao)" }
    }
    if ((Get-KFiltroMarcas 'McAfee VirusScan', 'Norton Security', 'Norton 360') -ne 'McAfee | Norton') { throw 'filtro de marcas' }
    if (-not @(Invoke-KVerificacao 'Tempo ligado')[0].Etapa) { throw 'conferir uma verificação só não funcionou' }
    "$($ids.Count) tipos de problema, $(@($acoes.Acao | Select-Object -Unique).Count) ações"
}
Test-Passo 'Soluções: plano de energia e teste de memória (comandos de mentira)' {
    $raizAntes = $KB.Raiz; $KB.Raiz = Join-Path $Saida "solucoes-$PID"; $eco = 'a1841308-3541-4fab-bc81-f71556f20b4a'
    $script:planoFalso = $eco; $script:pediu = ''; $nativo = (Get-Command Invoke-KNativo).ScriptBlock
    function script:powercfg.exe { if ($args[0] -eq '/setactive') { $script:planoFalso = $args[1] } else { "GUID: $($script:planoFalso)  (X)" } }
    function script:Invoke-KNativo { $script:pediu = ($args | ForEach-Object { $_ }) -join ' '; [pscustomobject]@{ Codigo = 0 } }
    try {
        if ((Get-KDiagEnergia).Status -ne 'Atencao') { throw 'economia não virou aviso' }
        if (-not (Invoke-KSolucao 'PlanoEquilibrado' 6>$null).Feito -or $script:planoFalso -ne (Get-KPlanoEquilibrado)) { throw 'não trocou' }
        $volta = @(Get-KSolucoes (Get-KDiagEnergia)); if ("$($volta.Acao)" -ne 'PlanoAnterior') { throw "depois da troca ofereceu: $($volta.Acao)" }
        if (-not (Invoke-KSolucao 'PlanoAnterior' 6>$null).Feito -or $script:planoFalso -ne $eco) { throw 'não voltou ao anterior' }
        if (Get-KPlanoAnterior (Get-KPlanoEquilibrado)) { throw 'sobrou plano guardado' }
        $m = Invoke-KSolucao 'TesteMemoria' 6>$null
        if (-not $m.Feito -or $script:pediu -notmatch 'memdiag' -or $m.Solucoes.Acao -notcontains 'CancelarMemoria') { throw 'teste de memória' }
        if (-not (Invoke-KSolucao 'CancelarMemoria' 6>$null).Feito -or $script:pediu -notmatch 'deletevalue') { throw 'cancelar o teste de memória' }
    } finally { Remove-Item 'function:powercfg.exe'; Set-Item function:script:Invoke-KNativo $nativo; $KB.Raiz = $raizAntes }
    'trocou, voltou, agendou e cancelou'
}
Test-Passo 'Inicialização: desligar e religar (chave de teste)' {
    $b = "HKEY_CURRENT_USER\Software\K-Bench-Teste-$PID"; $pasta = Join-Path $Saida "inicio-$PID"
    New-Item -ItemType Directory $pasta -Force | Out-Null; Set-Content (Join-Path $pasta 'Atalho.lnk') 'x'
    try {
        [Microsoft.Win32.Registry]::SetValue("$b\Run", 'Programa', 'C:\x\p.exe')
        [Microsoft.Win32.Registry]::SetValue("$b\Run", 'Outro', 'C:\x\o.exe')
        $f = @(@{ Run = "$b\Run"; Aprov = "$b\Aprov"; Todos = $false }, @{ Pasta = $pasta; Aprov = "$b\AprovPasta"; Todos = $true })
        $ler = { @(Get-KItensInicializacao $f | Where-Object Ligado | ForEach-Object Nome | Sort-Object) -join ',' }
        if ((& $ler) -ne 'Atalho,Outro,Programa') { throw "no início: $(& $ler)" }
        foreach ($i in Get-KItensInicializacao $f | Where-Object Nome -in 'Programa', 'Atalho') { if (-not (Set-KItemInicializacao $i $false 6>$null)) { throw 'não gravou' } }
        if ((& $ler) -ne 'Outro') { throw "desligados: $(& $ler)" }
        foreach ($i in Get-KItensInicializacao $f) { Set-KItemInicializacao $i $true 6>$null | Out-Null }
        if ((& $ler) -ne 'Atalho,Outro,Programa') { throw "religados: $(& $ler)" }
    } finally { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree("Software\K-Bench-Teste-$PID", $false); Remove-Item (Join-Path $pasta 'Atalho.lnk'), $pasta -ErrorAction SilentlyContinue }
    'registro e pasta Inicializar'
}
Test-Passo 'Relatório HTML' { Export-KRelatorioHtml -Achados $achados -Caminho (Join-Path $Saida 'diagnostico.html') 6>$null }
Use-Grupo 'Energia'
Test-Passo 'Diagnóstico de bateria/energia' {
    $b = @(Get-KDiagBateriaEnergia)
    $falhou = @($b | Where-Object { $_.Detalhe -like 'Não foi possível*' })
    if (-not $b) { throw 'sem achados' }
    "$($b.Count) achados$(if ($falhou) { ", $($falhou.Count) sem verificar" })"
}
Use-Grupo 'Programas'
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
Use-Grupo 'Base'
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
Use-Grupo 'Energia'
Test-Passo 'Sobreposição da NVIDIA: liga e desliga (chave de teste)' {
    $k = 'HKCU:\Software\K-Bench-Teste-Overlay'
    try {
        if (Test-KOverlayNvidiaLigada $k) { throw 'sem a chave devia contar como desligada' }
        Set-KOverlayNvidia $true $k;  if (-not (Test-KOverlayNvidiaLigada $k)) { throw 'não ligou' }
        Set-KOverlayNvidia $false $k; if (Test-KOverlayNvidiaLigada $k) { throw 'não desligou' }
        $v = Get-KValorReg $k 'IsShadowPlayEnabled'
        if ($v.Tipo -ne 'Binary' -or @($v.Valor).Count -ne 4) { throw "formato errado: $($v.Tipo), $(@($v.Valor).Count) bytes" }
    } finally { Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction SilentlyContinue }
    'formato igual ao do NVIDIA App'
}
Test-Passo 'Ajuste automático da NVIDIA: lê o estado do registro dela' {
    $arq = Join-Path $Saida 'nvtopps-teste.log'
    $linha = '[10:00:00.000 2026/12/20]INFO: [Scanner::OcPersistor::applyCurves]: Applying curve successful, gpuIndex: 0, applied: '
    if (Test-KOverclockNvidia (Join-Path $Saida 'nao-existe.log')) { throw 'sem o arquivo devia ser desligado' }
    foreach ($c in @{ L = '1', '0'; E = $false }, @{ L = '0', '1'; E = $true }, @{ L = @(); E = $false }) {
        [IO.File]::WriteAllLines($arq, [string[]]@('[10:00:00.000 2026/12/20]INFO: outra coisa'; $c.L | ForEach-Object { "$linha$_" }))
        if ((Test-KOverclockNvidia $arq) -ne $c.E) { throw "errou com: $($c.L -join ', ')" }
    }
    'ligado, desligado e sem registro'
}
Test-Passo 'Situação das correções de energia' {
    $s = @(Get-KSituacaoCorrecoes)
    if ($s.Count -ne @(Get-KCorrecoesEnergia).Count) { throw 'contagem não bate' }
    "$(@($s | Where-Object Recomendada).Count) recomendada(s) de $($s.Count)"
}
Test-Passo 'Consumo: tela ligada, fase sem uso e monitor que já saiu' {
    $m = [pscustomobject]@{ Id = 'Navegacao'; W = 6.1; Limite = 12; Minutos = 2; Brilho = 40; Top = @(); GpuAcordadaPct = 0; SemUso = $true }
    $a = Get-KVereditoConsumo $m; if ($a.Status -ne 'Info' -or $a.Detalhe -notlike 'Não valeu*') { throw 'fase sem uso contou como resultado' }
    $m.SemUso = $false; if ((Get-KVereditoConsumo $m).Status -ne 'OK') { throw 'fase com uso deixou de contar' }
    if ((Get-KSegundosParado) -lt 0) { throw 'tempo sem uso' }
    # Leituras reais de 25/12 (congelada) e de 19/12 (normal)
    if (-not (Test-KTaxaCongelada (@(31.67) * 2 + @(9.8) * 2 + @(9.35) * 5 + @(25.38) + @(19.42) * 10)) -or (Test-KTaxaCongelada @(7.44, 15.13, 4.96, 6.29, 5.77, 5.59, 5.04, 6.01, 6.19))) { throw 'taxa congelada' }
    $p = [pscustomobject]@{ Id = 'Parado'; W = 11.2; Limite = 7; Minutos = 2; Brilho = 40; Top = @('WmiPrvSE 1,7%'); GpuAcordadaPct = 0; CpuW = 4.7; SemUso = $false }
    $a = Get-KVereditoConsumo $p; if ($a.Detalhe -notmatch 'resto 6[.,]5 W' -or $a.Recomendacao -notmatch 'USB') { throw "veredito parado: $($a.Detalhe) $($a.Recomendacao)" }
    Set-KTelaLigada $true; Set-KTelaLigada $false
    $v = Get-KVereditoMedidor @([pscustomobject]@{ EnergiaMWh = 1519; QuedaCargaMWh = 1278; CargaPct = 59 }); if ($v.Detalhe -match 'mais\)' -or $v.Status -ne 'OK') { throw "medidor: $($v.Detalhe)" }
    $v = Get-KVereditoMedidor @([pscustomobject]@{ EnergiaMWh = 500; QuedaCargaMWh = 1500; CargaPct = 59 }); if ($v.Status -ne 'Critico' -or $v.Detalhe -notmatch 'mais\)') { throw 'medidor ruim' }
    try {
        # Monitor presente, mas na placa integrada; a dedicada ainda informa a resolução antiga
        $script:paiT = 'PCI\INTEL'
        function script:Get-PnpDevice { [pscustomobject]@{ InstanceId = 'DISPLAY\X' } }
        function script:Get-PnpDeviceProperty { [pscustomobject]@{ Data = $script:paiT } }
        function script:Get-CimInstance { [pscustomobject]@{ Name = 'RTX'; CurrentHorizontalResolution = 3840 } }
        $g = [pscustomobject]@{ Nome = 'RTX'; Id = 'PCI\NVIDIA' }
        if ((Test-KMonitorNaDedicada $g.Id) -or -not (Test-KTelaFantasma $g)) { throw 'monitor que já saiu contou como ligado' }
        $script:paiT = 'PCI\NVIDIA'; if (-not (Test-KMonitorNaDedicada $g.Id) -or (Test-KTelaFantasma $g)) { throw 'não viu o monitor ligado' }
    } finally { Remove-Item function:Get-PnpDevice, function:Get-PnpDeviceProperty, function:Get-CimInstance }
    'ok'
}
Test-Passo 'Potência Acer: perfis, ventoinhas e troca com o carregador (BIOS de mentira)' {
    # Nenhuma chamada chega na BIOS nem no Agendador
    $reais = @{}; foreach ($n in 'Test-KAcerPotencia', 'Register-KTrocaPotencia', 'Unregister-KTrocaPotencia', 'Test-KTrocaPotencia') { $reais[$n] = (Get-Item "function:$n").ScriptBlock }
    $script:bios = @{ Perfil = [uint64]1; Vent = [uint64]0x410009; Ac = $true; Recusa = @(); Gravou = 0 }; $script:tarefaT = $false; $script:KAcerGaming = $null
    function script:Test-KAcerPotencia { $true }
    function script:Register-KTrocaPotencia { $script:tarefaT = $true }
    function script:Unregister-KTrocaPotencia { $script:tarefaT = $false }
    function script:Test-KTrocaPotencia { $script:tarefaT }
    function script:Get-CimInstance { param($Namespace, $ClassName, $ErrorAction) if ($ClassName -eq 'BatteryStatus') { [pscustomobject]@{ PowerOnline = $script:bios.Ac } } else { [pscustomobject]@{ Classe = $ClassName } } }
    function script:Invoke-CimMethod {
        param($InputObject, $MethodName, $Arguments, $ErrorAction)
        $v = $Arguments.gmInput; $b = $script:bios
        if ($MethodName -like 'Set*') { if ($v -isnot [uint64]) { throw 'tipo errado' }; $b.Gravou++ } elseif ($v -isnot [uint32]) { throw 'tipo errado' }
        $r = switch ($MethodName) {
            'GetGamingMiscSetting' { if ($v -ne 0x0B) { 1 } else { $b.Perfil -shl 8 } }
            'SetGamingMiscSetting' { $p = ($v -shr 8) -band 0xFF; if (($v -band 0xFF) -ne 0x0B -or $b.Recusa -contains $p) { 1 } else { $b.Perfil = $p; 0 } }
            'SetGamingFanBehavior' { $b.Vent = $v; 0 }
            'GetGamingFanBehavior' { if ($v -eq 1) { (($b.Vent -shr 16) -band 3) -shl 8 } else { (($b.Vent -shr 22) -band 3) -shl 14 } }
            'GetGamingSysInfo'     { switch ($v -shr 8) { 1 { 61 -shl 8 } 10 { 50 -shl 8 } 2 { 2480 -shl 8 } 6 { 2210 -shl 8 } } }
        }
        [pscustomobject]@{ gmOutput = [uint64]$r }
    }
    try {
        $s = Get-KPotenciaAcer
        if ($s.Perfil -ne 'Equilibrado' -or $s.Ventoinhas -ne 'Auto' -or $s.TempCpu -ne 61 -or $s.TempGpu -ne 50 -or $s.RpmCpu -ne 2480 -or $s.RpmGpu -ne 2210) { throw "leitura: $s" }
        foreach ($p in Get-KPerfisAcer) { if (-not (Set-KPerfilAcer $p.Id 6>$null) -or $script:bios.Perfil -ne $p.Valor) { throw "perfil $($p.Id)" } }
        if (-not (Set-KVentoinhasAcer Max 6>$null) -or $script:bios.Vent -ne 0x820009) { throw 'ventoinhas no máximo' }
        # Troca: tomada = Desempenho; bateria = Econômico e ventoinhas automáticas; recusou o Econômico = Equilibrado
        $script:bios.Perfil = [uint64]0
        if ((Enable-KTrocaPotencia 6>$null) -ne 'Silencioso' -or $script:bios.Perfil -ne 4 -or -not $script:tarefaT) { throw 'troca na tomada' }
        $cmd = [scriptblock]::Create((Get-KComandoPotenciaAcer))
        $script:bios.Ac = $false; & $cmd; if ($script:bios.Perfil -ne 6 -or $script:bios.Vent -ne 0x410009) { throw 'troca na bateria' }
        $script:bios.Recusa = @(6); $script:bios.Perfil = [uint64]4; & $cmd; if ($script:bios.Perfil -ne 1) { throw 'plano B na bateria' }
        if (Set-KPerfilAcer Eco 6>$null) { throw 'não percebeu a recusa da BIOS' }
        # Perfil desconhecido: não grava nada
        $script:bios.Perfil = [uint64]9; $n = $script:bios.Gravou
        if ((Set-KPerfilAcer Turbo 6>$null) -or (Set-KVentoinhasAcer Max 6>$null) -or $script:bios.Gravou -ne $n) { throw 'gravou sem conhecer o perfil' }
    } finally {
        Remove-Item function:Get-CimInstance, function:Invoke-CimMethod; $script:KAcerGaming = $null
        foreach ($n in $reais.Keys) { Set-Item "function:script:$n" $reais[$n] }
    }
    # A tarefa: XML bem formado, comando intacto e aceito pelo Agendador (só validação, não registra)
    $x = Get-KXmlPotenciaAcer; $arg = ([xml]$x).Task.Actions.Exec.Arguments
    if ($arg -notlike "*$([Management.Automation.WildcardPattern]::Escape((Get-KComandoPotenciaAcer)))*" -or (Get-KComandoPotenciaAcer).Contains('"')) { throw 'comando da tarefa' }
    $ag = New-Object -ComObject Schedule.Service; $ag.Connect(); [void]$ag.GetFolder('\').RegisterTask('K-Bench teste', $x, 1, $null, $null, 5)
    foreach ($m in 'Nitro ANV15-51', 'Predator PHN16-72') { if ($m -notmatch (Get-KModelosAcerPotencia)) { throw $m } }
    foreach ($m in 'Aspire A515-54', 'Nitro ANV15-52', 'Nitro ANV15-510') { if ($m -match (Get-KModelosAcerPotencia)) { throw "$m não é da lista" } }
    # No segundo plano da tela só existem as funções: a trava de modelo e o nome da tarefa têm que valer lá também
    $ps = New-KPowerShell { [pscustomobject]@{ Aceita = 'Aspire A515-54' -match (Get-KModelosAcerPotencia); Trava = Test-KAcerPotencia; Nome = Get-KNomeTarefaPotencia; Xml = Get-KXmlPotenciaAcer } } @{} $true
    $h = $ps.BeginInvoke(); if (-not $h.AsyncWaitHandle.WaitOne(20000)) { throw 'segundo plano não respondeu' }
    $f = @($ps.EndInvoke($h))[-1]; $ps.Dispose()
    if ($f.Aceita -or $f.Trava -ne (Test-KAcerPotencia) -or -not $f.Nome -or $f.Xml -ne $x) { throw 'no segundo plano a trava ou a tarefa mudam' }
    'cinco perfis, duas fontes, recusa, desconhecido e segundo plano'
}
Test-Passo 'Cenários de energia: aplica nos dois e desfaz (plano de mentira)' {
    # Tudo na memória: nem o plano nem o estado de verdade são tocados
    $reais = @{}; foreach ($n in 'Get-KPowerSetting', 'Set-KPowerSetting', 'Get-KOverlayEnergia', 'Set-KOverlayEnergia', 'Get-KEstadoEnergia', 'Save-KEstadoEnergia', 'Get-KCorrecoesIgnoradas') { $reais[$n] = (Get-Item "function:$n").ScriptBlock }
    $script:planoT = @{}; $script:estadoT = @{}; $script:modoT = @{ AC = ''; DC = '' }; $script:travado = ''
    function script:Get-KPowerSetting { param($Sub, $Set, $Esquema) if ($Set -eq 'INTEL') { return }; $k = "$Esquema|$Set"; if (-not $script:planoT[$k]) { $script:planoT[$k] = @{ AC = 33; DC = 1 } }; [pscustomobject]$script:planoT[$k] }
    function script:Set-KPowerSetting { param($Sub, $Set, $AC, $DC, $Esquema) if ($Set -eq $script:travado) { return }; $k = "$Esquema|$Set"; if ($null -ne $AC) { $script:planoT[$k].AC = $AC }; if ($null -ne $DC) { $script:planoT[$k].DC = $DC } }
    function script:Get-KOverlayEnergia { [pscustomobject]$script:modoT }
    function script:Set-KOverlayEnergia($Fonte, $Guid) { $script:modoT[$Fonte] = $Guid }
    function script:Get-KEstadoEnergia { $h = @{}; if ($script:estadoT.Count) { ($script:estadoT | ConvertTo-Json -Depth 6 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value } }; $h }
    function script:Save-KEstadoEnergia($Estado) { $script:estadoT = $Estado }
    function script:Get-KCorrecoesIgnoradas { }
    try {
        $max = Get-KGuidDesempenho
        $ids = 'TomadaModo', 'TomadaCpu', 'TomadaPlaca', 'ModoEficiencia', 'VideoWifi', 'Epp', 'Turbo', 'TomadaUsb', 'UsbBateria'
        foreach ($c in Get-KCorrecoesEnergia | Where-Object { $_.Id -in $ids }) { [void](Test-KCorrecaoNecessaria $c) }   # preenche o plano com os valores de partida
        $foto = { ($script:planoT.Keys | Sort-Object | ForEach-Object { "$_=$($script:planoT[$_].AC)/$($script:planoT[$_].DC)" }) -join ';' }
        $antes = & $foto
        foreach ($i in $ids) { Invoke-KCorrecaoEnergia $i 6>$null }
        if ($script:planoT["$max|PERFEPP"].AC -ne 0 -or $script:planoT['|PERFEPP'].AC -ne 0) { throw 'EPP da tomada precisa ir no plano e no modo de energia' }
        if ($script:planoT['|PERFEPP'].DC -ne 70 -or $script:planoT['|PERFBOOSTMODE'].DC -ne 0 -or $script:planoT['|PERFBOOSTMODE'].AC -ne 2) { throw 'um cenário mexeu no outro' }
        if ($script:planoT['|ASPM'].DC -ne 1 -or $script:planoT['|ASPM'].AC -ne 0) { throw 'PCIe: a tomada mexeu na bateria' }
        foreach ($e in @('USBSUSPEND', 0, 1), @('USB3LINK', 0, 3), @('DISKIDLE', 0, 1)) { $v = $script:planoT["|$($e[0])"]; if ($v.AC -ne $e[1] -or $v.DC -ne $e[2]) { throw "$($e[0]): tomada $($v.AC), bateria $($v.DC)" } }
        if ($script:modoT.AC -ne $max -or $script:modoT.DC -ne (Get-KGuidEficiencia)) { throw 'modo de energia' }
        foreach ($c in Get-KCorrecoesEnergia | Where-Object { $_.Id -in $ids }) { if (Test-KCorrecaoNecessaria $c) { throw "$($c.Id): ainda aparece como necessária" } }
        foreach ($i in $ids) { Undo-KCorrecaoEnergia $i 6>$null }
        if ((& $foto) -ne $antes -or $script:modoT.AC -or $script:modoT.DC -or $script:estadoT.Count) { throw 'o desfazer não voltou tudo' }
        $script:travado = 'ASPM'; Invoke-KCorrecaoEnergia 'TomadaPlaca' 6>$null
        if (-not (Test-KCorrecaoNecessaria (Get-KCorrecoesEnergia | Where-Object Id -eq 'TomadaPlaca'))) { throw 'não percebeu o ajuste que não pegou' }
        # Suspender, hibernar e tampa: nunca recomendadas, nem quando a pessoa desliga depois de ter ligado aqui
        $script:travado = ''; [void](Test-KCorrecaoNecessaria (Get-KCorrecoesEnergia | Where-Object Id -eq 'Suspender'))
        $script:planoT['|STANDBYIDLE'].DC = 0; Invoke-KCorrecaoEnergia 'Suspender' 6>$null
        if ($script:planoT['|STANDBYIDLE'].DC -ne 900) { throw 'ligar a preferência não funcionou' }
        $script:planoT['|STANDBYIDLE'].DC = 7200
        foreach ($i in 'Suspender', 'Hibernar', 'Tampa') {
            $x = Get-KSituacaoCorrecoes | Where-Object Id -eq $i
            if ($x.Recomendada -or $x.Cenario -ne 'Preferencia' -or $x.Situacao -in 'Recomendada', 'Não pegou') { throw "$i continua recomendada ($($x.Situacao))" }
        }
        $x = Get-KSituacaoCorrecoes | Where-Object Id -eq 'Suspender'
        if ($x.Situacao -ne 'Opcional' -or $x.Aplicada) { throw 'o interruptor seria religado sozinho' }
        Invoke-KCorrecaoEnergia 'Suspender' 6>$null; Undo-KCorrecaoEnergia 'Suspender' 6>$null
        if ($script:planoT['|STANDBYIDLE'].DC -ne 7200) { throw 'desfazer não voltou pra escolha da pessoa' }
    } finally { foreach ($n in $reais.Keys) { Set-Item "function:script:$n" $reais[$n] } }
    if ((Select-KExeEnergia 'O processo C:\Users\Zé\Downloads\Outro App.exe (ID do processo:16632) redefiniu o esquema') -ne 'C:\Users\Zé\Downloads\Outro App.exe') { throw 'não leu o programa que mudou a energia' }
    if (Select-KExeEnergia "The process $env:SystemRoot\System32\powercfg.exe (process ID:1) reset policy") { throw 'o próprio Windows não conta' }
    'ida e volta em 9 correções'
}
Use-Grupo 'Build'
Test-Passo 'Build' { & (Join-Path $raiz 'build.ps1') -Saida (Join-Path $Saida 'kbench.ps1') 6>$null; 'dist gerado' }

Use-Grupo 'Base'
Test-Passo 'Funções sem nome repetido entre arquivos' {
    $nomes = foreach ($a in $ps1 | Where-Object FullName -match '\\src\\') {
        $ast = [Management.Automation.Language.Parser]::ParseFile($a.FullName, [ref]$null, [ref]$null)
        foreach ($f in $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $false)) { $f.Name }
    }
    $dup = @($nomes | Group-Object | Where-Object Count -gt 1)
    if ($dup) { throw "repetida: $($dup.Name -join ', ')" }
    "$(@($nomes).Count) funções"
}
Test-Passo 'Etapas em paralelo e tarefas agendadas' {
    $r = Invoke-KParalelo -Etapas ([ordered]@{ Um = { Start-Sleep -Milliseconds 400; 1 }; Dois = { Start-Sleep -Milliseconds 400; Format-KTamanho 1MB }; Ruim = { throw 'de propósito' } })
    if ($r.Um.Saida -ne 1 -or $r.Dois.Saida -ne '1 MB') { throw "resultado: $($r | ConvertTo-Json -Compress -Depth 3)" }
    if ("$($r.Ruim.Erro)" -notlike '*de propósito*') { throw 'o erro de uma etapa se perdeu' }
    $com = @(Get-KTarefasTerceiros | ForEach-Object { "$($_.TaskPath)$($_.TaskName)" } | Sort-Object)
    $ps = @(Get-ScheduledTask | Where-Object { $_.TaskPath -notlike '\Microsoft\*' } | ForEach-Object { "$($_.TaskPath)$($_.TaskName)" } | Sort-Object)
    if (($com -join '|') -ne ($ps -join '|')) { throw "COM: $($com -join ', ') / Get-ScheduledTask: $($ps -join ', ')" }
    "$($com.Count) tarefas iguais às do Get-ScheduledTask"
}

Use-Grupo 'Gui'
Test-Passo 'Lista desenhada em pedaços' {
    $janela = New-KJanela
    $feitos = New-Object System.Collections.Generic.List[int]
    $e = @{ Lista = $feitos; Fim = 0 }
    Start-KDesenho 'Teste' (1..60) -Estado $e -InicioMs 20 -Cada { param($i, $e) Start-Sleep -Milliseconds 3; $e.Lista.Add($i) } -Fim { param($e) $e.Fim++ }
    $primeiros = $feitos.Count
    if ($primeiros -ge 60 -or -not $primeiros) { throw "desenhou $primeiros de uma vez" }
    Complete-KDesenho 'Teste'; Complete-KDesenho 'Teste'
    if ($feitos.Count -ne 60 -or ($feitos -join ',') -ne ((1..60) -join ',') -or $e.Fim -ne 1) { throw "$($feitos.Count) itens, fim $($e.Fim)x" }
    $janela.Close()
    "$primeiros na hora, o resto depois"
}
Test-Passo 'Áreas: cor em toda página, contraste e troca de tema' {
    $lum = { param($h) $c = foreach ($i in 1, 3, 5) { $v = [Convert]::ToInt32($h.Substring($i, 2), 16) / 255; if ($v -le 0.04045) { $v / 12.92 } else { [Math]::Pow(($v + 0.055) / 1.055, 2.4) } }; 0.2126 * $c[0] + 0.7152 * $c[1] + 0.0722 * $c[2] }
    if ((Get-KMistura '#1D5FD6' 1 '#FFFFFF') -ne '#1D5FD6' -or (Get-KMistura '#1D5FD6' 0 '#FFFFFF') -ne '#FFFFFF' -or (Get-KMistura '#000000' 0.5 '#FFFFFF') -ne '#636363') { throw 'mistura de cores errada' }
    $janela = New-KJanela; $areas = Get-KAreas
    foreach ($nav in $script:KPaginas.Keys) {
        if (-not $areas.Contains($nav)) { throw "$nav sem cor" }
        foreach ($c in $areas[$nav]) { $k = 1.05 / ((& $lum $c) + 0.05); if ($k -lt 4.5) { throw "$nav ${c}: contraste $([math]::Round($k, 2))" } }
    }
    foreach ($tema in 'Escuro', 'Claro', 'Escuro') {
        $script:KUi.NavDiagnostico.IsChecked = $true; Set-KTema $janela $tema
        foreach ($nav in $areas.Keys) {
            $script:KUi[$nav].IsChecked = $true
            $pg = $script:KUi[$script:KPaginas[$nav]]
            $texto = $pg.FindResource('Texto').Color.ToString().Remove(1, 2); $cartao = $pg.FindResource('FundoCartao').Color.ToString().Remove(1, 2)
            $a = & $lum $texto; $b = & $lum $cartao
            $k = ([Math]::Max($a, $b) + 0.05) / ([Math]::Min($a, $b) + 0.05)
            $topo = $pg.Children[0]
            if ($topo.Background.Color -ne $janela.FindResource('TopoFundo').Color) { throw "$nav no tema ${tema}: cabeçalho colorido" }
            if ($topo.BorderBrush.GradientStops[0].Color.ToString().Remove(1, 2) -ne $areas[$nav][0]) { throw "$nav no tema ${tema}: fio sem a cor da área" }
            if ($k -lt 7) { throw "$nav no tema ${tema}: texto sobre o cartão com $([math]::Round($k, 1))" }
        }
    }
    $script:KUi.NavPacotes.IsChecked = $true
    if ($script:KUi.FundoArea.FindResource('Topo') -ne $script:KUi.PgPacotes.FindResource('Topo')) { throw 'o fundo não acompanhou a página' }
    $janela.Close()
    "$($areas.Count) áreas nos dois temas"
}
Test-Passo 'Diagnóstico na tela: botões, resolver e animações' {
    $janela = New-KJanela; $u = $script:KUi
    $esperar = {
        param($ms, $ate)
        $rel = [Diagnostics.Stopwatch]::StartNew()
        while ($rel.ElapsedMilliseconds -lt $ms -and -not ($ate -and (& $ate))) {
            $q = New-Object Windows.Threading.DispatcherFrame
            [void][Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke('Background', [Windows.Threading.DispatcherOperationCallback]{ param($x) $x.Continue = $false; $null }, $q)
            [Windows.Threading.Dispatcher]::PushFrame($q); Start-Sleep -Milliseconds 10
        }
    }
    $janela.WindowStartupLocation = 'Manual'; $janela.Left = -5000; $janela.ShowInTaskbar = $false; $janela.ShowActivated = $false
    $janela.Show()
    function script:Test-KAnimar { $true }   # aqui roda sempre, mesmo com a animação do Windows desligada
    try {
        $script:KAchados = @(Add-KSolucoes @((New-KAchado 'Programas' 'Brinde' Atencao 'McAfee' 'r' -Id Bloatware -Dados 'McAfee | Norton'), (New-KAchado 'D' 'RAM' Critico '4 GB' 'r' -Id Memoria)) 'Bloatware')
        Show-KAchados -Cascata; & $esperar 600
        $botoes = New-Object System.Collections.Generic.List[object]
        $fila = New-Object System.Collections.Generic.Queue[object]; $fila.Enqueue($u.DgAchados)
        while ($fila.Count) { $n = $fila.Dequeue(); if ($n -is [Windows.Controls.Button] -and $n.IsVisible -and $n.DataContext.Acao) { $botoes.Add($n) }; for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($n); $i++) { $fila.Enqueue([Windows.Media.VisualTreeHelper]::GetChild($n, $i)) } }
        if ($botoes.Count -ne 2) { throw "$($botoes.Count) botões (esperado 2: um do brinde, um da memória; trocar peça é texto)" }
        $bt = $botoes | Where-Object { $_.DataContext.Acao -eq 'Programas' }
        $script:KApps = @([pscustomobject]@{ Nome = 'Norton 360'; Editor = 'x' }); $script:KAppsLista = @([pscustomobject]@{ Nome = 'Norton 360'; Editor = 'x'; Atualizacao = $null }, [pscustomobject]@{ Nome = 'Outro'; Editor = 'y'; Atualizacao = $null })
        $bt.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        if (-not $u.NavProgramas.IsChecked -or @($u.DgApps.ItemsSource).Count -ne 1) { throw 'não abriu Programas filtrado' }
        if (-not $script:KReconferir.ContainsKey('Bloatware')) { throw 'não marcou pra conferir na volta' }
        & $esperar 60; if ($u.PgProgramas.Children[1].Opacity -ge 1) { throw 'a tela não entrou animada' }
        # Na bateria, em perfil econômico, os quadros atrasam: espera terminar, com teto de 3 s
        for ($i = 0; $i -lt 15 -and $u.PgProgramas.Children[1].Opacity -ne 1; $i++) { & $esperar 200 }
        if ($u.PgProgramas.Children[1].Opacity -ne 1) { throw 'a tela não terminou de entrar' }
        $u.NavDiagnostico.IsChecked = $true
        Update-KAchados @('Bloatware') @(Add-KSolucoes @((New-KAchado 'Programas' 'Brinde' OK 'Nenhum' -Id Bloatware)) 'Bloatware') 6>$null
        & $esperar 1500 { @($u.DgAchados.ItemsSource).Count -eq 1 }
        if ("$($u.TxtNumCrit.Text)$($u.TxtNumAten.Text)$($u.TxtNumOk.Text)" -ne '001' -or $script:KReconferir.Count) { throw 'resolvido não saiu da lista' }
        & $esperar 60
        $l = @(Get-KLinhasAchados $script:KAchados)[0]; if ($l.Opacity -ne 1) { throw 'a linha reaproveitada ficou apagada' }
        Show-KInicio
        if ($u.PnlInicio.Visibility -ne 'Visible' -or @($script:KInterruptoresInicio).Count -ne @(Get-KItensInicializacao).Count) { throw 'lista da inicialização' }
        Save-KInicio
        if ($u.PnlAchados.Visibility -ne 'Visible') { throw 'não voltou da inicialização' }
    } finally { $janela.Close(); . (Join-Path $raiz 'src\Gui\Animacoes.ps1'); Stop-KTarefas; $script:KPool = $null; $script:KApps = $null; $script:KAppsLista = $null; $script:KAchados = $null }
    'filtrou, conferiu na volta e atualizou os contadores'
}
Test-Passo 'Tela apertada: nada some nem é cortado' {
    $antes = $script:KSemAnimacao; $script:KSemAnimacao = $true
    $janela = New-KJanela; $u = $script:KUi
    # Todos os controles visíveis de uma parte da janela, sem entrar nas linhas das tabelas
    $achar = {
        param($Raiz)
        $lista = New-Object System.Collections.Generic.List[object]
        $fila = New-Object System.Collections.Generic.Queue[object]; $fila.Enqueue(@($Raiz, $null))
        while ($fila.Count) {
            $n, $rolagem = $fila.Dequeue()
            if ($n -is [Windows.UIElement] -and $n.Visibility -ne 'Visible') { continue }
            $lista.Add([pscustomobject]@{ E = $n; Rolagem = $rolagem })
            if ($n -is [Windows.Controls.DataGrid] -or $n -is [Windows.Controls.TextBox] -or $n -is [Windows.Controls.Primitives.ButtonBase]) { continue }
            if ($n -is [Windows.Controls.ScrollViewer]) { $rolagem = $n }
            for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($n); $i++) { $fila.Enqueue(@([Windows.Media.VisualTreeHelper]::GetChild($n, $i), $rolagem)) }
        }
        $lista
    }
    $janela.WindowStartupLocation = 'Manual'; $janela.Left = -5000; $janela.ShowInTaskbar = $false; $janela.ShowActivated = $false
    $janela.MinWidth = 0; $janela.MinHeight = 0
    $janela.Show()
    $ruins = New-Object System.Collections.Generic.List[string]; $vistas = 0
    try {
        Update-KListaEnergia @(1..12 | ForEach-Object { [pscustomobject]@{ Id = "T$_"; Nome = "Correção $_"; Descricao = 'Texto de exemplo com um tamanho parecido com o das correções de verdade, pra ocupar duas linhas.'; Situacao = 'Recomendada'; Recomendada = $true; Aplicada = $false; Cenario = $(if ($_ -le 3) { 'Tomada' } else { 'Bateria' }) } })
        if ($u.RbBatCorrecoes.Content -ne 'Correções (12)') { throw 'a aba não conta as correções' }
        $u.PnlBateriaAcer.Visibility = 'Visible'
        Update-KCartaoPotenciaAcer ([pscustomobject]@{ Perfil = 'Desempenho'; Ventoinhas = 'Auto'; TempCpu = 88; TempGpu = 79; RpmCpu = 5480; RpmGpu = 5210 }) $true
        if (-not $u.RbPotDesempenho.IsChecked -or $u.RbPotTurbo.IsChecked) { throw 'perfil errado no cartão da Acer' }
        Update-KCartaoPotenciaAcer ([pscustomobject]@{ Perfil = 'Desempenho'; Ventoinhas = 'Auto' }) $true 'Turbo'
        if ($u.RbPotTurbo.IsEnabled -or -not $u.RbPotEco.IsEnabled -or -not $u.RbPotDesempenho.IsChecked) { throw 'perfil recusado pela BIOS continua clicável' }
        $u.BtnTarefas.Content = '3 tarefas (1 na fila)'; $u.BtnTarefas.Visibility = 'Visible'; $u.PbOcupado.Visibility = 'Visible'; $u.TxtPct.Visibility = 'Visible'
        if ((Test-KLogArrastado 150.4) -or -not (Test-KLogArrastado 200)) { throw 'altura arredondada pela escala contou como log arrastado' }
        # menor janela, a tela de 1920x1080 em 150% e o meio-termo; com o log aberto e fechado
        foreach ($t in @(980, 620), @(1280, 720), @(1200, 800)) {
            $janela.Width = $t[0]; $janela.Height = $t[1]
            foreach ($log in $false, $true) {
                Set-KLogAberto $log; if (-not $log) { $script:KLogAvisos = 12; $script:KLogErros = 3; Update-KBotaoLog }   # botão no tamanho maior
                foreach ($nav in $script:KPaginas.Keys) {
                    $u[$nav].IsChecked = $true
                    foreach ($aba in $(if ($nav -eq 'NavBateria') { 'RbBatAchados', 'RbBatCorrecoes', 'RbBatTestes' } else { '' })) {
                        if ($aba) { $u[$aba].IsChecked = $true }
                        $janela.UpdateLayout(); $vistas++
                        $onde = "$nav $aba $($t -join 'x')$(if ($log) { ' com log' })"
                        $pg = $u[$script:KPaginas[$nav]]
                        $area = New-Object Windows.Rect 0, 0, $pg.ActualWidth, $pg.ActualHeight
                        $corte = [Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($pg)
                        if ($corte) { $ruins.Add("${onde}: a página não cabe") }
                        $listas = 0
                        foreach ($c in & $achar $pg) {
                            $e = $c.E
                            $lista = $e -is [Windows.Controls.DataGrid] -or ($e -is [Windows.Controls.ScrollViewer] -and -not $c.Rolagem)
                            if ($lista) { $listas++; $min = if ($log) { 80 } else { 200 }; if ($e.ActualHeight -lt $min) { $ruins.Add("${onde}: $($e.Name) com $([int]$e.ActualHeight) de altura") } }
                            if (-not $lista -and $e -isnot [Windows.Controls.Primitives.ButtonBase] -and $e -isnot [Windows.Controls.TextBox]) { continue }
                            if (-not $e.Name) { continue }
                            $r = $e.TransformToAncestor($pg).TransformBounds((New-Object Windows.Rect 0, 0, $e.ActualWidth, $e.ActualHeight))
                            $fora = $r.Left -lt -1 -or $r.Right -gt $area.Right + 1 -or (-not $c.Rolagem -and ($r.Top -lt -1 -or $r.Bottom -gt $area.Bottom + 1))
                            if ($fora -or ($e.DesiredSize.Width -gt 0 -and $e.ActualWidth -lt 20)) { $ruins.Add("${onde}: $($e.Name) cortado") }
                        }
                        if (-not $listas) { $ruins.Add("${onde}: sem área que role") }
                    }
                }
                foreach ($nav in $script:KPaginas.Keys) {
                    $r = $u[$nav].TransformToAncestor($janela.Content).TransformBounds((New-Object Windows.Rect 0, 0, $u[$nav].ActualWidth, $u[$nav].ActualHeight))
                    if ($u[$nav].ActualHeight -lt 27 -or $r.Bottom -gt $u.BtnTema.TransformToAncestor($janela.Content).Transform((New-Object Windows.Point 0, 0)).Y + 1) { $ruins.Add("menu $($t -join 'x'): $nav espremido ou coberto") }
                }
                if ($u.TxtStatus.ActualWidth -lt 60) { $ruins.Add("barra de baixo $($t -join 'x'): status com $([int]$u.TxtStatus.ActualWidth)") }
            }
        }
        # recolhido, o botão avisa o que chegou; aberto, zera
        Set-KLogAberto $true; Set-KLogAberto $false; Add-KContagemLog Aviso; Add-KContagemLog Erro; Add-KContagemLog Info
        if ($u.BtnLog.Content -ne 'Ver log  ·  1 erro' -or $u.BtnLog.ToolTip -notmatch '1 erro, 1 aviso') { throw "botão do log: $($u.BtnLog.Content)" }
        Set-KLogAberto $true; if ($u.BtnLog.Content -ne 'Esconder log') { throw 'o log não zerou ao abrir' }
    } finally { $janela.Close(); $script:KSemAnimacao = $antes }
    if ($ruins.Count) { throw "$($ruins.Count): $(($ruins | Select-Object -First 12) -join ' | ')" }
    "$vistas telas em 3 tamanhos, com o log aberto e fechado"
}
Test-Passo 'Janela com as listas: busca de ajustes e de pacotes' {
    $janela = New-KJanela
    $s = @(Get-KSituacaoTweaks)
    Update-KListaTweaks $s
    if (@(Get-KInterruptoresTweaks).Count -ne $s.Count) { throw 'nem todo ajuste virou linha' }
    $ver = { @($script:KLinhasTweaks | Where-Object { "$($_.Linha.Visibility)" -eq 'Visible' }).Count }
    Set-KFiltroTweaks 'menu iniciar'; $n1 = & $ver
    Set-KFiltroTweaks 'CONFIGURACOES'; $n2 = & $ver   # sem acento e em maiúsculas
    Set-KFiltroTweaks 'zzzz'; $n3 = & $ver
    Set-KFiltroTweaks ''; $n4 = & $ver
    if (-not $n1 -or $n1 -ge $s.Count -or -not $n2 -or $n3 -or $n4 -ne $s.Count) { throw "busca: $n1, $n2, $n3, $n4" }
    $p = @(Get-KSituacaoProgramas)
    Update-KListaPacotes $p; Complete-KDesenho 'Pacotes'
    if ($script:KLinhasPacotes.Count -ne $p.Count) { throw "pacotes: $($script:KLinhasPacotes.Count) de $($p.Count)" }
    $janela.Close()
    "$($s.Count) ajustes, $($p.Count) pacotes"
}

Use-Grupo 'Tweaks'
Test-Passo 'Catálogo de ajustes' {
    $niveis = Get-KNiveisTweak
    $t = @(Get-KTweaks)
    $dup = @($t | Group-Object Id | Where-Object Count -gt 1); if ($dup) { throw "Id repetido: $($dup.Name -join ', ')" }
    $reg = @{}
    foreach ($x in $t) {
        if ($x.Nivel -notin $niveis) { throw "$($x.Id): nível '$($x.Nivel)'" }
        if (-not $x.Nome -or -not $x.Descricao -or -not @($x.Acoes).Count) { throw "$($x.Id) incompleto" }
        foreach ($a in $x.Acoes) {
            switch ($a.T) {
                'reg' {
                    if ($a.K -notmatch '^(HK(LM|CU):\\|Registry::HKEY_USERS\\)') { throw "$($x.Id): chave $($a.K)" }
                    if ($null -ne $a.V -and $a.Tipo -notin 'DWord', 'String', 'QWord') { throw "$($x.Id): tipo $($a.Tipo)" }
                    # Dois ajustes no mesmo valor: um desfaria o outro
                    $k = "$($a.K)|$($a.N)".ToLowerInvariant()
                    if ($reg[$k] -and $reg[$k] -ne $x.Id) { throw "$($x.Id) e $($reg[$k]) mexem em $k" }
                    $reg[$k] = $x.Id
                }
                'svc' { if (-not (Get-KCodigoInicio $a.V)) { throw "$($x.Id): início $($a.V)" } }
                'script' { foreach ($c in 'Teste', 'Aplicar', 'Desfazer') { if (-not $a[$c]) { throw "$($x.Id): sem $c" }; [void][scriptblock]::Create($a[$c]) } }
                { $_ -in 'task', 'appx', 'feat' } { if (-not $a.N) { throw "$($x.Id): sem nome" } }
                default { throw "$($x.Id): ação $($a.T)" }
            }
        }
    }
    "$($t.Count) ajustes, $($reg.Count) valores do registro"
}
Test-Passo 'Situação dos ajustes' {
    $r = [Diagnostics.Stopwatch]::StartNew()
    $s = @(Get-KSituacaoTweaks)
    if ($s.Count -ne @(Get-KTweaks).Count) { throw 'contagem não bate' }
    "$(@($s | Where-Object Pendente).Count) por aplicar de $($s.Count), em $($r.ElapsedMilliseconds) ms"
}
Test-Passo 'Leitura do registro igual à do Windows' {
    foreach ($c in @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion', 'CurrentBuild'), @('HKCU:\Control Panel\Desktop', 'WallPaper')) {
        $v = Get-KValorReg $c[0] $c[1]
        if (-not $v.Existe -or "$($v.Valor)" -ne "$((Get-ItemProperty $c[0]).($c[1]))") { throw "$($c -join '\') deu '$($v.Valor)'" }
    }
    if ((Get-KValorReg 'HKLM:\SOFTWARE\NaoExisteKB' 'x').Existe -or (Get-KValorReg 'HKCU:\Control Panel\Desktop' 'NaoExisteKB').Existe) { throw 'achou o que não existe' }
}
Test-Passo 'Aplicar e desfazer (valores de teste)' {
    $k = 'HKCU:\Software\K-Bench-Teste'
    try {
        $a = @{ T = 'reg'; K = $k; N = 'V'; V = 1; Tipo = 'DWord' }
        if (Test-KAcaoTweak $a @{}) { throw 'já aplicado antes de aplicar' }
        Set-KValorReg $k 'V' 1 'DWord'
        if (-not (Test-KAcaoTweak $a @{})) { throw 'não aplicou' }
        Set-KValorReg $k 'V' $null
        if (Test-KAcaoTweak $a @{}) { throw 'não desfez' }
    } finally { Remove-Item $k -Recurse -ErrorAction SilentlyContinue }
}
Test-Passo 'DNS: servidores e conexão atual' {
    foreach ($s in Get-KServidoresDns) { foreach ($ip in @($s.V4) + @($s.V6)) { $x = $null; if (-not [Net.IPAddress]::TryParse($ip, [ref]$x)) { throw "$($s.Id): $ip" } } }
    $d = Get-KDnsAtual
    if ($d -notin @(Get-KServidoresDns | ForEach-Object Id) + 'Automatico', 'Outro') { throw $d }
    "$(@(Get-KServidoresDns).Count) servidores, em uso: $d"
}

Use-Grupo 'Energia'
Test-Passo 'Plano de energia: API igual ao powercfg' {
    $n = 0
    foreach ($a in Get-KCorrecoesEnergia | Where-Object Tipo -eq 'power' | ForEach-Object { $_.Ajustes }) {
        $v = Get-KPowerSetting $a.Sub $a.Set -Esquema $a.Esquema
        $h = @([regex]::Matches((powercfg.exe /qh $(if ($a.Esquema) { $a.Esquema } else { 'scheme_current' }) "$(Get-KGuidEnergia $a.Sub)" "$(Get-KGuidEnergia $a.Set)" 2>$null | Out-String), '0x([0-9a-fA-F]{8})') | ForEach-Object { [Convert]::ToInt64($_.Groups[1].Value, 16) })
        if ($h.Count -lt 2) { continue }   # este PC não tem o ajuste
        if ($v.AC -ne $h[-2] -or $v.DC -ne $h[-1]) { throw "$($a.Set): API $($v.AC)/$($v.DC), powercfg $($h[-2])/$($h[-1])" }
        $n++
    }
    "$n ajustes"
}

Use-Grupo 'Rastros'
Test-Passo 'Rastros: o nome é do programa?' {
    $sil = @((Get-KPalavrasApp ([pscustomobject]@{ Nome = 'Silhouette Studio'; Editor = 'Silhouette America, Inc.'; Pasta = 'C:\Program Files\Silhouette America\Silhouette Studio' })).Produto)
    $sim = 'com.aspexsoftware.Silhouette_Studio', 'com.aspexsoftware.Silhouette_Studio.8', 'Silhouette Studio', 'Silhouette Studio 4.5', 'silhouette-studio-updater', 'Silhouette Studio Cache', '.silhouettestudio', 'Silhouette_Studio-v5.0.123'
    $nao = 'Silhouette', 'Silhouette Web', 'Silhouette Go', 'com.outra.Studio', 'Visual Studio', 'Studio', 'com.aspexsoftware', 'Silhouette Studio Connect Plugin'
    foreach ($n in $sim) { if (-not (Test-KNomeRastro $n $sil)) { throw "não reconheceu '$n'" } }
    foreach ($n in $nao) { if (Test-KNomeRastro $n $sil) { throw "'$n' não é do programa" } }
    if (Test-KNomeRastro 'Visual Studio Code' @('visualstudio')) { throw 'Visual Studio Code confundido com Visual Studio' }
    if (Test-KNomeRastro 'org.videolan.vlc' @('chrome')) { throw 'org.videolan.vlc' }
    "$($sim.Count + $nao.Count + 2) nomes"
}
Test-Passo 'Rastros: caça completa com um programa de mentira' {
    $b = "$env:APPDATA\com.kbenchteste.Programa_Fantasma.8"; $l = "$env:LOCALAPPDATA\FabricaKB\Programa Fantasma"; $ch = 'HKCU:\Software\KBFabrica\Programa Fantasma'
    $dump = "$env:LOCALAPPDATA\CrashDumps\Programa Fantasma.exe.4242.dmp"; $outro = "$env:APPDATA\Programa Fantasma Plus Editor"
    $criouDumps = -not (Test-Path "$env:LOCALAPPDATA\CrashDumps")
    try {
        foreach ($d in "$b\presets", $l, $outro, (Split-Path $dump)) { New-Item -ItemType Directory $d -Force | Out-Null }
        'x' * 2048 | Set-Content "$b\presets\a.xml"; 'x' | Set-Content $dump; New-Item $ch -Force | Out-Null
        $app = [pscustomobject]@{ Nome = 'Programa Fantasma'; Versao = '8.0'; Editor = 'KBFabrica'; Pasta = "$env:ProgramFiles\KBFabrica\Programa Fantasma"; Chave = $null; ChavePS = $null; IconeFonte = ''; WingetId = $null }
        $r = [Diagnostics.Stopwatch]::StartNew()
        $x = @(Get-KRastrosApp $app); $ms = $r.ElapsedMilliseconds
        $cl = @{}; foreach ($i in $x) { $cl[$i.Caminho] = $i.Classe }
        if ($cl[$b] -ne 'Dados') { throw "pasta do Roaming: '$($cl[$b])'. Achou: $($x.Caminho -join ' | ')" }
        if ($cl[$l] -ne 'Dados') { throw "pasta dentro de fabricante desconhecido: '$($cl[$l])'" }
        if ($cl[$dump] -ne 'Certo') { throw "despejo de erro: '$($cl[$dump])'" }
        if (-not @($x | Where-Object { $_.Tipo -eq 'Chave' -and $_.Caminho -like '*\KBFabrica*' }).Count) { throw 'chave do registro não achada' }
        if ($cl[$outro]) { throw 'pegou a pasta de outro programa' }
        $estranho = @($x | Where-Object { $_.Caminho -notmatch 'fantasma|KBFabrica|FabricaKB' }); if ($estranho) { throw "item alheio: $($estranho[0].Caminho)" }
        "$($x.Count) rastros em $ms ms"
    } finally {
        foreach ($d in $b, "$env:LOCALAPPDATA\FabricaKB", $outro, 'HKCU:\Software\KBFabrica') { Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue }
        Remove-Item $dump -Force -ErrorAction SilentlyContinue
        if ($criouDumps) { Remove-Item (Split-Path $dump) -ErrorAction SilentlyContinue }
    }
}
Test-Passo 'Rastros: programas instalados aqui, sem tocar nos vizinhos' {
    $apps = @(Get-KAppsInstalados -SemStore | Where-Object Pasta | Select-Object -First 4)
    foreach ($a in $apps) {
        foreach ($x in @(Get-KRastrosApp $a | Where-Object Tipo -eq 'Pasta')) {
            if (Test-KPastaProtegida $x.Caminho) { throw "$($a.Nome): pasta protegida $($x.Caminho)" }
            $viz = @(Get-KAppsInstalados -SemStore | Where-Object { $_.Pasta -and $_.Pasta.TrimEnd('\') -ne $a.Pasta.TrimEnd('\') -and ((Test-KDentro $_.Pasta $x.Caminho) -or $_.Pasta -eq $x.Caminho) })
            if ($viz) { throw "$($a.Nome): $($x.Caminho) tem dentro o $($viz[0].Nome)" }
        }
    }
    "$($apps.Count) programas"
}

if ($falhas) { exit 1 }
