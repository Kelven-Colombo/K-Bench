# ============================================================
#  Bateria e energia (notebooks)
#  Diagnóstico: saúde, consumo real, suspensão, desligamentos
#  incompletos, plano de energia, GPU dedicada, quem acorda o PC.
#  Correções: cada uma guarda o valor anterior e pode ser desfeita.
# ============================================================

# ── Plano de energia (independente do idioma) ──────────────────
# Nomes curtos do powercfg que o K-Bench usa → GUID, pra ler pela API do Windows (na hora; o powercfg leva ~60 ms por valor)
function Get-KGuidEnergia([string]$Nome) {
    $m = @{ sub_buttons = '4f971e89-eebd-4455-a8de-9e59040e7347'; LIDACTION = '5ca83367-6e45-459f-a27b-476b1d01c936'
            sub_processor = '54533251-82be-4824-96c1-47b60b740d00'; PERFBOOSTMODE = 'be337238-0d82-4146-a960-4f3749d470c7'
            PERFEPP = '36687f9e-e3a5-4dbf-b1dc-15eb381c6863'; PERFEPP1 = '36687f9e-e3a5-4dbf-b1dc-15eb381c6864'
            sub_video = '7516b95f-f776-4464-8c53-06167f40cc99'; VIDEOIDLE = '3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e'
            sub_sleep = '238c9fa8-0aad-41ed-83f4-97be242c8f20'; HIBERNATEIDLE = '9d7815a6-7ee4-497e-8888-515a05f02364'
            STANDBYIDLE = '29f6c1db-86da-48c5-9fdb-f2b67b1f44da'; RTCWAKE = 'bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d'
            sub_pciexpress = '501a4d13-42af-4429-9fd1-a8218c268e20'; ASPM = 'ee12f906-d277-404b-b6da-e5fa1a576df5'
            CPMINCORES = '0cc5b647-c1df-4637-891a-dec35c318583'; SYSCOOLPOL = '94d3a615-a899-4ac5-ae2b-e4d8f634367f'
            sub_energysaver = 'de830923-a562-41af-a086-e3a2c6bad2da'; ESBATTTHRESHOLD = 'e69653ca-cf7f-4f05-aa73-cb833fa90ad4'
            sub_wifi = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'; WIFI = '12bbebe6-58d6-4636-95bb-3217ef867c1a'
            sub_usb = '2a737441-1930-4402-8d77-b2bebba308a3'; USBSUSPEND = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'; USB3LINK = 'd4e98f31-5ffe-4ce1-be31-1b38b384c009'
            sub_disk = '0012ee47-9041-4b5d-9b77-535fba8b1442'; DISKIDLE = '6738e2c4-e8a5-4a42-b16a-e040e769756e'
            sub_intel = '44f3beca-a7c0-460e-9df2-bb8b99e0cba6'; INTEL = '3619c3f2-afb2-4afc-b0e9-e7fef372de36' }
    $g = $m[$Nome]
    if ($g) { [guid]$g } elseif ($Nome -match '^[0-9a-f-]{36}$') { [guid]$Nome }
}

# Sem a API: powercfg /qh imprime o valor atual AC e DC como os dois últimos "0x..." da saída
# -Esquema: GUID de um modo de energia ("Melhor desempenho"...). Com um modo ligado, o Windows usa o valor dele por cima do
# plano: o EPP do plano, sozinho, não tem efeito.
function Get-KPowerSetting {
    param([Parameter(Mandatory)][string]$Sub, [Parameter(Mandatory)][string]$Set, [string]$Esquema)
    $gs = Get-KGuidEnergia $Sub; $gv = Get-KGuidEnergia $Set
    if ($gs -and $gv -and (Initialize-KPowrProf)) {
        $plano = [guid]::Empty; $ac = [uint32]0; $dc = [uint32]0
        if ($Esquema) { $plano = [guid]$Esquema }
        if ($Esquema -or [KBench.PowrProf]::PlanoAtivo([ref]$plano)) {
            if ([KBench.PowrProf]::PowerReadACValueIndex([IntPtr]::Zero, [ref]$plano, [ref]$gs, [ref]$gv, [ref]$ac) -eq 0 -and
                [KBench.PowrProf]::PowerReadDCValueIndex([IntPtr]::Zero, [ref]$plano, [ref]$gs, [ref]$gv, [ref]$dc) -eq 0) {
                return [pscustomobject]@{ AC = [int64]$ac; DC = [int64]$dc }
            }
        }
    }
    $txt = powercfg.exe /qh $(if ($Esquema) { $Esquema } else { 'scheme_current' }) "$(Get-KGuidEnergia $Sub)" "$(Get-KGuidEnergia $Set)" 2>$null | Out-String
    $hex = @([regex]::Matches($txt, '0x([0-9a-fA-F]{8})') | ForEach-Object { [Convert]::ToInt64($_.Groups[1].Value, 16) })
    if ($hex.Count -lt 2) { return $null }
    [pscustomobject]@{ AC = $hex[-2]; DC = $hex[-1] }
}

function Set-KPowerSetting {
    param([Parameter(Mandatory)][string]$Sub, [Parameter(Mandatory)][string]$Set, $AC, $DC, [string]$Esquema)
    $alvo = if ($Esquema) { $Esquema } else { 'scheme_current' }
    $gs = "$(Get-KGuidEnergia $Sub)"; $gv = "$(Get-KGuidEnergia $Set)"
    # powercfg escreve erro no stderr e segue; aqui qualquer falha vira exceção (quem chama registra "falhou")
    $rodar = {
        param([string[]]$a)
        $saida = (& powercfg.exe @a 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { throw "powercfg $($a[0]) $Set`: $saida" }
    }
    if ($null -ne $AC) { & $rodar @('/setacvalueindex', $alvo, $gs, $gv, "$AC") }
    if ($null -ne $DC) { & $rodar @('/setdcvalueindex', $alvo, $gs, $gv, "$DC") }
    & $rodar @('/setactive', 'scheme_current')
}

# Modo de energia (Configurações > Sistema > Energia). O Windows ignora escrita direta no registro;
# o caminho certo é a API que a própria tela de Configurações usa (Windows 11 / 10 recente).
function Initialize-KPowrProf {
    if ('KBench.PowrProf' -as [type]) { return $true }
    try {
        Add-Type -Namespace KBench -Name PowrProf -MemberDefinition @'
[DllImport("powrprof.dll")] public static extern uint PowerGetUserConfiguredDCPowerMode(out Guid mode);
[DllImport("powrprof.dll")] public static extern uint PowerSetUserConfiguredDCPowerMode(ref Guid mode);
[DllImport("powrprof.dll")] public static extern uint PowerGetUserConfiguredACPowerMode(out Guid mode);
[DllImport("powrprof.dll")] public static extern uint PowerSetUserConfiguredACPowerMode(ref Guid mode);
[DllImport("powrprof.dll")] public static extern uint PowerReadACValueIndex(IntPtr raiz, ref Guid plano, ref Guid sub, ref Guid ajuste, out uint valor);
[DllImport("powrprof.dll")] public static extern uint PowerReadDCValueIndex(IntPtr raiz, ref Guid plano, ref Guid sub, ref Guid ajuste, out uint valor);
[DllImport("powrprof.dll")] static extern uint PowerGetActiveScheme(IntPtr raiz, out IntPtr plano);
[DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);
public static bool PlanoAtivo(out Guid plano) {
    IntPtr p; plano = Guid.Empty;
    if (PowerGetActiveScheme(IntPtr.Zero, out p) != 0) return false;
    plano = (Guid)Marshal.PtrToStructure(p, typeof(Guid)); LocalFree(p); return true;
}
'@ -ErrorAction Stop
        $true
    } catch { $false }
}

function Get-KGuidEficiencia { '961cc777-2547-4f9d-8174-7d86181b8a7a' }   # modo "Melhor eficiência energética"

function Get-KGuidDesempenho { 'ded574b5-45a0-4f42-8737-46345c09c238' }   # modo "Melhor desempenho"

function Get-KOverlayEnergia {
    if (Initialize-KPowrProf) {
        try {
            $dc = [guid]::Empty; $ac = [guid]::Empty
            if ([KBench.PowrProf]::PowerGetUserConfiguredDCPowerMode([ref]$dc) -eq 0 -and
                [KBench.PowrProf]::PowerGetUserConfiguredACPowerMode([ref]$ac) -eq 0) {
                $f = { param($g) if ($g -eq [guid]::Empty) { '' } else { "$g" } }
                return [pscustomobject]@{ AC = (& $f $ac); DC = (& $f $dc) }
            }
        } catch {}
    }
    $k = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' -ErrorAction SilentlyContinue
    [pscustomobject]@{ AC = "$($k.ActiveOverlayAcPowerScheme)"; DC = "$($k.ActiveOverlayDcPowerScheme)" }
}

function Set-KOverlayEnergia([ValidateSet('AC', 'DC')][string]$Fonte, [string]$Guid) {
    if (-not (Initialize-KPowrProf)) { throw 'API de modo de energia indisponível nesta versão do Windows' }
    $g = if ($Guid) { [guid]$Guid } else { [guid]::Empty }   # vazio = Equilibrado
    $rc = if ($Fonte -eq 'AC') { [KBench.PowrProf]::PowerSetUserConfiguredACPowerMode([ref]$g) } else { [KBench.PowrProf]::PowerSetUserConfiguredDCPowerMode([ref]$g) }
    if ($rc -ne 0) { throw "o Windows recusou o modo de energia (código $rc)" }
}

function Get-KNomeOverlay([string]$Guid) {
    switch ($Guid) {
        '961cc777-2547-4f9d-8174-7d86181b8a7a' { 'Melhor eficiência' }
        'ded574b5-45a0-4f42-8737-46345c09c238' { 'Melhor desempenho' }
        ''                                     { 'Equilibrado' }
        '00000000-0000-0000-0000-000000000000' { 'Equilibrado' }
        default                                { "Personalizado ($Guid)" }
    }
}

# ── Relatório de bateria do Windows (XML) ──────────────────────
function Get-KRelatorioBateriaXml {
    param([int]$Dias = 14)
    $arq = Join-Path $env:TEMP "kbench-bateria-$PID.xml"
    powercfg.exe /batteryreport /xml /output "$arq" /duration $Dias 2>$null | Out-Null
    if (-not (Test-Path $arq)) { return $null }
    try { [xml](Get-Content $arq -Raw -Encoding UTF8) } finally { Remove-Item $arq -Force -ErrorAction SilentlyContinue }
}

function Get-KMediana([double[]]$v) {
    if (-not $v) { return $null }
    $s = $v | Sort-Object
    $m = [int][math]::Floor($s.Count / 2)
    if ($s.Count % 2) { $s[$m] } else { ($s[$m - 1] + $s[$m]) / 2 }
}

# ── GPU dedicada ───────────────────────────────────────────────
function Get-KGpuDedicada {
    # Dispositivo de vídeo da NVIDIA/AMD (não Intel, não virtual) + estado de energia atual (D0 = acordada, D3 = dormindo)
    $dev = Get-PnpDevice -Class Display -PresentOnly -ErrorAction SilentlyContinue |
           Where-Object { $_.FriendlyName -match 'NVIDIA|Radeon RX|Radeon Pro' } | Select-Object -First 1
    if (-not $dev) { return $null }
    $pd = (Get-PnpDeviceProperty -InstanceId $dev.InstanceId -KeyName DEVPKEY_Device_PowerData -ErrorAction SilentlyContinue).Data
    $estado = if ($pd -and $pd.Length -ge 8) { [BitConverter]::ToInt32($pd, 4) } else { 0 }
    [pscustomobject]@{ Nome = $dev.FriendlyName; Id = $dev.InstanceId; Estado = "D$([math]::Max(0, $estado - 1))"; Acordada = ($estado -eq 1) }
}

# Monitor ligado AGORA na saída da placa dedicada. A resolução do Win32_VideoController não serve: continua lá horas
# depois de tirar o cabo (visto em 25/12/2026, TV fora desde 14:09 e ainda 3840 às 17h).
function Test-KMonitorNaDedicada([string]$Id) {
    foreach ($m in Get-PnpDevice -Class Monitor -PresentOnly -ErrorAction SilentlyContinue) {
        if ((Get-PnpDeviceProperty -InstanceId $m.InstanceId -KeyName DEVPKEY_Device_Parent -ErrorAction SilentlyContinue).Data -eq $Id) { return $true }
    }
    $false
}

# Sem monitor nela, mas o Windows ainda guarda uma tela da placa: sobra de um monitor que já saiu
function Test-KTelaFantasma($Gpu) {
    [bool](Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $Gpu.Nome -and $_.CurrentHorizontalResolution }) -and -not (Test-KMonitorNaDedicada $Gpu.Id)
}

