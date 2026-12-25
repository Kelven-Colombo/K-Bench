# ============================================================
#  Potência e ventoinhas dos Acer Nitro/Predator sem NitroSense.
#  Classe WMI da BIOS root\wmi\AcerGamingFunction ({7A4DDFE7-5B5D-40B4-8595-4408E0CC7F56}); números dos comandos e
#  dos perfis conforme o driver acer-wmi do Linux. O byte baixo da resposta é o código de erro (0 = aceito).
#  Só grava em modelo que está na lista daquele driver e depois de ler um perfil conhecido. Rotação fixa escolhida
#  à mão fica de fora de propósito: baixa demais, ela impede a ventoinha de reagir ao calor.
# ============================================================

# Função, e não variável do arquivo: nas tarefas em segundo plano só as funções existem, e uma lista vazia aceitaria tudo
function Get-KModelosAcerPotencia { '^(Nitro (AN16-41|AN16-51|AN515-58|ANV15-51|ANV16-71)|Predator (PHN16-7[123]|PH16-7[12]|PH18-71|PT14-51))$' }

function Get-KPerfisAcer {
    @(
        [pscustomobject]@{ Id = 'Eco'; Valor = 6; Nome = 'Econômico' }
        [pscustomobject]@{ Id = 'Silencioso'; Valor = 0; Nome = 'Silencioso' }
        [pscustomobject]@{ Id = 'Equilibrado'; Valor = 1; Nome = 'Equilibrado' }
        [pscustomobject]@{ Id = 'Desempenho'; Valor = 4; Nome = 'Desempenho' }
        [pscustomobject]@{ Id = 'Turbo'; Valor = 5; Nome = 'Turbo' }
    )
}

function Test-KAcerPotencia {
    $b = 'HKLM:\HARDWARE\DESCRIPTION\System\BIOS'
    "$((Get-KValorReg $b 'SystemManufacturer').Valor)" -match 'Acer' -and "$((Get-KValorReg $b 'SystemProductName').Valor)".Trim() -match (Get-KModelosAcerPotencia)
}

function Invoke-KAcerGaming([string]$Metodo, [uint64]$Valor) {
    if (-not $script:KAcerGaming) { $script:KAcerGaming = Get-CimInstance -Namespace root\wmi -ClassName AcerGamingFunction -ErrorAction Stop | Select-Object -First 1 }
    if (-not $script:KAcerGaming) { throw 'a BIOS não expõe o controle de potência' }
    $v = if ($Metodo -like 'Set*') { $Valor } else { [uint32]$Valor }
    $r = [uint64](Invoke-CimMethod -InputObject $script:KAcerGaming -MethodName $Metodo -Arguments @{ gmInput = $v } -ErrorAction Stop).gmOutput
    if ($r -band 0xFF) { throw "a BIOS recusou (código $($r -band 0xFF))" }
    $r
}

# Perfil, ventoinhas, temperaturas e rotação. $null se este PC não tem o controle (ou sem administrador).
function Get-KPotenciaAcer {
    if (-not (Test-KAcerPotencia)) { return $null }
    try { $p = ((Invoke-KAcerGaming GetGamingMiscSetting 0x0B) -shr 8) -band 0xFF } catch { Write-KLog "Potência Acer: $($_.Exception.Message)" Detalhe; return $null }
    $sensor = { param($n) try { [int](((Invoke-KAcerGaming GetGamingSysInfo (1 -bor ($n -shl 8))) -shr 8) -band 0xFFFF) } catch { $null } }
    # Cada ventoinha responde num lugar diferente: processador nos bits 8-9, placa de vídeo nos 14-15
    $modos = @(foreach ($f in @(1, 8), @(8, 14)) { try { [int](((Invoke-KAcerGaming GetGamingFanBehavior $f[0]) -shr $f[1]) -band 3) } catch { 0 } })
    [pscustomobject]@{
        Perfil      = (Get-KPerfisAcer | Where-Object Valor -eq $p).Id   # vazio = valor desconhecido: não grava
        Valor       = [int]$p
        Ventoinhas  = if ($modos[0] -eq 1 -and $modos[1] -eq 1) { 'Auto' } elseif ($modos[0] -eq 2 -and $modos[1] -eq 2) { 'Max' } else { '' }
        TempCpu = & $sensor 1; TempGpu = & $sensor 10; RpmCpu = & $sensor 2; RpmGpu = & $sensor 6
    }
}

function Set-KPerfilAcer {
    param([Parameter(Mandatory)][ValidateSet('Eco', 'Silencioso', 'Equilibrado', 'Desempenho', 'Turbo')][string]$Perfil)
    try {
        $s = Get-KPotenciaAcer
        if (-not $s -or -not $s.Perfil) { throw 'este PC não tem um controle de potência conhecido (ou falta administrador)' }
        $p = Get-KPerfisAcer | Where-Object Id -eq $Perfil
        [void](Invoke-KAcerGaming SetGamingMiscSetting (0x0B -bor ($p.Valor -shl 8)))
        $d = Get-KPotenciaAcer
        if ($d.Perfil -ne $Perfil) { throw "a BIOS aceitou, mas ficou em $($d.Perfil)" }
        Write-KLog "Perfil de potência: $($s.Perfil) → $Perfil" OK
        $true
    } catch { Write-KLog "Perfil de potência $Perfil`: $($_.Exception.Message)" Erro; $false }
}

