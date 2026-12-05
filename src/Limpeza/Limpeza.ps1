# ============================================================
#  Limpeza: analisa e apaga o que só ocupa espaço (caches,
#  restos de instalação, versões velhas de apps) e as entradas
#  de inicialização de programas que já foram desinstalados.
#
#    Measure-KLimpeza  → tamanho/itens de cada categoria
#    Invoke-KLimpeza   → apaga (registro e tarefas vão pra backup)
# ============================================================

function Get-KCategoriasLimpeza {
    @(
        [pscustomobject]@{ Id = 'Temporarios'; Nome = 'Arquivos temporários'; Marcada = $true; Admin = $false
            Descricao = 'Pasta Temp do Windows e de cada usuário (só o que tem mais de 2 dias).' }
        [pscustomobject]@{ Id = 'Navegadores'; Nome = 'Cache dos navegadores'; Marcada = $true; Admin = $false
            Descricao = 'Chrome, Edge, Brave, Opera e Firefox. Não mexe em senhas, histórico nem logins. Feche os navegadores pra limpar tudo.' }
        [pscustomobject]@{ Id = 'WindowsUpdate'; Nome = 'Downloads do Windows Update'; Marcada = $true; Admin = $true
            Descricao = 'Atualizações já instaladas que ficaram baixadas e o cache de Otimização de Entrega.' }
        [pscustomobject]@{ Id = 'Erros'; Nome = 'Relatórios de erro e despejos'; Marcada = $true; Admin = $true
            Descricao = 'Relatórios de falha dos programas. Os despejos de tela azul das últimas 2 semanas ficam (o Diagnóstico usa).' }
        [pscustomobject]@{ Id = 'Miniaturas'; Nome = 'Miniaturas'; Marcada = $true; Admin = $false
            Descricao = 'Cache das miniaturas de fotos e vídeos. O Explorer refaz sozinho.' }
        [pscustomobject]@{ Id = 'Shaders'; Nome = 'Cache de shaders'; Marcada = $true; Admin = $false
            Descricao = 'DirectX, NVIDIA, AMD e Intel. Os jogos refazem na primeira abertura.' }
        [pscustomobject]@{ Id = 'Instaladores'; Nome = 'Sobras de instaladores'; Marcada = $true; Admin = $false
            Descricao = 'Downloads do winget e do Chocolatey, drivers baixados pelo K-Bench e pastas que os drivers de vídeo extraem (C:\NVIDIA, C:\AMD).' }
        [pscustomobject]@{ Id = 'VersoesAntigas'; Nome = 'Versões antigas de apps'; Marcada = $true; Admin = $false
            Descricao = 'Apps que se atualizam sozinhos (Discord, Teams, GitHub Desktop...) deixam a versão anterior inteira. Fica só a atual.' }
        [pscustomobject]@{ Id = 'Inicializacao'; Nome = 'Inicialização órfã'; Marcada = $true; Admin = $true
            Descricao = 'Programas desinstalados que continuam na inicialização do Windows ou no Agendador de Tarefas. Vai tudo pra backup antes.' }
        [pscustomobject]@{ Id = 'DriversAntigos'; Nome = 'Versões antigas de drivers'; Marcada = $false; Admin = $true
            Descricao = 'Drivers substituídos por versão mais nova e fora de uso. A análise demora um pouco.' }
        [pscustomobject]@{ Id = 'Lixeira'; Nome = 'Lixeira'; Marcada = $false; Admin = $false
            Descricao = 'Esvazia a lixeira. Confira antes se não tem nada do cliente lá.' }
        [pscustomobject]@{ Id = 'WindowsOld'; Nome = 'Windows anterior (Windows.old)'; Marcada = $false; Admin = $true
            Descricao = 'Cópia do Windows antes da última atualização grande. Sem ela não dá pra voltar pra versão anterior.' }
        [pscustomobject]@{ Id = 'PontosRestauracao'; Nome = 'Pontos de restauração antigos'; Marcada = $false; Admin = $true
            Descricao = 'Apaga todos menos o mais recente.' }
    )
}

# ── Onde procurar ──────────────────────────────────────────────
function Get-KPastasUsuarios {
    Get-ChildItem "$env:SystemDrive\Users" -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $_.Name -notin 'All Users', 'Default User' } |
        ForEach-Object FullName
}