# Só o estado agora (1 = acordada), pra amostrar várias vezes: ela dorme e acorda a cada poucos segundos
function Test-KGpuAcordada([string]$Id) {
    $pd = (Get-PnpDeviceProperty -InstanceId $Id -KeyName DEVPKEY_Device_PowerData -ErrorAction SilentlyContinue).Data
    [bool]($pd -and $pd.Length -ge 8 -and [BitConverter]::ToInt32($pd, 4) -eq 1)
}

# Sobreposição do NVIDIA App (Alt+Z, gravação, estatísticas). A opção "Sobreposição NVIDIA" do app são estes dois
# valores (4 bytes; 1 = ligada), conferidos em 22/12/2026 comparando o registro antes e depois de desligar no app.
# Mexer no serviço que a abre (NvContainerLocalSystem) não serve: o NVIDIA App volta ele pra automático ao abrir.
function Get-KChaveOverlayNvidia { 'HKCU:\Software\NVIDIA Corporation\Global\ShadowPlay\NVSPCAPS' }

function Test-KOverlayNvidiaLigada([string]$Chave = (Get-KChaveOverlayNvidia)) {
    $v = Get-KValorReg $Chave 'IsShadowPlayEnabledUser'
    if (-not $v.Existe) { $v = Get-KValorReg $Chave 'IsShadowPlayEnabled' }
    [bool]($v.Existe -and @($v.Valor)[0])
}

function Set-KOverlayNvidia([bool]$Ligada, [string]$Chave = (Get-KChaveOverlayNvidia)) {
    foreach ($n in 'IsShadowPlayEnabled', 'IsShadowPlayEnabledUser') { Set-KValorReg $Chave $n ([byte[]]($(if ($Ligada) { 1 } else { 0 }), 0, 0, 0)) 'Binary' }
}

# "Ajuste automático" do NVIDIA App (overclock): com ele aplicado, a placa não dorme na bateria (medido: 24 W com,
# 9 W sem). O estado sai da última linha "applied" do registro do serviço da NVIDIA. Só o app desliga, e só na tomada.
function Test-KOverclockNvidia([string]$Log = "$env:ProgramData\NVIDIA Corporation\nvtopps\nvtopps.log") {
    if (-not (Test-Path -LiteralPath $Log)) { return $false }
    try {
        $fs = New-Object IO.FileStream $Log, 'Open', 'Read', 'ReadWrite, Delete'   # o serviço mantém o arquivo aberto
        try { $t = (New-Object IO.StreamReader $fs).ReadToEnd() } finally { $fs.Dispose() }
    } catch { return $false }
    $m = [regex]::Matches($t, 'OcPersistor::applyCurves\].*?applied: (\d+)')
    [bool]($m.Count -and $m[$m.Count - 1].Groups[1].Value -ne '0')
}

# Sem o NVIDIA App, não devolve nada.
function Get-KOverlayNvidia {
    $exes = @('NVIDIA Overlay.exe', 'NVIDIA App.exe' | ForEach-Object { "$env:ProgramFiles\NVIDIA Corporation\NVIDIA App\CEF\$_" } | Where-Object { Test-Path -LiteralPath $_ })
    if (-not $exes) { return }
    $k = Get-Item 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -ErrorAction SilentlyContinue
    $semPref = @($exes | Where-Object { -not $k -or "$($k.GetValue($_))" -notmatch 'GpuPreference=1' })
    [pscustomobject]@{ Exes = $exes; SemPreferencia = $semPref; Ligada = (Test-KOverlayNvidiaLigada)
                       Aberta = [bool](Get-Process 'NVIDIA Overlay' -ErrorAction SilentlyContinue) }
}

function Get-KProcessosNaGpuDedicada {
    # Contadores de GPU por processo; a GPU NVIDIA é a que tem motor "OFA" (Optical Flow) ou "VR"
    $motores = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction SilentlyContinue |
               ForEach-Object {
                   if ($_.Name -match 'pid_(\d+)_luid_(0x\w+?_0x\w+?)_phys_\d+_eng_\d+_engtype_(\w*)') {
                       [pscustomobject]@{ Pid = [int]$Matches[1]; Luid = $Matches[2]; Tipo = $Matches[3] }
                   }
               }
    $luid = ($motores | Where-Object { $_.Tipo -match '^(OFA|VR)' } | Select-Object -First 1).Luid
    if (-not $luid) { return @() }
    $pids = $motores | Where-Object Luid -eq $luid | Select-Object -ExpandProperty Pid -Unique
    foreach ($p in $pids) {
        $proc = Get-Process -Id $p -ErrorAction SilentlyContinue
        if ($proc -and $proc.Name -notin 'System', 'Idle') { $proc.Name }
    }
}

# Serviços em segundo plano conhecidos por gastar bateria/acordar a GPU sem necessidade.
# Alvo: Manual (inicia quando um app pedir) ou Disabled (quando o fabricante religa sozinho mesmo em manual).
function Get-KServicosGastoes {
    @(
        [pscustomobject]@{ Nome = 'PresentMonSharedService'; Alvo = 'Manual';   Motivo = 'Telemetria de FPS da Intel; fica com a GPU dedicada aberta' }
        [pscustomobject]@{ Nome = 'ESRV_SVC_QUEENCREEK';     Alvo = 'Disabled'; Motivo = 'Coleta de uso da Intel (SUR/Driver Assistant); acorda a CPU, costuma travar e religa sozinho em manual' }
        # O SurSvc abre o esrv.exe por conta própria mesmo com o serviço acima desativado
        [pscustomobject]@{ Nome = 'SystemUsageReportSvc_QUEENCREEK'; Alvo = 'Disabled'; Motivo = 'Relatório de uso da Intel (SUR); reabre o esrv.exe mesmo com o Energy Server desativado' }
        [pscustomobject]@{ Nome = 'USER_ESRV_SVC_QUEENCREEK'; Alvo = 'Disabled'; Motivo = 'A mesma coleta da Intel, na conta do usuário' }
        [pscustomobject]@{ Nome = 'IntelCollectorService';   Alvo = 'Disabled'; Motivo = 'Coletor de uso que veio no lugar do SUR nos apps novos da Intel' }
        [pscustomobject]@{ Nome = 'IntelTelemetryAgent';     Alvo = 'Disabled'; Motivo = 'Telemetria dos apps da Intel' }
        # O Driver Assistant continua funcionando quando você abre; só não fica procurando atualização o dia todo
        [pscustomobject]@{ Nome = 'DSAService';              Alvo = 'Manual';   Motivo = 'Intel Driver Assistant sempre ligado; o K-Bench já procura drivers' }
        [pscustomobject]@{ Nome = 'DSAUpdateService';        Alvo = 'Manual';   Motivo = 'Atualizador do Intel Driver Assistant' }
    )
}