function Set-KVentoinhasAcer {
    param([Parameter(Mandatory)][ValidateSet('Auto', 'Max')][string]$Modo)
    try {
        $s = Get-KPotenciaAcer
        if (-not $s -or -not $s.Perfil) { throw 'este PC não tem um controle de ventoinhas conhecido (ou falta administrador)' }
        # 9 = as duas ventoinhas; 1 = automático e 2 = máximo, em bits 16 e 22
        $m = if ($Modo -eq 'Max') { 2 } else { 1 }
        [void](Invoke-KAcerGaming SetGamingFanBehavior (9 -bor ($m -shl 16) -bor ($m -shl 22)))
        if ((Get-KPotenciaAcer).Ventoinhas -ne $Modo) { throw 'a BIOS aceitou, mas o modo não mudou' }
        Write-KLog "Ventoinhas: $(if ($Modo -eq 'Max') { 'no máximo' } else { 'automáticas' })" OK
        $true
    } catch { Write-KLog "Ventoinhas: $($_.Exception.Message)" Erro; $false }
}

# ── Troca sozinha com o carregador ─────────────────────────────
# A BIOS guarda um perfil só, sem separar tomada e bateria. Uma tarefa do Windows roda por um instante quando o
# carregador entra ou sai (evento 105 do Kernel-Power), ao ligar e ao acordar. O comando vai escrito na tarefa: ela
# roda como SYSTEM, e um arquivo solto poderia ser trocado por outro programa.
function Get-KNomeTarefaPotencia { 'K-Bench - Potencia Acer' }

function Get-KComandoPotenciaAcer {
    # Sem aspas duplas: vai inteiro dentro de -Command "..."
    "`$g = Get-CimInstance -Namespace root\wmi -ClassName AcerGamingFunction | Select-Object -First 1; " +
    "`$ac = @((Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus).PowerOnline) -contains `$true; " +
    "if (-not `$ac) { [void](Invoke-CimMethod -InputObject `$g -MethodName SetGamingFanBehavior -Arguments @{ gmInput = [uint64]0x410009 }) }; " +
    "foreach (`$p in `$(if (`$ac) { 4, 1 } else { 6, 1 })) { " +
    "`$r = Invoke-CimMethod -InputObject `$g -MethodName SetGamingMiscSetting -Arguments @{ gmInput = [uint64](11 + 256 * `$p) }; " +
    "if ((`$r.gmOutput -band 255) -eq 0) { break } }"
}

function Get-KXmlPotenciaAcer {
    $ev = { param($Fonte, $Id) "<EventTrigger><Enabled>true</Enabled><Subscription>&lt;QueryList&gt;&lt;Query Id=`"0`" Path=`"System`"&gt;&lt;Select Path=`"System`"&gt;*[System[Provider[@Name='$Fonte'] and EventID=$Id]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription><Delay>PT2S</Delay></EventTrigger>" }
    $arg = [Security.SecurityElement]::Escape("-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command `"$(Get-KComandoPotenciaAcer)`"")
    @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>K-Bench: perfil de potencia da BIOS Acer, Desempenho na tomada e Economico na bateria. Desfaca pelo K-Bench em Bateria e energia.</Description></RegistrationInfo>
  <Triggers>$(& $ev 'Microsoft-Windows-Kernel-Power' 105)$(& $ev 'Microsoft-Windows-Power-Troubleshooter' 1)<BootTrigger><Enabled>true</Enabled></BootTrigger></Triggers>
  <Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings><MultipleInstancesPolicy>Queue</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><StartWhenAvailable>true</StartWhenAvailable><ExecutionTimeLimit>PT1M</ExecutionTimeLimit><Enabled>true</Enabled></Settings>
  <Actions Context="Author"><Exec><Command>$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe</Command><Arguments>$arg</Arguments></Exec></Actions>
</Task>
"@
}

function Test-KTrocaPotencia { $t = Get-KTarefaAgendada (Get-KNomeTarefaPotencia); [bool]($t -and $t.Enabled) }
function Register-KTrocaPotencia { Register-ScheduledTask -TaskName (Get-KNomeTarefaPotencia) -Xml (Get-KXmlPotenciaAcer) -Force -ErrorAction Stop | Out-Null }
function Unregister-KTrocaPotencia { if (Get-KTarefaAgendada (Get-KNomeTarefaPotencia)) { Unregister-ScheduledTask -TaskName (Get-KNomeTarefaPotencia) -Confirm:$false -ErrorAction Stop } }

# Liga a troca automática e já aplica o perfil de agora. Devolve o perfil de antes, pro desfazer.
function Enable-KTrocaPotencia {
    $s = Get-KPotenciaAcer
    if (-not $s -or -not $s.Perfil) { throw 'a BIOS não devolveu um perfil de potência conhecido (ou falta administrador)' }
    # Primeiro o teste, com o mesmo comando da tarefa: se a BIOS não aceitar, nada fica agendado
    & ([scriptblock]::Create((Get-KComandoPotenciaAcer))) | Out-Null
    $d = Get-KPotenciaAcer
    if ($d.Perfil -notin 'Desempenho', 'Eco', 'Equilibrado') { throw "a BIOS não trocou de perfil (ficou em $($d.Perfil))" }
    Register-KTrocaPotencia
    Write-KLog "Perfil de potência: $($s.Perfil) → $($d.Perfil)" Detalhe
    $s.Perfil
}
