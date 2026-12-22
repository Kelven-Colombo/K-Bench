# ============================================================
#  Motor de tweaks (debloat + otimizações) com desfazer por ajuste.
#  Cada tweak = lista de ações declarativas. Ao aplicar, o valor anterior
#  de cada ação fica em C:\ProgramData\K-Bench\estado\tweaks.json.
#
#  Ações:
#    reg    K (caminho), N (nome; '' = valor padrão), V (valor; $null = remover), Tipo (DWord/String/QWord)
#    svc    N (serviço), V (Disabled/Manual/Automatic)
#    task   N (\Caminho\Nome da tarefa) -> fica desativada
#    appx   N (nome do pacote, aceita *) -> removido de todos os usuários e do provisionamento
#    feat   N (recurso opcional do Windows) -> desativado
#    script Teste / Aplicar / Desfazer (texto de scriptblock); Teste devolvendo $null = não se aplica aqui
#    Opcional = $true em qualquer ação: tenta, mas não conta na situação nem como erro (ex.: chave que o
#    Windows novo protege e que só complementa a ação principal)
#
#  Campos do ajuste além do nome/nível: Explorer (reinicia o Explorer), MinBuild, SoBateria / SemBateria
#  (só notebook / só PC sem bateria), Aviso (pede confirmação ao aplicar, mesmo não sendo Agressivo).
#
#  Ações reg em HKCU também vão pro usuário padrão (contas criadas depois) quando pedido.
# ============================================================

function Get-KNiveisTweak { @('Seguro', 'Recomendado', 'Agressivo', 'Preferência') }