# ── Análise de 60 s (powercfg /energy) ─────────────────────────
# O HTML tem classes fixas (error/warning/info-log-entry, detail-name), então dá pra ler em qualquer idioma.
function Get-KUltimaAnaliseEnergia {
    Get-ChildItem $KB.LogDir -Filter '*_energia_*.html' -ErrorAction SilentlyContinue |
        Where-Object LastWriteTime -gt (Get-Date).AddDays(-7) |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

function Read-KAnaliseEnergia {
    param([Parameter(Mandatory)][string]$Arquivo)
    $h = [IO.File]::ReadAllText($Arquivo)
    $re = '<div class="log-entry">\s*<div class="\s*(\w+)-log-entry\s*">\s*<div class="log-entry-header">(.*?)</div>(.*?)</div>\s*</div>\s*</div>'
    foreach ($m in [regex]::Matches($h, $re, 'Singleline')) {
        $vals = @([regex]::Matches($m.Groups[3].Value, '<span class="detail-name">.*?</span></td>\s*<td>(.*?)</td>', 'Singleline') |
                  ForEach-Object { [Net.WebUtility]::HtmlDecode($_.Groups[1].Value).Trim() })
        $tipo = 'Outro'; $caminho = $null; $disp = $null
        if ($vals.Count -ge 3 -and $vals[0] -match '^\d+$' -and $vals[1] -match '^\d+$' -and $vals[2] -match '\.exe$') {
            $tipo = 'Timer'; $caminho = $vals[2]
        } elseif ($vals | Where-Object { $_ -match '^USB\\VID_' }) {
            $tipo = 'USB'; $disp = $vals | Where-Object { $_ -match '^USB\\VID_' } | Select-Object -First 1
        }
        [pscustomobject]@{
            Severidade = $m.Groups[1].Value; Titulo = [Net.WebUtility]::HtmlDecode($m.Groups[2].Value).Trim()
            Tipo = $tipo; Caminho = $caminho; Dispositivo = $disp; Valores = $vals
        }
    }
}

# Processos que pedem timer de 1 ms (impedem a CPU de entrar em repouso profundo), ligados a serviço ou tarefa de logon
function Get-KAgentesTimer {
    $arq = Get-KUltimaAnaliseEnergia
    if (-not $arq) { return $null }
    $timers = @(Read-KAnaliseEnergia $arq.FullName | Where-Object Tipo -eq 'Timer' | Sort-Object Caminho -Unique |
                Where-Object { (Split-Path $_.Caminho -Leaf) -notin 'powershell.exe', 'pwsh.exe', 'dwm.exe', 'audiodg.exe', 'svchost.exe' })
    $exes = @($timers | ForEach-Object { Split-Path $_.Caminho -Leaf } | Sort-Object -Unique)
    $servicos = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue
    $tarefas  = @(Get-KTarefasTerceiros)
    $agentes = foreach ($exe in $exes) {
        $nomeBase = [IO.Path]::GetFileNameWithoutExtension($exe)
        $svc = @($servicos | Where-Object { $_.PathName -match [regex]::Escape($exe) })
        $tsk = @($tarefas | Where-Object { ($_.Acoes.Execute -join ' ') -match [regex]::Escape($nomeBase) })
        $caminho = if ($svc) { ($svc[0].PathName -replace '^"([^"]+)".*$', '$1' -replace '^(\S+\.exe).*$', '$1') }
        if (-not $caminho) { $caminho = (Get-Process -Name $nomeBase -ErrorAction SilentlyContinue | Select-Object -First 1).Path }
        $empresa = if ($caminho -and (Test-Path $caminho)) { (Get-Item $caminho).VersionInfo.CompanyName }
        [pscustomobject]@{
            Exe = $exe; Empresa = $empresa; Auxiliar = $false
            CaminhoAnalise = ($timers | Where-Object { (Split-Path $_.Caminho -Leaf) -eq $exe } | Select-Object -First 1).Caminho
            Servicos = @($svc | ForEach-Object { [pscustomobject]@{ Nome = $_.Name; Exibicao = $_.DisplayName; StartMode = $_.StartMode } })
            Tarefas  = @($tsk | ForEach-Object { [pscustomobject]@{ Caminho = $_.TaskPath; Nome = $_.TaskName; Estado = $_.Estado } })
            Corrigivel = [bool]($svc -or $tsk) -and ($empresa -notmatch 'Microsoft')
        }
    }
    # Auxiliares de usuário (ex.: AcerQAAgent\AQAUserPS.exe) são abertos pelo serviço: vão junto com ele
    $bases = @($agentes | Where-Object Corrigivel | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.Exe) })
    foreach ($a in $agentes | Where-Object { -not $_.Corrigivel }) {
        if ($bases | Where-Object { $a.CaminhoAnalise -match "\\$([regex]::Escape($_))\\" }) { $a.Auxiliar = $true }
    }
    [pscustomobject]@{ Arquivo = $arq.FullName; Data = $arq.LastWriteTime; Agentes = @($agentes) }
}

# Programas de fora que mudaram o plano ou o modo de energia: o Windows anota cada troca com o caminho de quem pediu
# (12 = plano, 51 = modo). Dois programas mandando na energia se desfazem, e o ajuste "não pega".
function Get-KQuemMudaEnergia([int]$Dias = 3) {
    Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-UserModePowerService'; Id = 12, 51; StartTime = (Get-Date).AddDays(-$Dias) } -ErrorAction SilentlyContinue |
        ForEach-Object { [pscustomobject]@{ Exe = Select-KExeEnergia $_.Message; Data = $_.TimeCreated } } | Where-Object Exe |
        Group-Object Exe | ForEach-Object { [pscustomobject]@{ Exe = $_.Name; Nome = [IO.Path]::GetFileNameWithoutExtension($_.Name); Vezes = $_.Count; Ultima = ($_.Group | Sort-Object Data | Select-Object -Last 1).Data } }
}

# O caminho do programa na mensagem (em qualquer idioma); vazio se for do próprio Windows, de driver ou do K-Bench
function Select-KExeEnergia([string]$Mensagem) {
    if ($Mensagem -notmatch '([A-Za-z]:\\[^\r\n]+?\.exe)') { return }
    $exe = $Matches[1]
    if ($exe -notlike "$env:SystemRoot\*" -and $exe -notmatch 'K-?Bench') { $exe }
}

