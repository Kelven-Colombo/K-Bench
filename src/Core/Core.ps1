# ============================================================
#  Core: estado global, log, admin, Windows, comandos nativos
# ============================================================

if (-not $global:KB) {
    $global:KB = [hashtable]::Synchronized(@{
        Versao     = '1.6.1'
        Raiz       = Join-Path $env:ProgramData 'K-Bench'
        LogFile    = $null
        LogSink    = $null      # ConcurrentQueue quando a GUI está ativa
        Silencioso = $false
    })
    $KB.LogDir = Join-Path $KB.Raiz 'logs'
}

# ── Log ────────────────────────────────────────────────────────
function Start-KLog {
    param([string]$Tag = 'kbench')
    New-Item -ItemType Directory -Path $KB.LogDir -Force | Out-Null
    $stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
    $KB.LogFile = Join-Path $KB.LogDir "$($env:COMPUTERNAME)_${stamp}_$Tag.log"
    $win = Get-KWindows
    Write-KLog "K-Bench $($KB.Versao) | $env:COMPUTERNAME | $($win.Nome) $($win.Versao) (build $($win.Build).$($win.UBR)) | $(Get-Date -Format 'dd/MM/yyyy HH:mm')"
    $KB.LogFile
}

function Write-KLog {
    param(
        [Parameter(Position = 0)][string]$Mensagem = '',
        [Parameter(Position = 1)][ValidateSet('Info','OK','Aviso','Erro','Titulo','Detalhe')][string]$Nivel = 'Info'
    )
    $linha = switch ($Nivel) {
        'Titulo'  { "`r`n===[ $Mensagem ]===" }
        'OK'      { "  [OK] $Mensagem" }
        'Aviso'   { "  [!]  $Mensagem" }
        'Erro'    { "  [X]  $Mensagem" }
        'Detalhe' { "       $Mensagem" }
        default   { "  $Mensagem" }
    }
    if ($KB.LogSink) {
        # Na janela, quem grava o arquivo é ela (um escritor só; várias tarefas gravando juntas perdiam linhas)
        $KB.LogSink.Enqueue([pscustomobject]@{ Tipo = 'Log'; Nivel = $Nivel; Texto = $linha; Tarefa = $global:KTarefaId })
    } else {
        if ($KB.LogFile) { try { Add-Content -LiteralPath $KB.LogFile -Value $linha -Encoding UTF8 -ErrorAction Stop } catch {} }
        $cor = @{ OK = 'Green'; Aviso = 'Yellow'; Erro = 'Red'; Titulo = 'Cyan'; Detalhe = 'Gray'; Info = 'White' }[$Nivel]
        Write-Host $linha -ForegroundColor $cor
    }
}

# Saída crua de um programa (winget, DISM, SFC...) que não vai pro log: só pro terminal ao vivo da janela
function Write-KConsole([string]$Texto) {
    if ($KB.LogSink -and -not $global:KSemProgresso) { $KB.LogSink.Enqueue([pscustomobject]@{ Tipo = 'Console'; Texto = "       $Texto"; Tarefa = $global:KTarefaId }) }
}

# ── Ambiente ───────────────────────────────────────────────────
function Test-KAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-KWindows {
    $cv    = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $build = [int]$cv.CurrentBuildNumber
    [pscustomobject]@{
        Build  = $build
        UBR    = $cv.UBR
        Win11  = $build -ge 22000
        Nome   = if ($build -ge 22000) { 'Windows 11' } else { 'Windows 10' }  # ProductName mente no 11
        Versao = $cv.DisplayVersion
        Edicao = $cv.EditionID
    }
}

function Test-KNaBateria {
    $b = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    [bool]($b -and $b.BatteryStatus -eq 1)   # 1 = descarregando
}

function Test-KReinicioPendente {
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
    [bool](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue)
}

function Get-KEspacoLivreGB {
    param([string]$Letra = $env:SystemDrive.TrimEnd(':'))
    [math]::Round((Get-Volume -DriveLetter $Letra).SizeRemaining / 1GB, 2)
}