# ── Registro ───────────────────────────────────────────────────
function Get-KValorReg {
    param([string]$K, [string]$N)
    # Pela API do .NET: o provedor HKLM:/HKCU: leva ~10 ms por valor, e a situação lê mais de cem
    $chave = Open-KReg ($K -replace '^HKLM:\\', 'HKEY_LOCAL_MACHINE\' -replace '^HKCU:\\', 'HKEY_CURRENT_USER\' -replace '^Registry::', '')
    if (-not $chave) { return [pscustomobject]@{ Existe = $false; Valor = $null; Tipo = $null } }
    try {
        if ($chave.GetValueNames() -notcontains $N) { return [pscustomobject]@{ Existe = $false; Valor = $null; Tipo = $null } }
        [pscustomobject]@{ Existe = $true; Valor = $chave.GetValue($N, $null, 'DoNotExpandEnvironmentNames'); Tipo = "$($chave.GetValueKind($N))" }
    } finally { $chave.Close() }
}

function Set-KValorReg {
    param([string]$K, [string]$N, $V, [string]$Tipo = 'DWord')
    if ($null -eq $V) {
        if (Test-Path -LiteralPath $K) { Remove-ItemProperty -LiteralPath $K -Name $N -ErrorAction SilentlyContinue }
        return
    }
    if (-not (Test-Path -LiteralPath $K)) { New-Item -Path $K -Force -ErrorAction Stop | Out-Null }
    $nome = if ($N -eq '') { '(default)' } else { $N }
    New-ItemProperty -LiteralPath $K -Name $nome -Value $V -PropertyType $Tipo -Force -ErrorAction Stop | Out-Null
}

# Usuário padrão (C:\Users\Default\NTUSER.DAT): carregado em HKU\KBench_Padrao enquanto aplica
function Mount-KHivePadrao {
    if (Test-Path 'Registry::HKEY_USERS\KBench_Padrao') { return $true }
    $arq = Join-Path $env:SystemDrive 'Users\Default\NTUSER.DAT'
    if (-not (Test-Path $arq)) { return $false }
    & reg.exe load 'HKU\KBench_Padrao' $arq 2>&1 | Out-Null
    $LASTEXITCODE -eq 0
}

function Dismount-KHivePadrao {
    if (-not (Test-Path 'Registry::HKEY_USERS\KBench_Padrao')) { return }
    [gc]::Collect(); [gc]::WaitForPendingFinalizers()
    for ($i = 0; $i -lt 5; $i++) {
        & reg.exe unload 'HKU\KBench_Padrao' 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { return }
        Start-Sleep -Milliseconds 500
    }
    Write-KLog 'Não consegui descarregar o registro do usuário padrão (fica pro próximo reinício)' Aviso
}

function ConvertTo-KCaminhoPadrao([string]$K) { $K -replace '^HKCU:\\', 'Registry::HKEY_USERS\KBench_Padrao\' }

# ── Serviços (pelo registro: guarda inclusive o "automático atrasado") ──
function Get-KInicioServico([string]$N) {
    $k = Open-KReg "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\$N"
    if (-not $k) { return $null }
    [pscustomobject]@{ Start = [int]$k.GetValue('Start', 0); Atrasado = [int]$k.GetValue('DelayedAutostart', 0) }
    $k.Close()
}

function Get-KCodigoInicio([string]$V) { @{ Automatic = 2; Manual = 3; Disabled = 4 }[$V] }

# Alguns serviços têm a chave protegida (só o TrustedInstaller escreve): aí vai pelo sc.exe, que passa pelo gerenciador de serviços
function Set-KInicioServico {
    param([string]$N, [int]$Start, [int]$Atrasado = 0)
    $k = "HKLM:\SYSTEM\CurrentControlSet\Services\$N"
    try {
        Set-ItemProperty $k -Name Start -Value $Start -Type DWord -ErrorAction Stop
        if ($Start -eq 2) { Set-ItemProperty $k -Name DelayedAutostart -Value $Atrasado -Type DWord -ErrorAction SilentlyContinue }
        elseif ((Get-ItemProperty $k -ErrorAction SilentlyContinue).DelayedAutostart) { Set-ItemProperty $k -Name DelayedAutostart -Value 0 -Type DWord -ErrorAction SilentlyContinue }
    } catch {
        $modo = switch ($Start) { 2 { if ($Atrasado) { 'delayed-auto' } else { 'auto' } } 3 { 'demand' } 4 { 'disabled' } default { 'demand' } }
        $saida = (& sc.exe config $N start= $modo 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { throw "serviço $N protegido pelo Windows ($saida)" }
    }
}

# ── Teste de uma ação: $true aplicado, $false não, $null não se aplica (item não existe) ──
function Test-KAcaoTweak {
    param($A, $Cache)
    switch ($A.T) {
        'reg' {
            $v = Get-KValorReg $A.K $A.N
            if ($null -eq $A.V) { return -not $v.Existe }
            return ($v.Existe -and "$($v.Valor)" -eq "$($A.V)")
        }
        'svc' {
            $s = Get-KInicioServico $A.N
            if (-not $s) { return $null }
            return ($s.Start -eq (Get-KCodigoInicio $A.V))
        }
        'task' {
            $t = Get-KTarefaAgendada $A.N $Cache
            if (-not $t) { return $null }
            return (-not $t.Enabled)
        }
        'appx' {
            $tem = @($Cache.Appx | Where-Object { $_.Name -like $A.N }).Count + @($Cache.Prov | Where-Object { $_.DisplayName -like $A.N }).Count
            if (-not $tem) { return $null }   # não está instalado: nada a fazer
            return $false
        }
        'feat' {
            # Sinal rápido pelos arquivos: sem eles o recurso não está ativo, e não precisa perguntar ao DISM (~2 s)
            $arq = @{ SMB1Protocol = "$env:SystemRoot\System32\drivers\mrxsmb10.sys"; MicrosoftWindowsPowerShellV2Root = "$env:SystemRoot\assembly\GAC_MSIL\System.Management.Automation\1.0.0.0__31bf3856ad364e35" }[$A.N]
            if ($arq -and -not (Test-Path -LiteralPath $arq)) { return $true }
            $f = try { Get-WindowsOptionalFeature -Online -FeatureName $A.N -ErrorAction Stop } catch { $null }
            if (-not $f) { return $null }   # não existe nesta versão (ou sem admin)
            return ("$($f.State)" -like 'Disabled*')
        }
        'script' {
            $v = & ([scriptblock]::Create($A.Teste))
            if ($null -eq $v) { return $null }
            return [bool]$v
        }
    }
}

# O ajuste vale neste PC? (versão do Windows, notebook ou não)
function Test-KTweakServe($Tweak, [int]$Build, [bool]$TemBateria) {
    if ($Tweak.MinBuild -and $Build -lt $Tweak.MinBuild) { return $false }
    if ($Tweak.SoBateria -and -not $TemBateria) { return $false }
    if ($Tweak.SemBateria -and $TemBateria) { return $false }
    $true
}

# Tarefa agendada pelo COM do Agendador: o Get-ScheduledTask leva ~1 s por tarefa
function Get-KTarefaAgendada([string]$N, $Cache) {
    try {
        if ($Cache -and $Cache.Agendador) { $s = $Cache.Agendador }
        else { $s = New-Object -ComObject Schedule.Service; $s.Connect(); if ($Cache) { $Cache.Agendador = $s } }
        $s.GetFolder('\').GetTask($N)
    } catch { $null }
}

# Lista de apps. -Rapido (só pra ver a situação): os provisionados vêm do registro, na hora; o DISM leva alguns
# segundos e só é preciso pra remover.
function New-KCacheTweaks([switch]$Rapido) {
    $appx = try { @(Get-AppxPackage -AllUsers -ErrorAction Stop | Select-Object Name, PackageFamilyName, PackageFullName) } catch { @(Get-AppxPackage | Select-Object Name, PackageFamilyName, PackageFullName) }
    if ($Rapido) {
        $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Applications')
        $prov = @(if ($k) { $k.GetSubKeyNames() | ForEach-Object { [pscustomobject]@{ DisplayName = ($_ -split '_')[0]; PackageName = $_ } }; $k.Close() })
        return @{ Appx = $appx; Prov = $prov }
    }
    $prov = try { @(Get-AppxProvisionedPackage -Online -ErrorAction Stop | Select-Object DisplayName, PackageName) } catch { @() }
    @{ Appx = $appx; Prov = $prov }
}

# ── Estado ─────────────────────────────────────────────────────
function Get-KEstadoTweaks {
    $arq = Join-Path $KB.Raiz 'estado\tweaks.json'
    $h = @{}
    if (Test-Path $arq) { try { (Get-Content $arq -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value } } catch {} }
    $h
}

function Save-KEstadoTweaks([hashtable]$Estado) {
    $dir = Join-Path $KB.Raiz 'estado'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $dir 'tweaks.json'), ($Estado | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding $false))
}

# ── Situação de cada tweak ─────────────────────────────────────
function Get-KSituacaoTweaks {
    $build = (Get-KWindows).Build
    $estado = Get-KEstadoTweaks
    $cache = New-KCacheTweaks -Rapido
    $bat = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    foreach ($t in Get-KTweaks) {
        $compativel = Test-KTweakServe $t $build $bat
        $r = if ($compativel) { @($t.Acoes | Where-Object { -not $_.Opcional } | ForEach-Object { try { Test-KAcaoTweak $_ $cache } catch { $null } }) } else { @() }
        $validos = @($r | Where-Object { $null -ne $_ })
        $ok = @($validos | Where-Object { $_ }).Count
        $peloKBench = $estado.ContainsKey($t.Id)
        $situacao =
            if (-not $compativel) { 'Não se aplica' }
            elseif (-not $validos.Count) { if ($peloKBench) { 'Aplicado pelo K-Bench' } else { 'Nada a fazer' } }
            elseif ($ok -eq $validos.Count) { if ($peloKBench) { 'Aplicado pelo K-Bench' } else { 'Já está assim' } }
            elseif ($peloKBench -and $estado[$t.Id].Erros) { 'Incompleto' }
            elseif ($peloKBench) { 'Revertido' }
            elseif ($ok) { 'Parcial' }
            else { 'Padrão do Windows' }
        [pscustomobject]@{
            Id = $t.Id; Nome = $t.Nome; Descricao = $t.Descricao; Categoria = $t.Categoria; Nivel = $t.Nivel
            Situacao = $situacao; PeloKBench = $peloKBench; Aviso = [bool]($t.Aviso -or $t.Nivel -eq 'Agressivo')
            Pendente = $situacao -in 'Revertido', 'Parcial', 'Padrão do Windows', 'Incompleto'
        }
    }
}

# ── Aplicar / desfazer ─────────────────────────────────────────
function Invoke-KAcaoTweak {
    param($A, [bool]$TodosUsuarios, $Cache)
    $antes = @{ T = $A.T }
    switch ($A.T) {
        'reg' {
            $alvos = @($A.K)
            if ($TodosUsuarios -and $A.K -like 'HKCU:\*' -and (Test-Path 'Registry::HKEY_USERS\KBench_Padrao')) { $alvos += ConvertTo-KCaminhoPadrao $A.K }
            # Cada alvo (esta conta / usuário padrão) só é mexido se ainda não estiver no valor
            $antes.Valores = @(foreach ($k in $alvos) {
                $v = Get-KValorReg $k $A.N
                $jaEsta = if ($null -eq $A.V) { -not $v.Existe } else { $v.Existe -and "$($v.Valor)" -eq "$($A.V)" }
                if ($jaEsta) { continue }
                Set-KValorReg $k $A.N $A.V $(if ($A.Tipo) { $A.Tipo } else { 'DWord' })
                @{ K = $k; N = $A.N; Existe = $v.Existe; Valor = $v.Valor; Tipo = $v.Tipo }
            })
            if (-not $antes.Valores.Count) { return $null }
        }
        'svc' {
            $s = Get-KInicioServico $A.N
            if (-not $s) { return $null }
            $antes.N = $A.N; $antes.Start = $s.Start; $antes.Atrasado = $s.Atrasado
            Set-KInicioServico $A.N (Get-KCodigoInicio $A.V)
            if ($A.V -eq 'Disabled') { Stop-Service $A.N -Force -ErrorAction SilentlyContinue }
        }
        'task' {
            $nome = Split-Path $A.N -Leaf; $cam = $A.N.Substring(0, $A.N.Length - $nome.Length)
            $t = Get-ScheduledTask -TaskPath $cam -TaskName $nome -ErrorAction SilentlyContinue
            if (-not $t) { return $null }
            $antes.N = $A.N; $antes.Estado = "$($t.State)"
            Disable-ScheduledTask -TaskPath $cam -TaskName $nome -ErrorAction Stop | Out-Null
        }
        'appx' {
            $pac = @($Cache.Appx | Where-Object { $_.Name -like $A.N })
            $prov = @($Cache.Prov | Where-Object { $_.DisplayName -like $A.N })
            if (-not ($pac + $prov)) { return $null }
            $antes.Familias = @($pac.PackageFamilyName | Sort-Object -Unique)
            # O provisionado sai primeiro: com ele no lugar, o Windows reinstala (ou recusa a remoção pra todos os usuários)
            foreach ($p in $prov) { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -AllUsers -ErrorAction SilentlyContinue | Out-Null }
            $sobrou = @(foreach ($p in $pac) { if (-not (Remove-KAppx $p)) { $p.Name } })
            if ($sobrou) { throw "o Windows não deixou remover: $(@($sobrou | Sort-Object -Unique) -join ', ')" }
            Write-KLog "Removido: $(@($pac.Name + $prov.DisplayName | Sort-Object -Unique) -join ', ')" Detalhe
        }
        'feat' {
            $antes.N = $A.N
            Disable-WindowsOptionalFeature -Online -FeatureName $A.N -NoRestart -ErrorAction Stop | Out-Null
            Write-KLog "Recurso desativado: $($A.N) (alguns só somem de vez após reiniciar)" Detalhe
        }
        'script' {
            $antes.Desfazer = $A.Desfazer
            & ([scriptblock]::Create($A.Aplicar))
        }
    }
    $antes
}

# Remove de todos os usuários. App que veio em pacote (bundle) dá "arquivo não encontrado" pelo nome do app:
# aí vai pelo nome do pacote e, por último, só desta conta. Vale o resultado, não a mensagem de erro.
function Remove-KAppx($Pacote) {
    $tem = { [bool](Get-AppxPackage -AllUsers -Name $Pacote.Name -ErrorAction SilentlyContinue | Where-Object { @($_.PackageUserInformation | Where-Object { "$($_.InstallState)" -like 'Installed*' }).Count }) }
    try { Remove-AppxPackage -Package $Pacote.PackageFullName -AllUsers -ErrorAction Stop } catch { $erro = $_.Exception.Message }
    if (-not $erro -or -not (& $tem)) { return $true }
    foreach ($b in Get-AppxPackage -AllUsers -Name $Pacote.Name -PackageTypeFilter Bundle -ErrorAction SilentlyContinue) {
        try { Remove-AppxPackage -Package $b.PackageFullName -AllUsers -ErrorAction Stop } catch {}
    }
    if (-not (& $tem)) { return $true }
    try { Remove-AppxPackage -Package $Pacote.PackageFullName -ErrorAction Stop } catch {}
    if (-not (& $tem)) { return $true }
    Write-KLog "$($Pacote.Name): $($erro.Trim())" Detalhe
    $false
}

function Undo-KAcaoTweak($Antes) {
    switch ($Antes.T) {
        'reg' {
            foreach ($v in @($Antes.Valores)) {
                if (-not $v) { continue }
                if ($v.K -like 'Registry::HKEY_USERS\KBench_Padrao\*' -and -not (Test-Path 'Registry::HKEY_USERS\KBench_Padrao')) { continue }
                if ($v.Existe) { Set-KValorReg $v.K $v.N $v.Valor $(if ($v.Tipo -and $v.Tipo -ne 'Unknown') { $v.Tipo } else { 'DWord' }) }
                else { Set-KValorReg $v.K $v.N $null }
            }
        }
        'svc' {
            Set-KInicioServico $Antes.N ([int]$Antes.Start) ([int]$Antes.Atrasado)
            if ([int]$Antes.Start -eq 2) { Start-Service $Antes.N -ErrorAction SilentlyContinue }
        }
        'task' {
            if ($Antes.Estado -ne 'Disabled') {
                $nome = Split-Path $Antes.N -Leaf
                Enable-ScheduledTask -TaskPath $Antes.N.Substring(0, $Antes.N.Length - $nome.Length) -TaskName $nome -ErrorAction SilentlyContinue | Out-Null
            }
        }
        'appx' {
            # Apps removidos não voltam por comando: abre a página de cada um na Microsoft Store
            foreach ($f in @($Antes.Familias)) {
                if (-not $f) { continue }
                try { Add-AppxPackage -RegisterByFamilyName -MainPackage $f -ErrorAction Stop; Write-KLog "Restaurado: $f" Detalhe }
                catch { Start-Process "ms-windows-store://pdp/?PFN=$f"; Write-KLog "Abra a Store e clique em Obter: $f" Aviso }
            }
        }
        'feat' { Enable-WindowsOptionalFeature -Online -FeatureName $Antes.N -All -NoRestart -ErrorAction Stop | Out-Null }
        'script' { if ($Antes.Desfazer) { & ([scriptblock]::Create($Antes.Desfazer)) } }
    }
}

function Restart-KExplorer {
    Write-KLog 'Reiniciando o Explorer pra aplicar barra de tarefas/menus…' Detalhe
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
}

function Invoke-KTweaks {
    param([string[]]$Aplicar, [string[]]$Desfazer, [bool]$TodosUsuarios = $true)
    $catalogo = Get-KTweaks
    $estado = Get-KEstadoTweaks
    $build = (Get-KWindows).Build
    $explorer = $false
    $hive = $false
    if ($TodosUsuarios -and $Aplicar) {
        $hive = Mount-KHivePadrao
        if (-not $hive) { Write-KLog 'Não deu pra abrir o usuário padrão: os ajustes valem só pra esta conta' Aviso }
    }
    Start-KEtapas (@($Desfazer).Count + @($Aplicar).Count) 'Ajustes'
    try {
        foreach ($id in $Desfazer) {
            $t = $catalogo | Where-Object Id -eq $id
            Step-KEtapa "desfazendo $($t.Nome)"
            if (-not $estado.ContainsKey($id)) { Write-KLog "$($t.Nome): não foi aplicado pelo K-Bench" Aviso; continue }
            if (@($estado[$id].Acoes | ForEach-Object { $_.Valores } | Where-Object { $_.K -like '*KBench_Padrao*' })) { if (-not $hive) { $hive = Mount-KHivePadrao } }
            try {
                foreach ($a in @($estado[$id].Acoes)) { if ($a) { Undo-KAcaoTweak $a } }
                $estado.Remove($id)
                Write-KLog "$($t.Nome): desfeito" OK
                if ($t.Explorer) { $explorer = $true }
            } catch { Write-KLog "$($t.Nome): falhou ao desfazer - $($_.Exception.Message)" Erro }
        }
        # A lista completa de apps (DISM) só se algum ajuste escolhido remove app
        $temAppx = [bool]($catalogo | Where-Object { $_.Id -in $Aplicar -and @($_.Acoes | Where-Object { $_.T -eq 'appx' }).Count })
        $cache = if ($Aplicar) { New-KCacheTweaks -Rapido:(-not $temAppx) }
        $bat = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
        foreach ($id in $Aplicar) {
            $t = $catalogo | Where-Object Id -eq $id
            Step-KEtapa $(if ($t) { $t.Nome } else { $id })
            if (-not $t) { Write-KLog "Ajuste desconhecido: $id" Erro; continue }
            if (-not (Test-KTweakServe $t $build $bat)) { Write-KLog "$($t.Nome): não se aplica a este PC" Info; continue }
            $antes = New-Object System.Collections.Generic.List[object]
            $erros = 0
            foreach ($a in $t.Acoes) {
                try {
                    # reg decide por alvo (esta conta e usuário padrão); o resto pula se já está assim ou não existe
                    if ($a.T -ne 'reg' -and (Test-KAcaoTweak $a $cache) -ne $false) { continue }
                    $r = Invoke-KAcaoTweak $a $TodosUsuarios $cache
                    if ($r) { $antes.Add($r) }
                } catch {
                    if ($a.Opcional) { Write-KLog "$($t.Nome): o Windows protege $($a.K)\$($a.N) (não faz falta)" Detalhe; continue }
                    $erros++
                    Write-KLog "$($t.Nome): $($_.Exception.Message)" Aviso
                }
            }
            # Reaplicando (Windows reverteu): mantém o "antes" original
            if ($estado.ContainsKey($id)) { $antes = @($estado[$id].Acoes) + $antes }
            $lista = @($antes | ForEach-Object { $_ })   # @(List) dentro de @{} dá erro no PS 5.1
            $estado[$id] = @{ Data = (Get-Date).ToString('s'); Acoes = $lista; Erros = $erros }
            Write-KLog "$($t.Nome): $(if ($erros) { "aplicado com $erros erro(s)" } else { 'aplicado' })" $(if ($erros) { 'Aviso' } else { 'OK' })
            if ($t.Explorer) { $explorer = $true }
        }
    } finally {
        Stop-KEtapas
        Save-KEstadoTweaks $estado
        if ($hive) { Dismount-KHivePadrao }
    }
    if ($explorer) { Restart-KExplorer }
}