# ── Diagnóstico ────────────────────────────────────────────────
function Get-KDiagBateriaEnergia {
    $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $bat) {
        return New-KAchado 'Bateria' 'Bateria' Info 'Nenhuma bateria encontrada (desktop?)'
    }
    $achados = New-Object System.Collections.Generic.List[object]
    $add = { param($a) if ($a) { $achados.Add($a) } }
    $naTomada = $bat.BatteryStatus -ne 1

    # Relatório do Windows
    $xml = Get-KRelatorioBateriaXml
    $ns = $null
    if ($xml) {
        $ns = New-Object Xml.XmlNamespaceManager $xml.NameTable
        $ns.AddNamespace('b', 'http://schemas.microsoft.com/battery/2012')
        $b = $xml.BatteryReport.Batteries.Battery | Select-Object -First 1

        # 1. Saúde
        $design = [double]$b.DesignCapacity; $full = [double]$b.FullChargeCapacity
        if ($design -gt 0) {
            $saude = [math]::Round($full / $design * 100)
            $st = if ($saude -lt 60) { 'Critico' } elseif ($saude -lt 80) { 'Atencao' } else { 'OK' }
            $rec = if ($st -ne 'OK') { 'A bateria perdeu capacidade de verdade; só a troca recupera autonomia.' }
            & $add (New-KAchado 'Bateria' 'Saúde' $st ("{0}% da capacidade original ({1:N1} de {2:N1} Wh) | {3} ciclos" -f $saude, ($full / 1000), ($design / 1000), $b.CycleCount) $rec)
        }

        # 2. Limite de carga: Acer = estado real na BIOS; outros = deduz pelo histórico (fica parada em ~60/80% na tomada)
        $acer = Get-KLimiteCarga
        if ($acer -and $acer.TemLimite) {
            $det = "Limite de 80%: $(if ($acer.LimiteAtivo) { 'ligado' } else { 'desligado' })$(if ($acer.Calibrando) { ' | calibração em andamento' })"
            & $add (New-KAchado 'Bateria' 'Limite de carga (Acer)' Info $det $(if ($acer.LimiteAtivo) { 'Liga/desliga na aba Bateria do K-Bench (sem app da Acer). Com ele sempre ligado o medidor da % se perde: faça uma calibração por mês ou carregue até 100% de vez em quando.' }))
        }
        $usos = @($xml.BatteryReport.RecentUsage.UsageEntry)
        $pctAc = @($usos | Where-Object { $_.Ac -eq '1' -and [double]$_.FullChargeCapacity -gt 0 } |
                   ForEach-Object { [math]::Round([double]$_.ChargeCapacity / [double]$_.FullChargeCapacity * 100) })
        if ($pctAc.Count -ge 5) {
            $max = ($pctAc | Measure-Object -Maximum).Maximum
            $noTeto = @($pctAc | Where-Object { $_ -ge $max - 1 }).Count
            if ($max -le 85 -and $noTeto -ge 3 -and -not ($acer -and $acer.TemLimite)) {
                & $add (New-KAchado 'Bateria' 'Limite de carga' Info "Ativo: na tomada a carga para em ~$max%" `
                    "Protege a bateria (bom pra quem usa mais na tomada), mas a autonomia útil cai ~$(100 - $max)%. Se precisar de carga total, desative no app do fabricante (ex.: NitroSense/Acer Care Center, Lenovo Vantage) antes de sair.")
            }
        }

        # 3. Consumo real na bateria (W) a partir das descargas registradas
        $watts = New-Object System.Collections.Generic.List[double]
        $wattsDepois = New-Object System.Collections.Generic.List[double]
        $marco = Get-KMarcoCorrecoes
        foreach ($d in @($xml.BatteryReport.EnergyDrains.Drain)) {
            $ini = [datetime]$d.StartTimestamp
            $h = ([datetime]$d.EndTimestamp - $ini).TotalHours
            $e = [double]$d.StartChargeCapacity - [double]$d.EndChargeCapacity
            if ($h -lt (10 / 60) -or $h -gt 12 -or $e -le 0) { continue }
            $w = $e / 1000 / $h
            if ($w -lt 2) { continue }   # abaixo de 2 W não é uso real (hibernado/desligado contado como "ativo")
            $watts.Add($w)
            if ($marco -and $ini -ge $marco) { $wattsDepois.Add($w) }
        }
        # Antes x depois das correções do K-Bench
        if ($marco) {
            $wattsAntes = @($watts | Select-Object -First ($watts.Count - $wattsDepois.Count))
            if ($wattsDepois.Count -ge 2) {
                $mD = Get-KMediana $wattsDepois.ToArray()
                $mA = if ($wattsAntes.Count) { Get-KMediana $wattsAntes } else { 0 }
                $dif = if ($mA -gt 0) { [math]::Round(($mD - $mA) / $mA * 100) } else { $null }
                $st = if ($mD -gt 11) { 'Atencao' } else { 'OK' }
                & $add (New-KAchado 'Energia' 'Consumo depois das correções' $st ("{0:N1} W em {1} descargas desde {2:dd/MM}{3}" -f $mD, $wattsDepois.Count, $marco, $(if ($null -ne $dif) { " (antes: {0:N1} W, {1}{2}%)" -f $mA, $(if ($dif -gt 0) { '+' }), $dif })))
            } else {
                & $add (New-KAchado 'Energia' 'Consumo depois das correções' Info ("Correções aplicadas em {0:dd/MM HH:mm}; ainda há {1} descarga(s) na bateria depois disso" -f $marco, $wattsDepois.Count) 'Use alguns dias na bateria (30 min ou mais de cada vez) e rode o diagnóstico de novo pra comparar.')
            }
        }
        if ($watts.Count -ge 2) {
            $med = Get-KMediana $watts.ToArray()
            $min = ($watts | Measure-Object -Minimum).Minimum; $max = ($watts | Measure-Object -Maximum).Maximum
            $autonomia = if ($med -gt 0) { [math]::Round($full / 1000 / $med, 1) }
            $st = if ($med -gt 18) { 'Critico' } elseif ($med -gt 11) { 'Atencao' } else { 'OK' }
            $det = "Mediana {0:N1} W (mín {1:N1} W, máx {2:N1} W) em {3} descargas → ~{4} h com carga total" -f $med, $min, $max, $watts.Count, $autonomia
            if ($acer -and $acer.LimiteAtivo -and $autonomia) { $det += " (~{0:N1} h saindo dos 80% do limite de carga)" -f ($autonomia * 0.8) }
            $rec = @()
            if ($st -ne 'OK') { $rec += 'Consumo alto pra uso leve (o normal pra notebook Intel H em repouso é ~6-10 W). Aplique as correções de turbo/modo de energia e veja os processos e a GPU abaixo.' }
            if ($max -gt 2.5 * $min) { $rec += 'O consumo varia muito entre usos: é isso que faz a estimativa de tempo "ficar louca".' }
            & $add (New-KAchado 'Energia' 'Consumo na bateria' $st $det ($rec -join ' '))
        }

        # 4. Perda durante a suspensão (na bateria)
        $susp = @($usos | Where-Object { $_.EntryType -eq 'Suspend' -and $_.Ac -eq '0' -and [double]$_.Duration -ge 36000000000 })  # >= 1h
        if ($susp.Count) {
            $taxas = $susp | ForEach-Object {
                $h = [double]$_.Duration / 36000000000
                [double]$_.Discharge / [double]$_.FullChargeCapacity * 100 / $h
            }
            $taxa = [math]::Round((Get-KMediana @($taxas)), 2)
            $cs = $xml.BatteryReport.SystemInformation.ConnectedStandby -eq '1'
            $lim = if ($cs) { 2 } else { 1.2 }
            $st = if ($taxa -gt $lim * 2) { 'Critico' } elseif ($taxa -gt $lim) { 'Atencao' } else { 'OK' }
            $rec = if ($st -ne 'OK') { 'Perda alta dormindo: algo mantém o PC acordado. Impeça a rede e a USB de acordar o PC.' }
            & $add (New-KAchado 'Suspensão' 'Perda dormindo (bateria)' $st ("{0}%/h em {1} suspensões ({2})" -f $taxa, $susp.Count, $(if ($cs) { 'Modern Standby' } else { 'S3 clássico' })) $rec)
        }
    } else {
        & $add (New-KAchado 'Bateria' 'Relatório do Windows' Info 'powercfg /batteryreport falhou')
    }

    # 5. Desligamentos/suspensões que não terminaram (Kernel-Power 41 com o estado que estava em andamento)
    $estados = @{ '0' = 'em uso'; '4' = 'suspensão (S3)'; '5' = 'hibernação'; '6' = 'desligamento' }
    $kp = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = (Get-Date).AddDays(-30) } -ErrorAction SilentlyContinue |
            ForEach-Object {
                $d = @{}; ([xml]$_.ToXml()).Event.EventData.Data | ForEach-Object { $d[$_.Name] = $_.'#text' }
                [pscustomobject]@{ Data = $_.TimeCreated; Sleep = "$($d.SleepInProgress)"; Bug = "$($d.BugcheckCode)"; Botao = "$($d.PowerButtonTimestamp)" }
            })
    $fastStartup = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -ErrorAction SilentlyContinue).HiberbootEnabled -eq 1
    $marcoFs = Get-KMarcoCorrecoes -Id FastStartup
    $kpDepois = if ($marcoFs) { @($kp | Where-Object Data -gt $marcoFs) } else { $null }
    if ($marcoFs -and $kp.Count -and -not $kpDepois.Count) {
        $ultimo = ($kp | Sort-Object Data -Descending | Select-Object -First 1).Data
        & $add (New-KAchado 'Suspensão' 'Desligamentos incompletos' OK ("Nenhum desde a correção ({0:dd/MM}). Antes: {1} em 30 dias, o último em {2:dd/MM HH:mm}" -f $marcoFs, $kp.Count, $ultimo))
    } elseif ($kp.Count) {
        $grupos = $kp | Group-Object Sleep | ForEach-Object { "$($_.Count)x durante $(if ($estados[$_.Name]) { $estados[$_.Name] } else { "estado $($_.Name)" })" }
        $noDeslig = @($kp | Where-Object Sleep -eq '6').Count
        $noSono   = @($kp | Where-Object { $_.Sleep -in '4', '5' }).Count
        $rec = @()
        if ($noDeslig) { $rec += "O desligamento não está terminando$(if ($fastStartup) { ' (Inicialização Rápida ativa: o "desligar" na verdade hiberna o sistema)' }). O PC pode ficar ligado de tela apagada, esquentando e gastando bateria. Desative a Inicialização Rápida." }
        if ($noSono)   { $rec += 'Falha ao entrar/voltar da suspensão: geralmente driver de vídeo, chipset ou BIOS. Atualize-os.' }
        & $add (New-KAchado 'Suspensão' 'Desligamentos incompletos' Critico "$($kp.Count) em 30 dias: $($grupos -join ', ')" ($rec -join ' '))
    } else {
        & $add (New-KAchado 'Suspensão' 'Desligamentos incompletos' OK 'Nenhum em 30 dias')
    }
    if ($fastStartup) {
        & $add (New-KAchado 'Suspensão' 'Inicialização Rápida' $(if ($kp.Count) { 'Atencao' } else { 'Info' }) 'Ativa' `
            'Em notebook costuma causar desligamento incompleto, drivers em estado ruim após "desligar" e gasto escondido. Desative se houver problemas.')
    }

    # 6. Plano de energia na bateria. Tampa, suspender e hibernar são gosto de cada um: só mostra como está, sem recomendar
    $tampa = Get-KPowerSetting sub_buttons LIDACTION
    if ($tampa) {
        $acoes = @{ 0 = 'não faz nada'; 1 = 'suspende'; 2 = 'hiberna'; 3 = 'desliga' }
        & $add (New-KAchado 'Plano de energia' 'Fechar a tampa' Info "Na bateria: $($acoes[[int]$tampa.DC]) | Na tomada: $($acoes[[int]$tampa.AC])")
    }
    $boost = Get-KPowerSetting sub_processor PERFBOOSTMODE
    if ($boost) {
        $nomes = @{ 0 = 'desativado'; 1 = 'ativado'; 2 = 'agressivo'; 3 = 'eficiente'; 4 = 'eficiente agressivo'; 5 = 'agressivo garantido'; 6 = 'eficiente agressivo garantido' }
        $st = if ($boost.DC -in 1, 2, 5, 6) { 'Atencao' } else { 'OK' }
        $rec = if ($st -ne 'OK') { 'Turbo agressivo na bateria faz o processador disparar de frequência à toa: esquenta e drena. Na bateria, turbo desligado rende muito mais autonomia.' }
        & $add (New-KAchado 'Plano de energia' 'Turbo do processador' $st "Na bateria: $($nomes[[int]$boost.DC]) | Na tomada: $($nomes[[int]$boost.AC])" $rec)
    }
    $epp = Get-KPowerSetting sub_processor PERFEPP
    if ($epp) {
        $st = if ($epp.DC -lt 70) { 'Atencao' } else { 'OK' }
        $rec = if ($st -ne 'OK') { 'Preferência do processador puxada pra desempenho na bateria. Pra economia, use 70 ou mais.' }
        & $add (New-KAchado 'Plano de energia' 'Preferência de energia (EPP)' $st "Na bateria: $($epp.DC) | Na tomada: $($epp.AC)  (0 = desempenho, 100 = economia)" $rec)
    }
    $ov = Get-KOverlayEnergia
    $st = if ($ov.DC -eq (Get-KGuidEficiencia)) { 'OK' } else { 'Atencao' }
    $rec = if ($st -ne 'OK') { 'Na bateria, o modo "Melhor eficiência energética" (Configurações > Energia) reduz o consumo sem você precisar lembrar.' }
    & $add (New-KAchado 'Plano de energia' 'Modo de energia' $st "Na bateria: $(Get-KNomeOverlay $ov.DC) | Na tomada: $(Get-KNomeOverlay $ov.AC)" $rec)

    $susp = Get-KPowerSetting sub_sleep STANDBYIDLE
    $hib  = Get-KPowerSetting sub_sleep HIBERNATEIDLE
    $hibOn = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name HibernateEnabled -ErrorAction SilentlyContinue).HibernateEnabled -eq 1
    if ($susp -and $hib) {
        $fmt = { param($s) if ($s -eq 0) { 'nunca' } else { "$([math]::Round($s / 60)) min" } }
        & $add (New-KAchado 'Plano de energia' 'Suspender / hibernar (bateria)' Info "Suspender: $(& $fmt $susp.DC) | Hibernar: $(if ($hibOn) { & $fmt $hib.DC } else { 'hibernação desativada' })")
    }
    $tela = Get-KPowerSetting sub_video VIDEOIDLE
    if ($tela -and ($tela.DC -eq 0 -or $tela.DC -gt 600)) {
        & $add (New-KAchado 'Plano de energia' 'Tela apaga (bateria)' Atencao "Na bateria: $(if ($tela.DC -eq 0) { 'nunca' } else { "$([math]::Round($tela.DC / 60)) min" })" `
            'A tela é o maior consumo depois do processador. Na bateria, 5 min parado já é suficiente.')
    }
    $wake = Get-KPowerSetting sub_sleep RTCWAKE
    if ($wake -and $wake.DC -ne 0) {
        & $add (New-KAchado 'Plano de energia' 'Timers de ativação' Atencao 'Permitidos na bateria' 'Tarefas (Windows Update, manutenção) podem acordar o notebook na mochila. Desative na bateria.')
    }

    # 6b. Na tomada: o que ainda segura o desempenho
    $presos = @(Get-KCorrecoesEnergia | Where-Object { (Get-KCenarioCorrecao $_.Id) -eq 'Tomada' -and (Test-KCorrecaoNecessaria $_) } | ForEach-Object Nome)
    & $add (New-KAchado 'Plano de energia' 'Desempenho na tomada' $(if ($presos) { 'Atencao' } else { 'OK' }) $(if ($presos) { "Dá pra render mais. Falta: $($presos -join ', ')" } else { 'Liberado: modo, processador, placa e USB sem economia' }) `
        $(if ($presos) { 'Com o carregador ligado não há motivo pra economizar. Aplique em Correções, no grupo Na tomada; a bateria não muda.' }))

    $outros = @(Get-KQuemMudaEnergia | Where-Object { Test-Path -LiteralPath $_.Exe })   # apagado não atrapalha mais
    if ($outros) {
        & $add (New-KAchado 'Plano de energia' 'Outro programa muda a energia' Atencao (($outros | ForEach-Object { "$($_.Nome) ($($_.Vezes)x, a última em $($_.Ultima.ToString('dd/MM HH:mm')))" }) -join ', ') `
            'Ele troca o plano ou o modo de energia por conta própria e pode desfazer as correções. Escolha um dos dois pra mandar na energia.')
    }

    # 7. Quem acorda o PC
    $armados = @(powercfg.exe /devicequery wake_armed 2>$null | Where-Object { $_ -and $_ -notmatch '^\s*$|^NONE$|^NENHUM' })
    if ($armados) {
        $rede = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $armados -contains $_.InterfaceDescription }).InterfaceDescription
        $st = if ($rede) { 'Atencao' } else { 'Info' }
        $rec = if ($rede) { 'A placa de rede pode acordar o notebook sozinha (Wake-on-LAN). Raramente é necessário em notebook.' }
        & $add (New-KAchado 'Suspensão' 'Dispositivos que acordam o PC' $st ($armados -join ', ') $rec)
    }
    $wakes = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Power-Troubleshooter'; Id = 1; StartTime = (Get-Date).AddDays(-14) } -ErrorAction SilentlyContinue |
               ForEach-Object { $d = @{}; ([xml]$_.ToXml()).Event.EventData.Data | ForEach-Object { $d[$_.Name] = $_.'#text' }; $d.WakeSourceText } |
               Where-Object { $_ })
    if ($wakes) {
        & $add (New-KAchado 'Suspensão' 'Origens de ativação (14 dias)' Info (($wakes | Group-Object | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) ($($_.Count)x)" }) -join ', '))
    }

    # 8. GPU dedicada
    $gpu = Get-KGpuDedicada
    if ($gpu) {
        # Uma foto só engana: ela dorme e acorda. São 10 em 5 s, antes de ler os contadores (que podem acordá-la)
        $n = 0; for ($i = 0; $i -lt 10; $i++) { if (Test-KGpuAcordada $gpu.Id) { $n++ }; Start-Sleep -Milliseconds 400 }
        $gpu.Acordada = $n -ge 3
        $procs = @(Get-KProcessosNaGpuDedicada | Sort-Object -Unique)
        # Monitor ligado na saída da placa dedicada: ela não pode dormir, e fechar programas não resolve
        $monitor = Test-KMonitorNaDedicada $gpu.Id
        $fantasma = $gpu.Acordada -and -not $monitor -and (Test-KTelaFantasma $gpu)
        $det = "$($gpu.Nome): $(if ($n -eq 10) { 'ACORDADA o tempo todo' } elseif ($n) { "acordada em $($n * 10)% do tempo (devia dormir)" } else { 'dormindo' })$(if ($procs) { " | processos usando: $($procs -join ', ')" })"
        $st = if ($gpu.Acordada -and -not $naTomada) { 'Critico' } elseif ($procs) { 'Atencao' } else { 'OK' }
        if ($monitor) { $det = "$($gpu.Nome): acordada porque há um monitor ligado nela"; $st = if ($naTomada) { 'Info' } else { 'Atencao' } }
        $rec = if ($monitor) { 'Normal na tomada. A saída de vídeo desse monitor passa pela placa dedicada: enquanto ele estiver ligado ela não dorme (+5 a 15 W). Na bateria, desconecte o monitor.' } elseif ($fantasma) { 'Um monitor foi usado nela e já saiu, mas o Windows ainda guarda essa tela, e isso pode estar segurando a placa. Reinicie o PC sem o monitor e analise de novo.' } elseif ($procs) { 'Cada processo com a GPU dedicada aberta pode mantê-la acordada (+5 a 15 W). Feche-os na bateria ou configure-os pra usar a GPU integrada (Configurações > Sistema > Tela > Elementos gráficos).' }
        & $add (New-KAchado 'GPU' 'GPU dedicada' $st $det $rec)
        if (Test-KOverclockNvidia) {
            & $add (New-KAchado 'GPU' 'Ajuste automático da NVIDIA (overclock)' $(if ($naTomada) { 'Atencao' } else { 'Critico' }) 'Ligado: pode impedir a placa de dormir na bateria (num Nitro V15, 24 W com ele e 9 W sem)' `
                'Com o carregador ligado, abra NVIDIA App > Sistema > Desempenho, clique em Restaurar e desligue o Ajuste automático. Na bateria o botão fica cinza. O ganho dele em jogo é pequeno.')
        }
        $ovn = Get-KOverlayNvidia
        if ($ovn -and $ovn.Ligada) {
            & $add (New-KAchado 'GPU' 'Sobreposição da NVIDIA (Alt+Z)' Info "Ligada: abre no login e fica rodando$(if ($ovn.Aberta) { ' (aberta agora)' })" `
                'Se você não grava jogo pelo Alt+Z, a correção "Sobreposição da NVIDIA desligada" desliga essa opção do NVIDIA App, com desfazer. Sozinha ela pode não bastar pra placa dormir.')
        }
    }
    $pref = Get-ItemProperty 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -ErrorAction SilentlyContinue
    if ($pref) {
        $alto = @($pref.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' -and "$($_.Value)" -match 'GpuPreference=2' } | ForEach-Object { Split-Path $_.Name -Leaf })
        if ($alto) { & $add (New-KAchado 'GPU' 'Apps forçados na GPU dedicada' Info ($alto -join ', ') 'Normal pra jogos; se for app comum (navegador, Discord), volte pra "Deixar o Windows decidir".') }
    }

    # 9. Serviços que gastam à toa
    $gastoes = Get-KServicosGastoes | ForEach-Object {
        $s = Get-Service $_.Nome -ErrorAction SilentlyContinue
        if ($s -and "$($s.StartType)" -ne 'Disabled' -and ("$($s.StartType)" -ne $_.Alvo -or $s.Status -eq 'Running')) { "$($s.DisplayName) ($($_.Motivo))" }
    }
    if ($gastoes) { & $add (New-KAchado 'Processos' 'Serviços que gastam à toa' Atencao ($gastoes -join ' | ') 'Podem ficar em manual/desativados sem perder nada importante (correção disponível).') }

    # 9b. Quem impede a CPU de dormir (timer de 1 ms) e USB que não suspende, pela última Análise de 60 s
    $ag = Get-KAgentesTimer
    if (-not $ag) {
        & $add (New-KAchado 'Processos' 'Quem impede a CPU de dormir' Info 'Ainda não analisado' 'Rode a "Análise de 60 s" (de preferência na bateria e sem usar o PC) pra ver quais programas não deixam o processador repousar.')
    } else {
        $ruins = @($ag.Agentes | Where-Object Corrigivel | Where-Object { ($_.Servicos | Where-Object StartMode -eq 'Auto') -or ($_.Tarefas | Where-Object Estado -ne 'Disabled') })
        $outros = @($ag.Agentes | Where-Object { -not $_.Corrigivel -and -not $_.Auxiliar } | ForEach-Object Exe)
        if ($ruins) {
            & $add (New-KAchado 'Processos' 'Quem impede a CPU de dormir' Critico ("Pedem timer de 1 ms o tempo todo: {0} (análise de {1:dd/MM HH:mm})" -f ((@($ruins) + @($ag.Agentes | Where-Object Auxiliar) | ForEach-Object { $_.Exe }) -join ', '), $ag.Data) `
                'Com timer de 1 ms o processador acorda 1000x por segundo e não entra em repouso profundo: gasta e esquenta parado. A correção "Agentes que impedem a CPU de dormir" coloca esses serviços em manual (com desfazer).')
        } else {
            & $add (New-KAchado 'Processos' 'Quem impede a CPU de dormir' $(if ($outros) { 'Info' } else { 'OK' }) $(if ($outros) { "Sem agentes de fabricante; pedem timer: $($outros -join ', ') (análise de $($ag.Data.ToString('dd/MM HH:mm')))" } else { 'Ninguém segurando o timer na última análise' }) `
                $(if ($outros) { 'Navegador tocando vídeo/áudio e jogos pedem timer enquanto estão abertos; é normal.' }))
        }
        $usb = @(Read-KAnaliseEnergia $ag.Arquivo | Where-Object Tipo -eq 'USB' | ForEach-Object Dispositivo | Sort-Object -Unique)
        if ($usb -and -not $naTomada) {   # na tomada, USB acordada é o que se quer
            $nomes = foreach ($u in $usb) {
                $id = ($u -split '\\')[0..1] -join '\'
                $dev = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object InstanceId -like "$id*" | Select-Object -First 1
                if ($dev) { "$($dev.FriendlyName) ($id)" }   # a lista é da última análise: o que já foi desconectado não conta
            }
            if ($nomes) { & $add (New-KAchado 'Energia' 'USB que não suspende' Atencao ($nomes -join ', ') `
                'Esse dispositivo impede o USB de economizar energia (comum em receptor de teclado/mouse sem fio). Na bateria, desconecte o receptor se não estiver usando.') }
        }
    }

    # 10. Quem está usando CPU agora (amostra de 5 s)
    $a = @{}; Get-Process | ForEach-Object { $a[$_.Id] = $_.CPU }
    Start-Sleep -Seconds 5
    $nucleos = [Environment]::ProcessorCount
    $top = Get-Process | Where-Object { $a.ContainsKey($_.Id) -and $_.Name -ne 'Idle' } | ForEach-Object {
               [pscustomobject]@{ Nome = $_.Name; Pct = (($_.CPU - $a[$_.Id]) / 5 / $nucleos * 100) } } |
           Group-Object Nome | ForEach-Object { [pscustomobject]@{ Nome = $_.Name; Pct = ($_.Group | Measure-Object Pct -Sum).Sum } } |
           Sort-Object Pct -Descending | Where-Object Pct -ge 1 | Select-Object -First 6
    if ($top) {
        $tot = ($top | Measure-Object Pct -Sum).Sum
        $st = if ($tot -gt 15) { 'Atencao' } else { 'Info' }
        $rec = if ($st -ne 'OK') { 'CPU ocupada em repouso impede o processador de dormir. Feche ou desative o que não precisa.' }
        & $add (New-KAchado 'Processos' 'Usando CPU agora' $st (($top | ForEach-Object { '{0} {1:N1}%' -f $_.Nome, $_.Pct }) -join ', ') $(if ($st -eq 'Atencao') { $rec }))
    }

    & $add (New-KAchado 'Bateria' 'Fonte de energia' Info $(if ($naTomada) { "Na tomada ($($bat.EstimatedChargeRemaining)%). Pra medir consumo de verdade, analise de novo na bateria." } else { "Na bateria ($($bat.EstimatedChargeRemaining)%)" }))
    $achados.ToArray()   # um por um no pipeline; quem chama usa @(...)
}