# ── Comandos nativos (DISM, SFC, netsh...) ─────────────────────
# Captura a saída linha a linha pro log; linhas de progresso (xx%) vão só pra barra de progresso
# (Progresso.ps1), com o número. Mostrar o console não deixaria nada mais rápido: a saída já aparece no log.
function Invoke-KNativo {
    param(
        [Parameter(Mandatory)][string]$Arquivo,
        [string[]]$Argumentos = @(),
        [switch]$Unicode,          # sfc escreve UTF-16 quando redirecionado
        [switch]$Utf8,             # winget
        [switch]$SemLog,
        [int]$TimeoutMin = 0
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName               = $Arquivo
    $psi.Arguments              = $Argumentos -join ' '
    $psi.UseShellExecute        = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.CreateNoWindow         = $true
    $psi.StandardOutputEncoding = if ($Unicode) { [Text.Encoding]::Unicode } elseif ($Utf8) { [Text.Encoding]::UTF8 }
                                  else { [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage) }

    $p      = [Diagnostics.Process]::Start($psi)
    $errTsk = $p.StandardError.ReadToEndAsync()
    $saida  = New-Object System.Collections.Generic.List[string]
    $nome   = [IO.Path]::GetFileNameWithoutExtension($Arquivo).ToUpper()
    $limite = if ($TimeoutMin -gt 0) { (Get-Date).AddMinutes($TimeoutMin) } else { [datetime]::MaxValue }
    $ultimoDez = -1
    Write-KConsole "> $nome $($Argumentos -join ' ')"

    while ($null -ne ($l = $p.StandardOutput.ReadLine())) {
        $l = ($l.Replace([string][char]0, '') -replace '\x1b\[[0-9;?]*[ -/]*[@-~]', '').TrimEnd()   # sem códigos de cor do terminal
        if (-not $l.Trim()) { continue }
        # barra do winget (█▒, "2 MB / 10 MB", girador -\|/) também é progresso
        if ($l.Length -lt 90 -and ($l -match '\d{1,3}([.,]\d+)?\s?%' -or $l -match '[█▒]|\d\s?[KMG]i?B\s/\s' -or $l -match '^\s*[-\\|/]\s*$')) {
            $pct = Get-KPctLinha $l
            Write-KProgresso $nome $(if ($l -match '[█▒]') { ($l -replace '[█▒]+', '').Trim() } else { $l.Trim() }) $pct
            # No terminal: uma linha a cada 10% (o girador e a barra redesenhada só poluiriam)
            if ($pct -ge 0 -and [math]::Floor($pct / 10) -ne $ultimoDez) { $ultimoDez = [math]::Floor($pct / 10); Write-KConsole "$nome $([int]$pct)%" }
            continue
        }
        $saida.Add($l)
        if (-not $SemLog) { Write-KLog $l.Trim() Detalhe } else { Write-KConsole "$nome  $($l.Trim())" }
        if ((Get-Date) -gt $limite) {
            try { $p.Kill() } catch {}
            Write-KLog "$nome excedeu $TimeoutMin min e foi encerrado" Aviso
            break
        }
    }
    $p.WaitForExit()
    $err = $errTsk.Result
    if ($err -and $err.Trim() -and -not $SemLog) { Write-KLog $err.Trim() Detalhe }

    [pscustomobject]@{ Codigo = $p.ExitCode; Saida = $saida.ToArray(); Erro = $err }
}

# ── Download (só de URL oficial; -Assinatura exige executável assinado pela Microsoft) ──
function Get-KDownload {
    param([Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][string]$Destino, [switch]$Assinatura)
    New-Item -ItemType Directory -Path (Split-Path $Destino) -Force | Out-Null
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # Cópia em blocos (e não Invoke-WebRequest): mostra MB baixados / total na barra e é bem mais rápido no PS 5.1
    $nome = Split-Path $Destino -Leaf
    $resp = $null; $entrada = $null; $saida = $null
    try {
        $req = [Net.HttpWebRequest]::Create($Url)
        $req.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) K-Bench'
        $req.AutomaticDecompression = 'GZip, Deflate'
        $resp = $req.GetResponse()
        $total = $resp.ContentLength
        $entrada = $resp.GetResponseStream()
        $saida = [IO.File]::Create($Destino)
        $buf = New-Object byte[] 262144
        $lido = 0L
        $relogio = [Diagnostics.Stopwatch]::StartNew()
        while (($n = $entrada.Read($buf, 0, $buf.Length)) -gt 0) {
            $saida.Write($buf, 0, $n)
            $lido += $n
            if ($relogio.ElapsedMilliseconds -ge 400) {
                $relogio.Restart()
                if ($total -gt 0) { Write-KProgresso 'Baixando' "$nome  $([math]::Round($lido / 1MB)) MB de $([math]::Round($total / 1MB)) MB" ($lido * 100.0 / $total) }
                else { Write-KProgresso 'Baixando' "$nome  $([math]::Round($lido / 1MB)) MB" }
            }
        }
    } catch {
        if ($saida) { $saida.Dispose(); $saida = $null }
        Remove-Item -LiteralPath $Destino -Force -ErrorAction SilentlyContinue
        throw
    } finally {
        if ($saida) { $saida.Dispose() }
        if ($entrada) { $entrada.Dispose() }
        if ($resp) { $resp.Dispose() }
    }
    if ($Assinatura) {
        $s = Get-AuthenticodeSignature -LiteralPath $Destino
        if ($s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') {
            Remove-Item -LiteralPath $Destino -Force -ErrorAction SilentlyContinue
            throw "assinatura digital inválida em $(Split-Path $Destino -Leaf); arquivo descartado"
        }
    }
    $Destino
}