# Pasta + filtro + idade mínima. Apagar = apaga a própria pasta no fim (se ficar vazia).
function New-KAlvoLimpeza([string]$Pasta, [int]$Dias = 0, [string]$Filtro = '*', [switch]$Raso, [switch]$Apagar) {
    [pscustomobject]@{ Pasta = $Pasta; Dias = $Dias; Filtro = $Filtro; Raso = [bool]$Raso; Apagar = [bool]$Apagar }
}

function Get-KAlvosLimpeza([string]$Id) {
    $us = @(Get-KPastasUsuarios)
    switch ($Id) {
        'Temporarios' {
            New-KAlvoLimpeza "$env:SystemRoot\Temp" 2
            foreach ($u in $us) { New-KAlvoLimpeza "$u\AppData\Local\Temp" 2 }
        }
        'Navegadores' {
            foreach ($u in $us) {
                $l = "$u\AppData\Local"
                foreach ($base in "$l\Google\Chrome\User Data", "$l\Microsoft\Edge\User Data", "$l\BraveSoftware\Brave-Browser\User Data",
                                  "$l\Vivaldi\User Data", "$u\AppData\Roaming\Opera Software\Opera Stable", "$l\Opera Software\Opera Stable",
                                  "$u\AppData\Roaming\Opera Software\Opera GX Stable", "$l\Opera Software\Opera GX Stable") {
                    if (-not (Test-Path -LiteralPath $base)) { continue }
                    foreach ($sub in 'ShaderCache', 'GrShaderCache', 'GraphiteDawnCache') { New-KAlvoLimpeza "$base\$sub" }
                    # Perfis do Chromium (Default, Profile 1...) e o próprio Opera (perfil na raiz)
                    $perfis = @($base) + @(Get-ChildItem -LiteralPath $base -Directory -Force -ErrorAction SilentlyContinue |
                        Where-Object { Test-Path -LiteralPath "$($_.FullName)\Preferences" } | ForEach-Object FullName)
                    foreach ($p in $perfis) { foreach ($sub in 'Cache', 'Code Cache', 'GPUCache', 'DawnGraphiteCache', 'DawnWebGPUCache') { New-KAlvoLimpeza "$p\$sub" } }
                }
                foreach ($p in Get-ChildItem "$l\Mozilla\Firefox\Profiles" -Directory -Force -ErrorAction SilentlyContinue) {
                    New-KAlvoLimpeza "$($p.FullName)\cache2"
                    New-KAlvoLimpeza "$($p.FullName)\startupCache"
                }
            }
        }
        'WindowsUpdate' {
            New-KAlvoLimpeza "$env:SystemRoot\SoftwareDistribution\Download"
            New-KAlvoLimpeza "$env:SystemRoot\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"
        }
        'Erros' {
            New-KAlvoLimpeza "$env:ProgramData\Microsoft\Windows\WER\ReportArchive"
            New-KAlvoLimpeza "$env:ProgramData\Microsoft\Windows\WER\ReportQueue"
            New-KAlvoLimpeza "$env:ProgramData\Microsoft\Windows\WER\Temp"
            New-KAlvoLimpeza "$env:SystemRoot\LiveKernelReports" 14 '*.dmp'
            New-KAlvoLimpeza "$env:SystemRoot\Minidump" 14
            New-KAlvoLimpeza $env:SystemRoot 14 'MEMORY.DMP' -Raso
            foreach ($u in $us) {
                New-KAlvoLimpeza "$u\AppData\Local\CrashDumps"
                New-KAlvoLimpeza "$u\AppData\Local\Microsoft\Windows\WER"
            }
        }
        'Miniaturas' { foreach ($u in $us) { New-KAlvoLimpeza "$u\AppData\Local\Microsoft\Windows\Explorer" 0 'thumbcache_*.db' -Raso } }
        'Shaders' {
            foreach ($u in $us) {
                foreach ($s in 'D3DSCache', 'NVIDIA\DXCache', 'NVIDIA\GLCache', 'NVIDIA\OptixCache', 'AMD\DxCache', 'AMD\DxcCache', 'AMD\GLCache', 'AMD\VkCache', 'Intel\ShaderCache') {
                    New-KAlvoLimpeza "$u\AppData\Local\$s"
                }
                New-KAlvoLimpeza "$u\AppData\LocalLow\NVIDIA\PerDriverVersion\DXCache"
            }
        }
        'Instaladores' {
            foreach ($u in $us) { New-KAlvoLimpeza "$u\AppData\Local\Temp\WinGet" -Apagar; New-KAlvoLimpeza "$u\AppData\Local\Temp\chocolatey" -Apagar }
            New-KAlvoLimpeza "$env:ProgramData\chocolatey\lib-bkp" -Apagar
            New-KAlvoLimpeza "$env:ProgramData\chocolatey\lib-bad" -Apagar
            New-KAlvoLimpeza (Join-Path $KB.Raiz 'cache\drivers') 1
            New-KAlvoLimpeza "$env:ProgramData\NVIDIA Corporation\Downloader" 1
            New-KAlvoLimpeza "$env:SystemDrive\NVIDIA" 1 -Apagar
            New-KAlvoLimpeza "$env:SystemDrive\AMD" 1 -Apagar
        }
    }
}