# ── Correções ──────────────────────────────────────────────────
# Dois cenários: 'Tomada' (AC, desempenho máximo) e 'Bateria' (DC, economia). Os valores ficam gravados no plano do
# Windows, que troca de um pro outro sozinho ao ligar ou tirar o carregador: nada do K-Bench precisa ficar rodando.
# 'Geral' vale nos dois. Tipo 'power': ajustes do plano, com o valor anterior salvo pra desfazer.
function Get-KCorrecoesEnergia {
    $max = Get-KGuidDesempenho
    @(
        [pscustomobject]@{ Id = 'TomadaModo'; Nome = 'Modo "Melhor desempenho" na tomada'; Tipo = 'overlay'; Fonte = 'AC'; Modo = $max; Ajustes = @()
            Descricao = 'Ao ligar o carregador, o Windows entra sozinho no modo de energia mais rápido.' }
        [pscustomobject]@{ Id = 'TomadaCpu'; Nome = 'Processador solto na tomada'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_processor'; Set = 'PERFBOOSTMODE'; AC = 2 }, @{ Sub = 'sub_processor'; Set = 'PERFEPP'; AC = 0 }, @{ Sub = 'sub_processor'; Set = 'PERFEPP1'; AC = 0 },
                        @{ Sub = 'sub_processor'; Set = 'PERFEPP'; AC = 0; Esquema = $max }, @{ Sub = 'sub_processor'; Set = 'PERFEPP1'; AC = 0; Esquema = $max },
                        @{ Sub = 'sub_processor'; Set = 'CPMINCORES'; AC = 100 }, @{ Sub = 'sub_processor'; Set = 'SYSCOOLPOL'; AC = 1 })
            Descricao = 'Turbo agressivo, prioridade total pra velocidade e nenhum núcleo estacionado: os valores do plano Alto Desempenho, só com o carregador. Esquenta mais e a ventoinha aparece mais.' }
        [pscustomobject]@{ Id = 'TomadaPlaca'; Nome = 'PCIe, Wi-Fi e vídeo Intel sem economia na tomada'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_pciexpress'; Set = 'ASPM'; AC = 0 }, @{ Sub = 'sub_wifi'; Set = 'WIFI'; AC = 0 }, @{ Sub = 'sub_intel'; Set = 'INTEL'; AC = 2 })
            Descricao = 'SSD, placa de vídeo e rede respondem sem esperar o link acordar. Na bateria a economia continua.' }
        # Suspensão da USB, link USB 3 (SSD externo, hub) e disco parado. Os receptores e controles HID não precisam de ajuste por
        # aparelho: sem a suspensão do plano, o Windows não adormece nem o hub nem o que está nele.
        [pscustomobject]@{ Id = 'TomadaUsb'; Nome = 'USB, hub e SSD externo sempre acordados na tomada'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_usb'; Set = 'USBSUSPEND'; AC = 0 }, @{ Sub = 'sub_usb'; Set = 'USB3LINK'; AC = 0 }, @{ Sub = 'sub_disk'; Set = 'DISKIDLE'; AC = 0 })
            Descricao = 'Nenhuma porta (tipo A ou C), receptor, controle ou disco externo dorme com o carregador ligado. Pra jogo no SSD externo e periférico no hub.' }
        [pscustomobject]@{ Id = 'Tampa'; Nome = 'Fechar a tampa suspende (bateria)'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_buttons'; Set = 'LIDACTION'; DC = 1 })
            Descricao = 'Na bateria, fechar a tampa coloca o notebook pra dormir. Na tomada continua como está (útil com monitor externo).' }
        [pscustomobject]@{ Id = 'FastStartup'; Nome = 'Desativar Inicialização Rápida'; Tipo = 'faststartup'; Ajustes = @()
            Descricao = 'O "Desligar" passa a desligar de verdade. Resolve desligamento incompleto, drivers em estado ruim e gasto escondido. O boot fica alguns segundos mais lento.' }
        [pscustomobject]@{ Id = 'Agentes'; Nome = 'Agentes que impedem a CPU de dormir'; Tipo = 'agentes'; Ajustes = @()
            Descricao = 'Serviços e tarefas de fabricante que pedem timer de 1 ms o tempo todo (vistos na Análise de 60 s). Ficam em manual/desativados. Se algum atalho ou recurso do app do fabricante parar, desligue esta correção.' }
        [pscustomobject]@{ Id = 'Turbo'; Nome = 'Turbo desligado na bateria'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_processor'; Set = 'PERFBOOSTMODE'; DC = 0 })
            Descricao = 'Maior ganho de autonomia e temperatura em notebook Intel/AMD de alto desempenho. Na tomada o turbo continua normal.' }
        [pscustomobject]@{ Id = 'Epp'; Nome = 'Processador priorizando economia (bateria)'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_processor'; Set = 'PERFEPP'; DC = 70 }, @{ Sub = 'sub_processor'; Set = 'PERFEPP1'; DC = 70 })
            Descricao = 'Preferência de energia (EPP) em 70 na bateria: o processador sobe de frequência só quando precisa.' }
        [pscustomobject]@{ Id = 'ModoEficiencia'; Nome = 'Modo "Melhor eficiência" na bateria'; Tipo = 'overlay'; Fonte = 'DC'; Modo = (Get-KGuidEficiencia); Ajustes = @()
            Descricao = 'Ao tirar da tomada, o Windows entra sozinho no modo de energia mais econômico.' }
        [pscustomobject]@{ Id = 'Tela'; Nome = 'Tela apaga após 5 min parado (bateria)'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_video'; Set = 'VIDEOIDLE'; DC = 300 })
            Descricao = 'A tela é o que mais gasta depois do processador. Na tomada continua como está.' }
        [pscustomobject]@{ Id = 'Hibernar'; Nome = 'Hibernar após 1 h dormindo (bateria)'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_sleep'; Set = 'HIBERNATEIDLE'; DC = 3600 })
            Descricao = 'Se ficar suspenso na bateria por 1 h, hiberna (consumo zero). Evita chegar com bateria zerada. Ativa a hibernação se estiver desligada.' }
        [pscustomobject]@{ Id = 'Suspender'; Nome = 'Suspender após 15 min parado (bateria)'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_sleep'; Set = 'STANDBYIDLE'; DC = 900 })
            Descricao = 'Dorme sozinho se esquecido ligado na bateria.' }
        [pscustomobject]@{ Id = 'WakeTimers'; Nome = 'Sem timers de ativação na bateria'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_sleep'; Set = 'RTCWAKE'; DC = 0 })
            Descricao = 'Tarefas agendadas não acordam o notebook na mochila.' }
        [pscustomobject]@{ Id = 'Aspm'; Nome = 'Economia do PCIe (bateria)'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_pciexpress'; Set = 'ASPM'; DC = 2 })
            Descricao = 'Link PCIe em economia máxima na bateria.' }
        [pscustomobject]@{ Id = 'UsbBateria'; Nome = 'USB, hub e SSD externo econômicos na bateria'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_usb'; Set = 'USBSUSPEND'; DC = 1 }, @{ Sub = 'sub_usb'; Set = 'USB3LINK'; DC = 3 }, @{ Sub = 'sub_disk'; Set = 'DISKIDLE'; DC = 300 })
            Descricao = 'O que está parado na USB dorme, o link USB 3 economiza ao máximo e o disco externo descansa após 5 min sem uso. Acorda sozinho quando você usa.' }
        [pscustomobject]@{ Id = 'VideoWifi'; Nome = 'Vídeo Intel e Wi-Fi econômicos (bateria)'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_wifi'; Set = 'WIFI'; DC = 2 }, @{ Sub = 'sub_intel'; Set = 'INTEL'; DC = 0 })
            Descricao = 'O vídeo integrado prioriza autonomia e o Wi-Fi cochila entre os pacotes. Na tomada voltam ao máximo.' }
        [pscustomobject]@{ Id = 'Economizador'; Nome = 'Economia de energia automática em 30%'; Tipo = 'power'
            Ajustes = @(@{ Sub = 'sub_energysaver'; Set = 'ESBATTTHRESHOLD'; DC = 30 })
            Descricao = 'Com a bateria em 30%, o Windows baixa o brilho e segura os apps em segundo plano, e volta ao normal no carregador.' }
        [pscustomobject]@{ Id = 'PotenciaAcer'; Nome = 'Potência da Acer troca com o carregador'; Tipo = 'acer'; Ajustes = @()
            Descricao = 'Na tomada, perfil Desempenho da BIOS; na bateria, Econômico com ventoinhas automáticas. Faz o papel do NitroSense, sem programa aberto.' }
        [pscustomobject]@{ Id = 'WakeRede'; Nome = 'Rede não acorda o PC'; Tipo = 'wakerede'; Ajustes = @()
            Descricao = 'Impede que a placa de rede acorde o notebook (Wake-on-LAN).' }
        [pscustomobject]@{ Id = 'Servicos'; Nome = 'Serviços da Intel que gastam à toa'; Tipo = 'servicos'; Ajustes = @()
            Descricao = 'Telemetria da Intel desativada (Energy Server, coletor de uso, agente de telemetria); PresentMon e Driver Assistant em manual. Vídeo, som e Wi-Fi não dependem deles.' }
        [pscustomobject]@{ Id = 'GpuDorme'; Nome = 'Sobreposição da NVIDIA desligada (Alt+Z)'; Tipo = 'gpudorme'; Ajustes = @()
            Descricao = 'Desliga a opção "Sobreposição NVIDIA" do NVIDIA App (Alt+Z, gravação de tela), um programa a menos em segundo plano, e põe o app na GPU integrada. Os jogos e o driver não mudam. Se você grava jogo pelo Alt+Z, não use.' }
    )
}

