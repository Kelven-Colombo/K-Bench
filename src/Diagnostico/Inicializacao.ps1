# ============================================================
#  Programas que abrem com o Windows: ler, desligar e religar.
#  Usa o mesmo liga/desliga do Gerenciador de Tarefas (StartupApproved): nada é apagado,
#  então religar é só voltar a marca (aqui ou lá).
# ============================================================

function Get-KFontesInicializacao {
    $cv = 'Software\Microsoft\Windows\CurrentVersion'
    $ap = "$cv\Explorer\StartupApproved"
    @(
        @{ Run = "HKEY_LOCAL_MACHINE\$cv\Run"; Aprov = "HKEY_LOCAL_MACHINE\$ap\Run"; Todos = $true }
        @{ Run = 'HKEY_LOCAL_MACHINE\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Aprov = "HKEY_LOCAL_MACHINE\$ap\Run32"; Todos = $true }
        @{ Run = "HKEY_CURRENT_USER\$cv\Run"; Aprov = "HKEY_CURRENT_USER\$ap\Run"; Todos = $false }
        @{ Pasta = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup"; Aprov = "HKEY_LOCAL_MACHINE\$ap\StartupFolder"; Todos = $true }
        @{ Pasta = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup"; Aprov = "HKEY_CURRENT_USER\$ap\StartupFolder"; Todos = $false }
    )
}

# Primeiro byte ímpar = desligado; sem valor = ligado
function Test-KInicioLigado($Valor) { -not ($Valor -is [byte[]] -and $Valor.Length -and ($Valor[0] % 2) -eq 1) }

function Get-KItensInicializacao {
    param($Fontes = (Get-KFontesInicializacao))
    foreach ($f in $Fontes) {
        $itens = @(
            if ($f.Run) {
                $k = Open-KReg $f.Run
                if ($k) {
                    foreach ($n in $k.GetValueNames()) { if ($n -and $n -ne 'SecurityHealth') { @{ Valor = $n; Nome = $n; Comando = "$($k.GetValue($n))" } } }   # SecurityHealth é do próprio Windows
                    $k.Close()
                }
            } else {
                foreach ($a in Get-ChildItem -LiteralPath $f.Pasta -File -ErrorAction SilentlyContinue) { if ($a.Name -ne 'desktop.ini') { @{ Valor = $a.Name; Nome = $a.BaseName; Comando = $a.FullName } } }
            }
        )
        if (-not $itens) { continue }
        $ka = Open-KReg $f.Aprov
        foreach ($i in $itens) {
            [pscustomobject]@{
                Nome = $i.Nome; Comando = $i.Comando; Valor = $i.Valor; Aprov = $f.Aprov; Todos = $f.Todos
                Ligado = Test-KInicioLigado $(if ($ka) { , $ka.GetValue($i.Valor) })
            }
        }
        if ($ka) { $ka.Close() }
    }
}

function Set-KItemInicializacao {
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)][bool]$Ligado)
    $b = New-Object byte[] 12
    if ($Ligado) { $b[0] = 2 } else {
        $b[0] = 3
        [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc()).CopyTo($b, 4)   # quando foi desligado, como o Windows grava
    }
    try {
        [Microsoft.Win32.Registry]::SetValue($Item.Aprov, $Item.Valor, $b, [Microsoft.Win32.RegistryValueKind]::Binary)
        Write-KLog "$($Item.Nome): $(if ($Ligado) { 'volta a abrir' } else { 'não abre mais' }) com o Windows" OK
        $true
    } catch { Write-KLog "$($Item.Nome): $($_.Exception.Message)" Erro; $false }
}