# Arquivos de um alvo. Pilha própria: o -Recurse do Get-ChildItem é lento e
# o EnumerateFiles do .NET 4 para inteiro no primeiro "acesso negado".
function Get-KArquivosAlvo($Alvo) {
    $lista = [System.Collections.Generic.List[IO.FileInfo]]::new()
    $raiz = [IO.DirectoryInfo]::new($Alvo.Pasta)
    if (-not $raiz.Exists) { return , $lista }
    $limite = (Get-Date).AddDays(-$Alvo.Dias)
    $pilha = [System.Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    $pilha.Push($raiz)
    $primeira = $true
    while ($pilha.Count) {
        $d = $pilha.Pop()
        $filtro = if ($primeira) { $Alvo.Filtro } else { '*' }
        try {
            foreach ($f in $d.EnumerateFiles($filtro)) { if ($Alvo.Dias -le 0 -or $f.LastWriteTime -lt $limite) { $lista.Add($f) } }
            if (-not ($primeira -and $Alvo.Raso)) {
                foreach ($s in $d.EnumerateDirectories()) { if (-not ($s.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $pilha.Push($s) } }
            }
        } catch {}
        $primeira = $false
    }
    , $lista
}

# ── Versões antigas (apps com Squirrel: <App>\Update.exe + app-1.2.3) ──
function Get-KVersoesAntigasApps {
    # Atualização baixada e app ainda aberto na versão anterior: essa não pode sair
    $rodando = @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { try { $_.Path } catch {} } | Where-Object { $_ })
    foreach ($u in Get-KPastasUsuarios) {
        foreach ($app in Get-ChildItem "$u\AppData\Local" -Directory -Force -ErrorAction SilentlyContinue) {
            if (-not (Test-Path -LiteralPath "$($app.FullName)\Update.exe")) { continue }
            $vers = @(Get-ChildItem -LiteralPath $app.FullName -Directory -Filter 'app-*' -Force -ErrorAction SilentlyContinue | ForEach-Object {
                $v = $null
                if ([version]::TryParse(($_.Name.Substring(4) -replace '-.*$', ''), [ref]$v)) { [pscustomobject]@{ Pasta = $_.FullName; Versao = $v } }
            } | Sort-Object Versao -Descending)
            if ($vers.Count -lt 2) { continue }
            foreach ($velha in $vers | Select-Object -Skip 1) {
                if (@($rodando | Where-Object { Test-KDentro $_ $velha.Pasta })) { continue }
                [pscustomobject]@{ App = $app.Name; Pasta = $velha.Pasta; Versao = "$($velha.Versao)"; Atual = "$($vers[0].Versao)" }
            }
        }
    }
}

# ── Inicialização órfã ─────────────────────────────────────────
# O que a linha de comando executa: exe (ou a DLL do rundll32). $null = não dá pra afirmar nada.
function Resolve-KAlvoComando([string]$Linha) {
    if (-not $Linha.Trim()) { return $null }
    $exe, $resto = Split-KLinhaComando $Linha
    if (-not $exe) { return $null }
    if ((Split-Path $exe -Leaf) -in 'rundll32.exe', 'rundll32', 'regsvr32.exe', 'regsvr32') {
        $m = [regex]::Match($resto, '^(?:/\w+\s+)*"?([^",]+?\.(?:dll|ocx|cpl))"?', 'IgnoreCase')
        if (-not $m.Success) { return $null }
        $exe = [Environment]::ExpandEnvironmentVariables($m.Groups[1].Value)
    }
    $exe = $exe.Trim().Trim('"')
    # Só caminho completo e com extensão de executável: o resto (nome solto, script com argumentos estranhos) fica
    if (-not [IO.Path]::IsPathRooted($exe) -or $exe -notmatch '\.(exe|bat|cmd|com|dll|ocx|cpl|vbs|js|ps1|lnk|scr)$') { return $null }
    $exe
}

function Test-KCaminhoSumiu([string]$Caminho) {
    if (-not $Caminho) { return $false }
    if (Test-Path -LiteralPath $Caminho) { return $false }
    # Processo 32 bits ou caminho via Sysnative/System32 redirecionado
    $alt = $Caminho -replace '(?i)\\Sysnative\\', '\System32\'
    -not (Test-Path -LiteralPath $alt)
}

function Get-KInicializacaoOrfa {
    $achados = [System.Collections.Generic.List[object]]::new()
    $runs = [ordered]@{}
    $runs['HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'] = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
    $runs['HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce'] = $null
    $runs['HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'] = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'
    $runs['HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce'] = $null
    # Usuários com o registro carregado (quem está logado; o próprio técnico incluso)
    foreach ($sid in Get-ChildItem 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' }) {
        $b = "HKEY_USERS\$($sid.PSChildName)\Software\Microsoft\Windows\CurrentVersion"
        $runs["$b\Run"] = "$b\Explorer\StartupApproved\Run"
        $runs["$b\RunOnce"] = $null
    }
    foreach ($r in $runs.GetEnumerator()) {
        $k = Get-Item "Registry::$($r.Key)" -ErrorAction SilentlyContinue
        if (-not $k) { continue }
        foreach ($n in $k.GetValueNames()) {
            if (-not $n) { continue }
            $cmd = "$($k.GetValue($n))"
            $alvo = Resolve-KAlvoComando $cmd
            if (Test-KCaminhoSumiu $alvo) {
                $achados.Add([pscustomobject]@{ Tipo = 'Registro'; Nome = $n; Onde = $r.Key; Alvo = $alvo; Aprovado = $r.Value })
            }
        }
        # Liga/desliga do Gerenciador de Tarefas que sobrou de um valor que já não existe
        if ($r.Value) {
            $ap = Get-Item "Registry::$($r.Value)" -ErrorAction SilentlyContinue
            if ($ap) {
                $nomes = @($k.GetValueNames())
                foreach ($n in $ap.GetValueNames()) {
                    if ($n -and $nomes -notcontains $n) { $achados.Add([pscustomobject]@{ Tipo = 'Aprovado'; Nome = $n; Onde = $r.Value; Alvo = ''; Aprovado = $null }) }
                }
            }
        }
    }
    # Pasta Inicializar
    $sh = New-Object -ComObject WScript.Shell
    $pastas = @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp") +
              @(Get-KPastasUsuarios | ForEach-Object { "$_\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup" })
    foreach ($p in $pastas) {
        foreach ($f in Get-ChildItem -LiteralPath $p -Filter *.lnk -Force -ErrorAction SilentlyContinue) {
            try { $t = $sh.CreateShortcut($f.FullName).TargetPath } catch { continue }
            if ($t -and [IO.Path]::IsPathRooted($t) -and (Test-KCaminhoSumiu $t)) {
                $achados.Add([pscustomobject]@{ Tipo = 'Atalho'; Nome = $f.BaseName; Onde = $f.FullName; Alvo = $t; Aprovado = $null })
            }
        }
    }
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($sh)
    # Tarefas agendadas de terceiros
    foreach ($t in Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' }) {
        $acoes = @($t.Actions | Where-Object { $_.PSObject.Properties['Execute'] -and $_.Execute })
        if (-not $acoes) { continue }
        $sumidos = @($acoes | ForEach-Object { Resolve-KAlvoComando ("`"$([Environment]::ExpandEnvironmentVariables($_.Execute.Trim('"')))`" $($_.Arguments)") } | Where-Object { Test-KCaminhoSumiu $_ })
        # Só se TODAS as ações apontam pra algo que sumiu
        if ($sumidos.Count -eq $acoes.Count) {
            $achados.Add([pscustomobject]@{ Tipo = 'Tarefa'; Nome = $t.TaskName; Onde = $t.TaskPath; Alvo = $sumidos[0]; Aprovado = $null })
        }
    }
    $achados
}

function Remove-KInicializacaoOrfa([object[]]$Itens) {
    if (-not $Itens) { return 0 }
    $bk = Join-Path $KB.Raiz "estado\limpeza\$(Get-Date -Format 'yyyyMMdd_HHmmss')"
    New-Item -ItemType Directory -Path $bk -Force | Out-Null
    $exportadas = @{}; $n = 0; $i = 0
    foreach ($it in $Itens) {
        $i++
        try {
            switch ($it.Tipo) {
                { $_ -in 'Registro', 'Aprovado' } {
                    if (-not $exportadas[$it.Onde]) {
                        & reg.exe export $it.Onde (Join-Path $bk "registro_$($exportadas.Count + 1).reg") /y 2>&1 | Out-Null
                        $exportadas[$it.Onde] = $true
                    }
                    Remove-ItemProperty -LiteralPath "Registry::$($it.Onde)" -Name $it.Nome -ErrorAction Stop
                    if ($it.Aprovado -and (Get-ItemProperty -LiteralPath "Registry::$($it.Aprovado)" -Name $it.Nome -ErrorAction SilentlyContinue)) {
                        if (-not $exportadas[$it.Aprovado]) { & reg.exe export $it.Aprovado (Join-Path $bk "registro_$($exportadas.Count + 1).reg") /y 2>&1 | Out-Null; $exportadas[$it.Aprovado] = $true }
                        Remove-ItemProperty -LiteralPath "Registry::$($it.Aprovado)" -Name $it.Nome -ErrorAction SilentlyContinue
                    }
                }
                'Atalho' { Move-Item -LiteralPath $it.Onde -Destination (Join-Path $bk "atalho_$i`_$(Split-Path $it.Onde -Leaf)") -Force -ErrorAction Stop }
                'Tarefa' {
                    $seguro = ($it.Nome -replace '[\\/:*?"<>|]', '_')
                    Export-ScheduledTask -TaskName $it.Nome -TaskPath $it.Onde -ErrorAction Stop | Set-Content (Join-Path $bk "tarefa_$i`_$seguro.xml") -Encoding Unicode
                    Unregister-ScheduledTask -TaskName $it.Nome -TaskPath $it.Onde -Confirm:$false -ErrorAction Stop
                }
            }
            $n++
            if ($it.Tipo -ne 'Aprovado') { Write-KLog "Inicialização removida: $($it.Nome) ($(Get-KTextoTipoInicio $it.Tipo))" Detalhe }
        } catch { Write-KLog "Não removeu $($it.Nome): $($_.Exception.Message)" Aviso }
    }
    Write-KLog "Backup da inicialização removida: $bk" Detalhe
    $n
}

function Get-KTextoTipoInicio([string]$Tipo) {
    switch ($Tipo) { 'Registro' { 'registro' } 'Aprovado' { 'liga/desliga' } 'Atalho' { 'pasta Inicializar' } 'Tarefa' { 'tarefa agendada' } }
}

# ── Análise ────────────────────────────────────────────────────
# Um resultado por categoria: Id, Bytes, Itens, Detalhe (texto pra tela) e Lista (o que apagar).
function Measure-KCategoriaLimpeza([string]$Id) {
    $r = [pscustomobject]@{ Id = $Id; Bytes = [double]0; Itens = 0; Detalhe = ''; Lista = @() }
    switch ($Id) {
        'VersoesAntigas' {
            $r.Lista = @(Get-KVersoesAntigasApps)
            foreach ($v in $r.Lista) {
                $b = 0; foreach ($f in (Get-KArquivosAlvo (New-KAlvoLimpeza $v.Pasta)).ToArray()) { $b += $f.Length }
                $v | Add-Member Bytes ([double]$b); $r.Bytes += $b
            }
            $r.Itens = $r.Lista.Count
            $r.Detalhe = (@($r.Lista | Group-Object App | ForEach-Object { if ($_.Count -gt 1) { "$($_.Name) ($($_.Count))" } else { $_.Name } }) -join ', ')
        }
        'Inicializacao' {
            $r.Lista = @(Get-KInicializacaoOrfa)
            $vis = @($r.Lista | Where-Object Tipo -ne 'Aprovado')
            $r.Itens = $r.Lista.Count
            $r.Detalhe = (@($vis | ForEach-Object { $_.Nome -replace '-?S-1-5-21-[\d-]+$' } | Sort-Object -Unique) -join ', ')
            $sobra = $r.Lista.Count - $vis.Count
            if ($sobra) { $r.Detalhe = (@($r.Detalhe, "$sobra marca(s) de liga/desliga sem programa") | Where-Object { $_ }) -join ' · ' }
        }
        'DriversAntigos' {
            $r.Lista = @(Get-KDriverStore | Where-Object Antigo)
            $r.Itens = $r.Lista.Count
            foreach ($d in $r.Lista) { $r.Bytes += $d.Bytes }
            $r.Detalhe = (@($r.Lista | ForEach-Object { $_.Fornecedor } | Sort-Object -Unique | Select-Object -First 6) -join ', ')
        }
        'Lixeira' {
            try {
                $sh = New-Object -ComObject Shell.Application
                foreach ($it in $sh.NameSpace(10).Items()) { $r.Itens++; try { $r.Bytes += [double]$it.ExtendedProperty('Size') } catch {} }
            } catch {}
        }
        'WindowsOld' {
            foreach ($p in "$env:SystemDrive\Windows.old", "$env:SystemDrive\`$Windows.~BT", "$env:SystemDrive\`$Windows.~WS") {
                if (-not (Test-Path -LiteralPath $p)) { continue }
                $r.Itens++
                foreach ($f in (Get-KArquivosAlvo (New-KAlvoLimpeza $p)).ToArray()) { $r.Bytes += $f.Length }
            }
        }
        'PontosRestauracao' {
            $sombras = @(Get-CimInstance Win32_ShadowCopy -ErrorAction SilentlyContinue | Sort-Object InstallDate -Descending)
            if ($sombras.Count -gt 1) {
                $r.Lista = @($sombras | Select-Object -Skip 1)
                $r.Itens = $r.Lista.Count
                $r.Detalhe = "o mais recente fica ($($sombras[0].InstallDate.ToString('dd/MM/yyyy')))"
            }
        }
        default {
            $alvos = @(Get-KAlvosLimpeza $Id)
            $arqs = [System.Collections.Generic.List[IO.FileInfo]]::new()
            foreach ($a in $alvos) { foreach ($f in (Get-KArquivosAlvo $a).ToArray()) { $arqs.Add($f); $r.Bytes += $f.Length } }
            $r.Itens = $arqs.Count
            $r.Lista = @($alvos)
            if ($Id -eq 'Navegadores') {
                $abertos = @(Get-Process chrome, msedge, brave, opera, firefox, vivaldi -ErrorAction SilentlyContinue | ForEach-Object { $_.Product } | Where-Object { $_ } | Sort-Object -Unique)
                if ($abertos) { $r.Detalhe = "aberto agora: $($abertos -join ', ') (parte do cache fica)" }
            }
        }
    }
    $r
}

function Measure-KLimpeza {
    param([string[]]$Ids = @(Get-KCategoriasLimpeza | ForEach-Object Id))
    $cats = @(Get-KCategoriasLimpeza | Where-Object Id -in $Ids)
    $admin = Test-KAdmin
    Start-KEtapas $cats.Count 'Analisando'
    $res = foreach ($c in $cats) {
        Step-KEtapa $c.Nome
        if ($c.Admin -and -not $admin) { [pscustomobject]@{ Id = $c.Id; Bytes = [double]0; Itens = 0; Detalhe = ''; Lista = @() }; continue }
        try { Measure-KCategoriaLimpeza $c.Id }
        catch { Write-KLog "$($c.Nome): $($_.Exception.Message)" Aviso; [pscustomobject]@{ Id = $c.Id; Bytes = [double]0; Itens = 0; Detalhe = 'não deu pra analisar'; Lista = @() } }
    }
    Stop-KEtapas
    $total = 0; foreach ($x in $res) { $total += $x.Bytes }
    Write-KLog "Dá pra liberar cerca de $(if ($total) { Format-KTamanho $total } else { '0 MB' })" Info
    $res
}

# ── Limpar ─────────────────────────────────────────────────────
function Remove-KArquivosAlvos([object[]]$Alvos) {
    $bytes = 0; $n = 0; $falhas = 0
    foreach ($a in $Alvos) {
        foreach ($f in (Get-KArquivosAlvo $a).ToArray()) {
            $tam = $f.Length
            try {
                if ($f.IsReadOnly) { $f.IsReadOnly = $false }
                $f.Delete(); $n++; $bytes += $tam
            } catch { $falhas++ }
        }
        if ($a.Raso -or -not (Test-Path -LiteralPath $a.Pasta)) { continue }
        # Pastas que ficaram vazias (da mais funda pra mais rasa); a pasta do alvo só se pedido
        $dirs = @(Get-ChildItem -LiteralPath $a.Pasta -Recurse -Force -Directory -ErrorAction SilentlyContinue |
                  Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | Sort-Object { $_.FullName.Length } -Descending)
        if ($a.Apagar) { $dirs += Get-Item -LiteralPath $a.Pasta -Force }
        foreach ($d in $dirs) {
            if ($a.Dias -gt 0 -and $d.LastWriteTime -gt (Get-Date).AddDays(-$a.Dias) -and $d.FullName -ne $a.Pasta) { continue }
            try { if (-not $d.EnumerateFileSystemInfos().GetEnumerator().MoveNext()) { $d.Delete() } } catch {}
        }
    }
    [pscustomobject]@{ Bytes = [double]$bytes; Itens = $n; Falhas = $falhas }
}

function Invoke-KLimpeza {
    param([Parameter(Mandatory)][string[]]$Ids, [object[]]$Analise)
    Write-KLog 'Limpeza' Titulo
    $cats = @(Get-KCategoriasLimpeza | Where-Object Id -in $Ids)
    $admin = Test-KAdmin
    $liberado = 0
    Start-KEtapas $cats.Count 'Limpando'
    foreach ($c in $cats) {
        Step-KEtapa $c.Nome
        if ($c.Admin -and -not $admin) { Write-KLog "$($c.Nome): precisa de administrador" Aviso; continue }
        # Reaproveita a análise da tela se veio; senão analisa de novo (CLI, pós-atualização)
        $m = @($Analise | Where-Object { $_ -and $_.Id -eq $c.Id }) | Select-Object -First 1
        if (-not $m -or $c.Id -in 'Temporarios', 'Navegadores', 'Erros', 'Miniaturas', 'Shaders', 'Instaladores', 'WindowsUpdate') {
            # Arquivos: sempre lista de novo na hora (a análise pode ter ficado velha)
            $m = Measure-KCategoriaLimpeza $c.Id
        }
        try {
            switch ($c.Id) {
                'VersoesAntigas' {
                    $n = 0; $b = 0
                    foreach ($v in $m.Lista) {
                        try { Remove-Item -LiteralPath $v.Pasta -Recurse -Force -ErrorAction Stop; $n++; $b += $v.Bytes; Write-KLog "$($v.App) $($v.Versao) removida (fica a $($v.Atual))" Detalhe }
                        catch { Write-KLog "$($v.App) $($v.Versao): em uso, fica pra próxima" Detalhe }
                    }
                    $liberado += $b
                    Write-KLog "$($c.Nome): $n pasta(s), $(Format-KTamanho $b)" $(if ($n) { 'OK' } else { 'Info' })
                }
                'Inicializacao' {
                    $n = Remove-KInicializacaoOrfa $m.Lista
                    Write-KLog "$($c.Nome): $n entrada(s) removida(s)" $(if ($n) { 'OK' } else { 'Info' })
                }
                'DriversAntigos' { Remove-KDriversAntigos; $liberado += $m.Bytes }
                'Lixeira' {
                    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
                    $liberado += $m.Bytes
                    Write-KLog "Lixeira esvaziada$(if ($m.Bytes) { ": $(Format-KTamanho $m.Bytes)" })" OK
                }
                'WindowsOld' {
                    if (-not $m.Itens) { Write-KLog 'Não tem Windows anterior guardado' OK; break }
                    Invoke-KCleanmgrCategorias @('Previous Installations', 'Windows Upgrade Log Files', 'Temporary Setup Files') 65
                    $sobrou = Test-Path -LiteralPath "$env:SystemDrive\Windows.old"
                    if (-not $sobrou) { $liberado += $m.Bytes }
                    Write-KLog $(if ($sobrou) { 'Windows.old ainda existe (reinicie e rode de novo)' } else { "Windows anterior removido: $(Format-KTamanho $m.Bytes)" }) $(if ($sobrou) { 'Aviso' } else { 'OK' })
                }
                'PontosRestauracao' {
                    $n = 0
                    foreach ($s in $m.Lista) { try { Remove-CimInstance -InputObject $s -ErrorAction Stop; $n++ } catch {} }
                    Write-KLog "$n ponto(s) de restauração antigo(s) apagado(s)" $(if ($n -or -not $m.Lista) { 'OK' } else { 'Aviso' })
                }
                default {
                    $servicos = @()
                    if ($c.Id -eq 'WindowsUpdate') {
                        # Com o serviço rodando, os arquivos ficam presos
                        $servicos = @(Get-Service wuauserv, bits, dosvc -ErrorAction SilentlyContinue | Where-Object Status -eq 'Running')
                        $servicos | Stop-Service -Force -ErrorAction SilentlyContinue
                    }
                    try { $x = Remove-KArquivosAlvos $m.Lista }
                    finally { $servicos | Start-Service -ErrorAction SilentlyContinue }
                    $liberado += $x.Bytes
                    $txt = "$($c.Nome): $(if ($x.Bytes) { Format-KTamanho $x.Bytes } else { 'nada a apagar' })"
                    if ($x.Falhas) { $txt += " ($($x.Falhas) em uso, ficaram)" }
                    Write-KLog $txt $(if ($x.Itens) { 'OK' } else { 'Info' })
                }
            }
        } catch { Write-KLog "$($c.Nome): $($_.Exception.Message)" Erro }
    }
    Stop-KEtapas
    Write-KLog "Limpeza concluída: $(if ($liberado) { Format-KTamanho $liberado } else { '0 MB' }) liberados" OK
}

# Limpeza de Disco do Windows só com as categorias pedidas
function Invoke-KCleanmgrCategorias([string[]]$Categorias, [int]$Sageset = 65, [int]$TimeoutMin = 30) {
    $flag = 'StateFlags{0:D4}' -f $Sageset
    $regBase = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
    Get-ChildItem $regBase | ForEach-Object {
        Set-ItemProperty -Path $_.PSPath -Name $flag -Value $(if ($Categorias -contains $_.PSChildName) { 2 } else { 0 }) -Type DWord -ErrorAction SilentlyContinue
    }
    $proc = Start-Process cleanmgr.exe -ArgumentList "/sagerun:$Sageset" -PassThru -WindowStyle Hidden
    $proc | Wait-Process -Timeout ($TimeoutMin * 60) -ErrorAction SilentlyContinue
    if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; Write-KLog "cleanmgr travou e foi encerrado após $TimeoutMin min" Aviso }
}

# Depois de atualizar programas: versões velhas e instaladores baixados
function Invoke-KLimpezaPosAtualizacao {
    $v = @(Get-KVersoesAntigasApps)
    $alvos = @(Get-KAlvosLimpeza 'Instaladores' | Where-Object { $_.Pasta -match '\\Temp\\(WinGet|chocolatey)$|chocolatey\\lib-(bkp|bad)$' })
    $n = 0
    foreach ($x in $v) { try { Remove-Item -LiteralPath $x.Pasta -Recurse -Force -ErrorAction Stop; $n++ } catch {} }
    $r = Remove-KArquivosAlvos $alvos
    if ($n -or $r.Itens) { Write-KLog "Sobras da atualização limpas: $n versão(ões) antiga(s) de app, $(if ($r.Bytes) { Format-KTamanho $r.Bytes } else { '0 MB' }) de instaladores" OK }
}