# Gosto de cada um, não correção: nunca é recomendada, contada nem religada. Só muda se a pessoa ligar o interruptor.
function Test-KPreferenciaEnergia([string]$Id) { $Id -in 'Tampa', 'Suspender', 'Hibernar' }

# Em qual cenário a correção entra na tela
function Get-KCenarioCorrecao([string]$Id) {
    if (Test-KPreferenciaEnergia $Id) { 'Preferencia' } elseif ($Id -like 'Tomada*') { 'Tomada' } elseif ($Id -in 'FastStartup', 'Agentes', 'WakeRede', 'Servicos', 'GpuDorme', 'PotenciaAcer') { 'Geral' } else { 'Bateria' }
}

# O ajuste já está no alvo? $Valor = leitura atual (AC e DC). Quem já economiza (ou rende) mais que o alvo também serve.
function Test-KAjusteNoAlvo([string]$Id, $Ajuste, $Valor) {
    if ($null -ne $Ajuste.AC -and $Valor.AC -ne $Ajuste.AC) { return $false }
    if ($null -eq $Ajuste.DC) { return $true }
    switch ($Id) {
        'Hibernar'     { $Valor.DC -ne 0 -and $Valor.DC -le 7200 }
        'Suspender'    { $Valor.DC -ne 0 -and $Valor.DC -le 1800 }
        'Tela'         { $Valor.DC -ne 0 -and $Valor.DC -le 600 }
        'Epp'          { $Valor.DC -ge 70 }
        'UsbBateria'   { if ($Ajuste.Set -eq 'DISKIDLE') { $Valor.DC -ne 0 -and $Valor.DC -le 300 } else { $Valor.DC -eq $Ajuste.DC } }
        'Economizador' { $Valor.DC -ge 20 }
        'VideoWifi'    { if ($Ajuste.Set -eq 'WIFI') { $Valor.DC -ge 2 } else { $Valor.DC -eq $Ajuste.DC } }
        default        { $Valor.DC -eq $Ajuste.DC }
    }
}

