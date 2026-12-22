# ============================================================
#  DNS: troca o servidor nas conexões com internet (Wi-Fi e cabo) e
#  volta ao que estava. O anterior fica em estado\dns.json.
#  Numa rede de empresa (domínio) não mexe: o PC perderia o servidor.
# ============================================================

function Get-KServidoresDns {
    @(
        [pscustomobject]@{ Id = 'Cloudflare'; Nome = 'Cloudflare'; Dica = 'O mais rápido na maioria das redes'; V4 = '1.1.1.1', '1.0.0.1'; V6 = '2606:4700:4700::1111', '2606:4700:4700::1001' }
        [pscustomobject]@{ Id = 'Google'; Nome = 'Google'; Dica = 'Estável, funciona em qualquer lugar'; V4 = '8.8.8.8', '8.8.4.4'; V6 = '2001:4860:4860::8888', '2001:4860:4860::8844' }
        [pscustomobject]@{ Id = 'Quad9'; Nome = 'Quad9 (bloqueia vírus)'; Dica = 'Recusa endereços conhecidos de golpe e vírus'; V4 = '9.9.9.9', '149.112.112.112'; V6 = '2620:fe::fe', '2620:fe::9' }
        [pscustomobject]@{ Id = 'CloudflareSeguro'; Nome = 'Cloudflare sem vírus'; Dica = 'Cloudflare que bloqueia vírus'; V4 = '1.1.1.2', '1.0.0.2'; V6 = '2606:4700:4700::1112', '2606:4700:4700::1002' }
        [pscustomobject]@{ Id = 'CloudflareFamilia'; Nome = 'Cloudflare família'; Dica = 'Bloqueia vírus e conteúdo adulto'; V4 = '1.1.1.3', '1.0.0.3'; V6 = '2606:4700:4700::1113', '2606:4700:4700::1003' }
        [pscustomobject]@{ Id = 'AdGuard'; Nome = 'AdGuard (bloqueia anúncios)'; Dica = 'Tira parte dos anúncios até em apps; algum site pode estranhar'; V4 = '94.140.14.14', '94.140.15.15'; V6 = '2a10:50c0::ad1:ff', '2a10:50c0::ad2:ff' }
    )
}

# Conexões ligadas que saem pra internet. Fixo = DNS posto à mão (vazio = automático, o do roteador)
function Get-KConexoesDns {
    foreach ($i in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ("$($i.OperationalStatus)" -ne 'Up' -or "$($i.NetworkInterfaceType)" -notmatch 'Ethernet|Wireless') { continue }
        $p = $i.GetIPProperties()
        if (-not @($p.GatewayAddresses).Count) { continue }
        $ler = { param($pilha) "$((Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\$pilha\Parameters\Interfaces\$($i.Id)" -Name NameServer -ErrorAction SilentlyContinue).NameServer)" -split '[,\s]+' | Where-Object { $_ } }
        [pscustomobject]@{ Nome = $i.Name; Id = $i.Id; Indice = $(try { $p.GetIPv4Properties().Index } catch { $p.GetIPv6Properties().Index }); V4 = @(& $ler 'Tcpip'); V6 = @(& $ler 'Tcpip6') }
    }
}

# Id do servidor em uso, 'Automatico' ou 'Outro'
function Get-KDnsAtual {
    $c = @(Get-KConexoesDns)[0]
    if (-not $c -or -not $c.V4.Count) { return 'Automatico' }
    $s = Get-KServidoresDns | Where-Object { $_.V4 -contains $c.V4[0] } | Select-Object -First 1
    if ($s) { $s.Id } else { 'Outro' }
}

function Set-KDns {
    param([Parameter(Mandatory)][string]$Id)   # um dos Get-KServidoresDns ou 'Automatico' (volta ao que estava)
    $con = @(Get-KConexoesDns)
    if (-not $con) { Write-KLog 'DNS: nenhuma conexão com internet agora' Aviso; return }
    if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) { Write-KLog 'DNS: este PC é de um domínio de empresa; trocar o DNS o tiraria da rede. Nada mudou.' Aviso; return }
    $arq = Join-Path $KB.Raiz 'estado\dns.json'
    $antes = @{}
    if (Test-Path $arq) { try { (Get-Content $arq -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $antes[$_.Name] = $_.Value } } catch {} }
    $s = Get-KServidoresDns | Where-Object Id -eq $Id
    if (-not $s -and $Id -ne 'Automatico') { Write-KLog "DNS desconhecido: $Id (use $((Get-KServidoresDns | ForEach-Object Id) -join ', ') ou Automatico)" Erro; return }
    foreach ($c in $con) {
        try {
            if ($s) {
                # Só guarda o que não foi o próprio K-Bench que pôs
                if (-not $antes.ContainsKey($c.Id)) { $antes[$c.Id] = @{ Nome = $c.Nome; V4 = @($c.V4); V6 = @($c.V6) } }
                $novo = @($s.V4) + @($s.V6)
                Set-DnsClientServerAddress -InterfaceIndex $c.Indice -ServerAddresses $novo -ErrorAction Stop
                Write-KLog "DNS de $($c.Nome): $($s.Nome) ($($s.V4 -join ', '))" OK
            } else {
                $v = @(if ($antes.ContainsKey($c.Id)) { @($antes[$c.Id].V4) + @($antes[$c.Id].V6) | Where-Object { $_ } })
                Set-DnsClientServerAddress -InterfaceIndex $c.Indice -ResetServerAddresses -ErrorAction Stop
                if ($v) { Set-DnsClientServerAddress -InterfaceIndex $c.Indice -ServerAddresses $v -ErrorAction Stop }
                $antes.Remove($c.Id)
                Write-KLog "DNS de $($c.Nome): $(if ($v) { "de volta a $($v -join ', ')" } else { 'automático (o do roteador)' })" OK
            }
        } catch { Write-KLog "DNS de $($c.Nome): $($_.Exception.Message)" Erro }
    }
    New-Item -ItemType Directory -Path (Split-Path $arq) -Force | Out-Null
    [IO.File]::WriteAllText($arq, ($antes | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
    Clear-DnsClientCache -ErrorAction SilentlyContinue
}