# ── Ponto de restauração ───────────────────────────────────────
# Criar um ponto leva de 10 s a mais de 1 min. Se o K-Bench já fez um há pouco (e o PC não reiniciou desde então),
# ele serve: volta o PC pra antes das duas coisas, e cada ajuste ainda tem o próprio desfazer.
# -Novo: sempre cria (drivers, manutenção completa).
function Get-KPontoRecente([int]$Minutos = 60) {
    try {
        $boot = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
        $limite = (Get-Date).AddMinutes(-$Minutos)
        if ($boot -gt $limite) { $limite = $boot }
        Get-CimInstance -Namespace root/default -ClassName SystemRestore -ErrorAction Stop | ForEach-Object {
            $d = [Management.ManagementDateTimeConverter]::ToDateTime($_.CreationTime)
            if ($_.Description -like 'K-Bench*' -and $d -gt $limite) { [pscustomobject]@{ Descricao = $_.Description; Data = $d } }
        } | Sort-Object Data -Descending | Select-Object -First 1
    } catch { $null }
}

function New-KPontoRestauracao {
    param([string]$Descricao = 'K-Bench', [switch]$Novo)
    if (-not $Novo -and ($p = Get-KPontoRecente)) {
        Write-KLog "Ponto de restauração das $($p.Data.ToString('HH:mm')) ainda serve ($($p.Descricao))" Detalhe
        return $true
    }
    $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $freqAntiga = (Get-ItemProperty $k -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
        # O Windows bloqueia mais de 1 ponto a cada 24h; libera só durante a criação
        Set-ItemProperty $k -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord
        Checkpoint-Computer -Description $Descricao -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-KLog "Ponto de restauração criado: $Descricao" OK
        $true
    } catch {
        Write-KLog "Não foi possível criar ponto de restauração: $($_.Exception.Message)" Aviso
        $false
    } finally {
        if ($null -ne $freqAntiga) { Set-ItemProperty $k -Name SystemRestorePointCreationFrequency -Value $freqAntiga -Type DWord }
        else { Remove-ItemProperty $k -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
    }
}

# Get-PhysicalDisk e Get-Volume às vezes devolvem o código (0) em vez do texto (Healthy), quando vários
# runspaces carregam o módulo Storage ao mesmo tempo. Aqui os dois formatos viram sempre o texto.
function ConvertTo-KTextoDisco([ValidateSet('Saude', 'Midia', 'Barramento', 'Unidade')][string]$Campo, $Valor) {
    $nomes = @{
        Saude      = @{ 0 = 'Healthy'; 1 = 'Warning'; 2 = 'Unhealthy'; 5 = 'Unknown' }
        Midia      = @{ 0 = 'Unspecified'; 3 = 'HDD'; 4 = 'SSD'; 5 = 'SCM' }
        Barramento = @{ 1 = 'SCSI'; 3 = 'ATA'; 7 = 'USB'; 8 = 'RAID'; 10 = 'SAS'; 11 = 'SATA'; 12 = 'SD'; 13 = 'MMC'; 17 = 'NVMe' }
        Unidade    = @{ 0 = 'Unknown'; 2 = 'Removable'; 3 = 'Fixed'; 4 = 'Remote'; 5 = 'CD-ROM'; 6 = 'RAM' }
    }[$Campo]
    $n = 0
    if ([int]::TryParse("$Valor", [ref]$n) -and $nomes.ContainsKey($n)) { $nomes[$n] } else { "$Valor" }
}