function Get-KEstadoEnergia {
    $arq = Join-Path $KB.Raiz 'estado\energia.json'
    $h = @{}
    if (Test-Path $arq) {
        try {
            (Get-Content $arq -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value }
        } catch {}
    }
    $h
}

function Save-KEstadoEnergia([hashtable]$Estado) {
    $dir = Join-Path $KB.Raiz 'estado'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $dir 'energia.json'), ($Estado | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false))
}

# Correções que o técnico desligou de propósito: deixam de ser recomendadas (até ele ligar de novo)
function Get-KCorrecoesIgnoradas {
    $arq = Join-Path $KB.Raiz 'estado\energia-ignoradas.json'
    # ConvertFrom-Json no PS 5.1 devolve o array inteiro como um objeto só: o ForEach desmonta
    if (Test-Path $arq) { try { Get-Content $arq -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ } } catch {} }
}

function Set-KCorrecaoIgnorada {
    param([Parameter(Mandatory)][string]$Id, [bool]$Ignorar = $true)
    $lista = [Collections.Generic.List[string]]@(Get-KCorrecoesIgnoradas | Where-Object { $_ -ne $Id })
    if ($Ignorar) { $lista.Add($Id) }
    $dir = Join-Path $KB.Raiz 'estado'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $dir 'energia-ignoradas.json'), (ConvertTo-Json @($lista) -Compress), (New-Object Text.UTF8Encoding $false))
}

# Data da primeira correção aplicada (marco pra comparar antes/depois)
function Get-KMarcoCorrecoes {
    param([string]$Id)
    $e = Get-KEstadoEnergia
    $datas = foreach ($k in $e.Keys) { if (-not $Id -or $k -eq $Id) { try { [datetime]$e[$k].Data } catch {} } }
    $datas | Sort-Object | Select-Object -First 1
}

# A correção ainda é necessária? (olha o estado REAL do Windows, não só o que o K-Bench registrou)
function Test-KCorrecaoNecessaria {
    param([Parameter(Mandatory)]$Correcao)
    $c = $Correcao
    switch ($c.Tipo) {
        'power' {
            $p = $false
            foreach ($a in $c.Ajustes) {
                $v = Get-KPowerSetting $a.Sub $a.Set -Esquema $a.Esquema
                if ($v -and -not (Test-KAjusteNoAlvo $c.Id $a $v)) { $p = $true }
            }
            if ($c.Id -eq 'Hibernar' -and (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name HibernateEnabled -ErrorAction SilentlyContinue).HibernateEnabled -ne 1) { $p = $true }
            $p
        }
        'faststartup' { (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -ErrorAction SilentlyContinue).HiberbootEnabled -eq 1 }
        'overlay'     { (Get-KOverlayEnergia).($c.Fonte) -ne $c.Modo }
        'acer'        { (Test-KAcerPotencia) -and -not (Test-KTrocaPotencia) }
        'wakerede'    {
            $armados = @(powercfg.exe /devicequery wake_armed 2>$null)
            [bool](Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $armados -contains $_.InterfaceDescription })
        }
        'servicos'    {
            [bool](Get-KServicosGastoes | Where-Object {
                $s = Get-Service $_.Nome -ErrorAction SilentlyContinue
                $s -and "$($s.StartType)" -ne $_.Alvo -and -not ($_.Alvo -eq 'Manual' -and "$($s.StartType)" -eq 'Disabled')
            })
        }
        'gpudorme'    { $o = Get-KOverlayNvidia; [bool]($o -and ($o.Ligada -or $o.SemPreferencia)) }
        'agentes'     {
            $ag = Get-KAgentesTimer
            [bool]($ag -and ($ag.Agentes | Where-Object Corrigivel | Where-Object {
                ($_.Servicos | Where-Object StartMode -eq 'Auto') -or ($_.Tarefas | Where-Object Estado -ne 'Disabled')
            }))
        }
    }
}

# Situação de cada correção: precisa? já está? foi aplicada pelo K-Bench? pegou de verdade?
function Get-KSituacaoCorrecoes {
    $estado = Get-KEstadoEnergia
    $ignoradas = @(Get-KCorrecoesIgnoradas)
    $temBateria = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    foreach ($c in Get-KCorrecoesEnergia) {
        $precisa  = [bool](Test-KCorrecaoNecessaria $c)
        $aplicada = $estado.ContainsKey($c.Id)
        $situacao = if ($aplicada -and $precisa -and $c.Tipo -in 'servicos', 'agentes', 'gpudorme') { 'Incompleta' } elseif ($aplicada -and $precisa) { 'Não pegou' } elseif ($aplicada) { 'Aplicada pelo K-Bench' } elseif ($precisa) { 'Recomendada' } else { 'Já está OK' }
        if ($c.Id -eq 'Agentes' -and -not $aplicada -and -not $precisa -and -not (Get-KUltimaAnaliseEnergia)) { $situacao = 'Rode a Análise de 60 s' }
        # Preferência mudada no Windows depois de ligada aqui: vale a escolha da pessoa, não é "não pegou"
        if ($precisa -and (Test-KPreferenciaEnergia $c.Id)) { $situacao = 'Opcional'; $precisa = $false; $aplicada = $false }
        if ($situacao -eq 'Recomendada' -and $ignoradas -contains $c.Id) { $situacao = 'Ignorada'; $precisa = $false }
        # Peça que este PC não tem (vídeo Intel, por exemplo): só some se nenhum ajuste da correção existir aqui
        if (-not $aplicada -and -not $precisa -and $c.Tipo -eq 'power' -and -not @($c.Ajustes | Where-Object { Get-KPowerSetting $_.Sub $_.Set -Esquema $_.Esquema }).Count) { $situacao = 'Não se aplica' }
        if ($c.Tipo -eq 'acer' -and -not $aplicada -and -not (Test-KAcerPotencia)) { $situacao = 'Não se aplica' }
        [pscustomobject]@{
            Id = $c.Id; Nome = $c.Nome; Descricao = $c.Descricao; Cenario = Get-KCenarioCorrecao $c.Id
            Recomendada = [bool]($precisa -and $temBateria)
            Aplicada = $aplicada
            Situacao = $situacao
        }
    }
}

# O valor gravado num modo de energia só entra em uso quando o modo é ligado de novo
function Update-KModoEnergia {
    try { $o = Get-KOverlayEnergia; Set-KOverlayEnergia AC $o.AC; Set-KOverlayEnergia DC $o.DC } catch { Write-KLog "Modo de energia: $($_.Exception.Message)" Detalhe }
}

function Invoke-KCorrecaoEnergia {
    param([Parameter(Mandatory)][string]$Id)
    $c = Get-KCorrecoesEnergia | Where-Object Id -eq $Id
    if (-not $c) { Write-KLog "Correção desconhecida: $Id" Erro; return }
    $estado = Get-KEstadoEnergia
    $reaplicar = $estado.ContainsKey($Id)
    if ($reaplicar -and -not (Test-KCorrecaoNecessaria $c)) { Write-KLog "$($c.Nome): já aplicada" Info; return }

    # Ao reaplicar, mantém o "antes" original (é ele que o desfazer precisa). Na preferência, vale o que a pessoa tinha agora.
    $antes = @{ Data = (Get-Date).ToString('s') }; $falhou = @()
    try {
        switch ($c.Tipo) {
            'power' {
                $antes.Ajustes = @(foreach ($a in $c.Ajustes) {
                    $v = Get-KPowerSetting $a.Sub $a.Set -Esquema $a.Esquema
                    if (-not $v) { continue }   # este PC não tem
                    $h = @{ Sub = $a.Sub; Set = $a.Set; Esquema = $a.Esquema }
                    if ($null -ne $a.AC) { $h.AC = $v.AC }
                    if ($null -ne $a.DC) { $h.DC = $v.DC }
                    $h
                })
                if (-not $antes.Ajustes) { throw 'este PC não tem nenhum desses ajustes' }
                if ($Id -eq 'Hibernar') {
                    $antes.HibernateEnabled = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name HibernateEnabled -ErrorAction SilentlyContinue).HibernateEnabled
                    if ($antes.HibernateEnabled -ne 1) { powercfg.exe /hibernate on | Out-Null }
                }
                foreach ($a in $c.Ajustes) {
                    $v = Get-KPowerSetting $a.Sub $a.Set -Esquema $a.Esquema
                    if (-not $v -or (Test-KAjusteNoAlvo $Id $a $v)) { continue }
                    Set-KPowerSetting $a.Sub $a.Set -AC $a.AC -DC $a.DC -Esquema $a.Esquema
                    # Confere lendo de volta: política ou app do fabricante pode desfazer na hora
                    $d = Get-KPowerSetting $a.Sub $a.Set -Esquema $a.Esquema
                    if (Test-KAjusteNoAlvo $Id $a $d) { Write-KLog "$($a.Set): $(if ($null -ne $a.AC) { "tomada $($v.AC) → $($d.AC)" } else { "bateria $($v.DC) → $($d.DC)" })" Detalhe } else { $falhou += $a.Set }
                }
                Update-KModoEnergia
            }
            'faststartup' {
                $k = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
                $antes.HiberbootEnabled = (Get-ItemProperty $k -Name HiberbootEnabled -ErrorAction SilentlyContinue).HiberbootEnabled
                Set-ItemProperty $k -Name HiberbootEnabled -Value 0 -Type DWord
            }
            'overlay' {
                $antes.Overlay = (Get-KOverlayEnergia).($c.Fonte)
                Set-KOverlayEnergia $c.Fonte $c.Modo
                if ((Get-KOverlayEnergia).($c.Fonte) -ne $c.Modo) { throw 'o Windows não aceitou o modo de energia' }
            }
            'acer' { $antes.Perfil = Enable-KTrocaPotencia }
            'wakerede' {
                $armados = @(powercfg.exe /devicequery wake_armed 2>$null)
                $rede = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $armados -contains $_.InterfaceDescription }).InterfaceDescription
                foreach ($r in $rede) { powercfg.exe /devicedisablewake "$r" | Out-Null; Write-KLog "Wake desativado: $r" Detalhe }
                $antes.Dispositivos = $rede
            }
            'servicos' {
                $antes.Servicos = @(foreach ($s in Get-KServicosGastoes) {
                    $svc = Get-Service $s.Nome -ErrorAction SilentlyContinue
                    if (-not $svc -or "$($svc.StartType)" -eq $s.Alvo) { continue }
                    try {
                        Set-Service $s.Nome -StartupType $s.Alvo -ErrorAction Stop
                        Stop-Service $s.Nome -Force -ErrorAction SilentlyContinue
                        @{ Nome = $s.Nome; StartType = "$($svc.StartType)" }
                        Write-KLog "$($svc.DisplayName): $(if ($s.Alvo -eq 'Disabled') { 'desativado' } else { 'manual' })" Detalhe
                    } catch { Write-KLog "$($svc.DisplayName): não foi possível alterar ($($_.Exception.Message))" Aviso }
                })
                if ($reaplicar) {   # serviço novo na lista, ou que o fabricante religou: vale o "antes" mais antigo
                    $ja = @($estado[$Id].Servicos | Where-Object { $_ })
                    $antes.Servicos = $ja + @($antes.Servicos | Where-Object { $_.Nome -notin @($ja | ForEach-Object Nome) })
                }
            }
            'gpudorme' {
                $o = Get-KOverlayNvidia
                if (-not $o) { throw 'NVIDIA App não encontrado' }
                $k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
                $antes.Prefs = @(foreach ($e in $o.SemPreferencia) { $v = Get-KValorReg $k $e; @{ Exe = $e; Valor = $(if ($v.Existe) { "$($v.Valor)" } else { $null }) }; Set-KValorReg $k $e 'GpuPreference=1;' 'String' })
                $antes.OverlayLigada = $o.Ligada
                if ($o.Ligada) {
                    # Com o serviço parado, pra ele não regravar o valor antigo; volta em seguida e já lê o novo
                    $rodando = (Get-Service NvContainerLocalSystem -ErrorAction SilentlyContinue).Status -eq 'Running'
                    if ($rodando) { Stop-Service NvContainerLocalSystem -Force -ErrorAction SilentlyContinue }
                    try {
                        Get-Process 'NVIDIA Overlay' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                        Set-KOverlayNvidia $false
                    } finally { if ($rodando) { Start-Service NvContainerLocalSystem -ErrorAction SilentlyContinue } }
                    Write-KLog 'Opção "Sobreposição NVIDIA" do NVIDIA App: desligada' Detalhe
                }
                if ($reaplicar) {
                    $antes.Prefs = @($estado[$Id].Prefs) + $antes.Prefs
                    $antes.Servicos = @($estado[$Id].Servicos)   # até a 1.5.0 de teste, o serviço ia pra manual
                    $antes.OverlayLigada = [bool]($estado[$Id].OverlayLigada -or $antes.OverlayLigada)
                }
            }
            'agentes' {
                $ag = Get-KAgentesTimer
                if (-not $ag) { throw 'rode a Análise de 60 s primeiro (é ela que mostra quem impede a CPU de dormir)' }
                $antes.Servicos = @(); $antes.Tarefas = @()
                foreach ($a in $ag.Agentes | Where-Object Corrigivel) {
                    foreach ($s in $a.Servicos | Where-Object StartMode -eq 'Auto') {
                        try {
                            Set-Service $s.Nome -StartupType Manual -ErrorAction Stop
                            Stop-Service $s.Nome -Force -ErrorAction SilentlyContinue
                            $antes.Servicos += @{ Nome = $s.Nome; StartType = 'Automatic' }
                            Write-KLog "$($s.Exibicao): manual" Detalhe
                        } catch { Write-KLog "$($s.Exibicao): não foi possível alterar ($($_.Exception.Message))" Aviso }
                    }
                    foreach ($t in $a.Tarefas | Where-Object Estado -ne 'Disabled') {
                        try {
                            Disable-ScheduledTask -TaskPath $t.Caminho -TaskName $t.Nome -ErrorAction Stop | Out-Null
                            $antes.Tarefas += @{ Caminho = $t.Caminho; Nome = $t.Nome }
                            Write-KLog "Tarefa desativada: $($t.Nome)" Detalhe
                        } catch { Write-KLog "Tarefa $($t.Nome): $($_.Exception.Message)" Aviso }
                    }
                }
                foreach ($a in $ag.Agentes | Where-Object { $_.Corrigivel -or $_.Auxiliar }) {
                    Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($a.Exe)) -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                }
                if ($reaplicar) {   # junta com o que já tinha sido desativado antes
                    $antes.Servicos = @($estado[$Id].Servicos) + $antes.Servicos
                    $antes.Tarefas  = @($estado[$Id].Tarefas) + $antes.Tarefas
                }
                if (-not ($antes.Servicos + $antes.Tarefas)) { throw 'nenhum serviço ou tarefa pra desativar' }
            }
        }
        if ($reaplicar -and $c.Tipo -notin 'agentes', 'servicos', 'gpudorme' -and -not (Test-KPreferenciaEnergia $Id)) { $antes = $estado[$Id] }
        $estado[$Id] = $antes
        Save-KEstadoEnergia $estado
        if ((Get-KCorrecoesIgnoradas) -contains $Id) { Set-KCorrecaoIgnorada $Id $false }
        if ($falhou) { Write-KLog "$($c.Nome): o Windows não manteve $($falhou -join ', ')" Aviso } else { Write-KLog "$($c.Nome): aplicada" OK }
        if ($Id -eq 'FastStartup') { Write-KLog 'Vale a partir do próximo desligamento.' Detalhe }
    } catch {
        Write-KLog "$($c.Nome): falhou - $($_.Exception.Message)" Erro
    }
}

function Undo-KCorrecaoEnergia {
    param([Parameter(Mandatory)][string]$Id)
    $c = Get-KCorrecoesEnergia | Where-Object Id -eq $Id
    $estado = Get-KEstadoEnergia
    if (-not $estado.ContainsKey($Id)) { Write-KLog "$($c.Nome): não foi aplicada pelo K-Bench, nada a desfazer" Aviso; return }
    $antes = $estado[$Id]
    try {
        switch ($c.Tipo) {
            'power' {
                foreach ($a in @($antes.Ajustes)) { if ($a) { Set-KPowerSetting $a.Sub $a.Set -AC $a.AC -DC $a.DC -Esquema $a.Esquema } }
                Update-KModoEnergia
                if ($Id -eq 'Hibernar' -and $null -ne $antes.HibernateEnabled -and $antes.HibernateEnabled -ne 1) { powercfg.exe /hibernate off | Out-Null }
            }
            'faststartup' {
                $v = if ($null -ne $antes.HiberbootEnabled) { $antes.HiberbootEnabled } else { 1 }
                Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -Value $v -Type DWord
            }
            'overlay'  { Set-KOverlayEnergia $c.Fonte "$($antes.Overlay)" }
            'acer'     { Unregister-KTrocaPotencia; if ($antes.Perfil -and -not (Set-KPerfilAcer $antes.Perfil)) { throw 'a troca foi desligada, mas o perfil anterior não voltou' } }
            'wakerede' { foreach ($r in @($antes.Dispositivos)) { if ($r) { powercfg.exe /deviceenablewake "$r" | Out-Null } } }
            { $_ -in 'servicos', 'agentes', 'gpudorme' } {
                foreach ($p in @($antes.Prefs)) { if ($p) { Set-KValorReg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $p.Exe $(if ($p.Valor -is [string]) { $p.Valor } else { $null }) 'String' } }
                if ($c.Tipo -eq 'gpudorme' -and $antes.OverlayLigada) { Set-KOverlayNvidia $true; Write-KLog 'A sobreposição volta ao reiniciar o PC ou abrir o NVIDIA App.' Detalhe }
                foreach ($s in @($antes.Servicos)) {
                    if (-not $s) { continue }
                    Set-Service $s.Nome -StartupType $s.StartType -ErrorAction SilentlyContinue
                    Start-Service $s.Nome -ErrorAction SilentlyContinue
                }
                foreach ($t in @($antes.Tarefas)) {
                    if ($t) { Enable-ScheduledTask -TaskPath $t.Caminho -TaskName $t.Nome -ErrorAction SilentlyContinue | Out-Null }
                }
            }
        }
        $estado.Remove($Id)
        Save-KEstadoEnergia $estado
        Write-KLog "$($c.Nome): desfeita" OK
    } catch {
        Write-KLog "$($c.Nome): falhou ao desfazer - $($_.Exception.Message)" Erro
    }
}

# ── Ferramentas ────────────────────────────────────────────────
function Invoke-KAnaliseEnergia {
    param([int]$Segundos = 60)
    Write-KLog "Análise de eficiência energética ($Segundos s)" Titulo
    Write-KLog 'Deixe o notebook parado, de preferência na bateria e com os apps de sempre abertos.' Detalhe
    New-Item -ItemType Directory -Path $KB.LogDir -Force | Out-Null
    $arq = Join-Path $KB.LogDir ("$($env:COMPUTERNAME)_energia_{0}.html" -f (Get-Date -Format 'yyyy-MM-dd_HHmm'))
    $r = Invoke-KNativo powercfg.exe '/energy', '/output', "`"$arq`"", '/duration', $Segundos -SemLog
    if (Test-Path $arq) { Write-KLog "Relatório: $arq" OK; $arq }
    else { Write-KLog "powercfg /energy falhou (código $($r.Codigo))" Erro }
}

function Export-KRelatorioBateriaWindows {
    New-Item -ItemType Directory -Path $KB.LogDir -Force | Out-Null
    $arq = Join-Path $KB.LogDir ("$($env:COMPUTERNAME)_bateria_{0}.html" -f (Get-Date -Format 'yyyy-MM-dd_HHmm'))
    powercfg.exe /batteryreport /output "$arq" 2>$null | Out-Null
    if (Test-Path $arq) { $arq }
}

function Get-KDiagnosticoBateria {
    Write-KLog 'Bateria e energia' Titulo
    Write-KProgresso 'Bateria' 'Analisando (leva ~10 s)'
    $achados = @(Get-KDiagBateriaEnergia)
    $ordem = @{ Critico = 0; Atencao = 1; Info = 2; OK = 3 }
    foreach ($a in $achados | Sort-Object { $ordem[$_.Status] }) {
        $nivel = @{ Critico = 'Erro'; Atencao = 'Aviso'; Info = 'Info'; OK = 'OK' }[$a.Status]
        Write-KLog "$($a.Item): $($a.Detalhe)" $nivel
        if ($a.Recomendacao) { Write-KLog "→ $($a.Recomendacao)" Detalhe }
    }
    , $achados
}
