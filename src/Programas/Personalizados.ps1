# ============================================================
#  Lista de pacotes editável: o que o usuário adiciona (linha do
#  winget ou do Chocolatey) e o que ele tira da lista padrão.
#  Fica em C:\ProgramData\K-Bench\estado\pacotes.json:
#    { "Personalizados": [ {Id, Nome, Descricao, Categoria, Pacote, Fonte, Site} ], "Ocultos": [ "Id", ... ] }
# ============================================================

function Get-KArquivoPacotes { Join-Path $KB.Raiz 'estado\pacotes.json' }

function Get-KConfigPacotes {
    $cfg = @{ Personalizados = @(); Ocultos = @() }
    $arq = Get-KArquivoPacotes
    if (Test-Path -LiteralPath $arq) {
        try {
            $j = Get-Content -LiteralPath $arq -Raw -Encoding UTF8 | ConvertFrom-Json
            $cfg.Personalizados = @($j.Personalizados | Where-Object { $_ -and $_.Id -and $_.Pacote })
            $cfg.Ocultos = @($j.Ocultos | Where-Object { $_ })
        } catch { Write-KLog "pacotes.json ilegível: $($_.Exception.Message)" Aviso }
    }
    $cfg
}

function Save-KConfigPacotes($Cfg) {
    $arq = Get-KArquivoPacotes
    New-Item -ItemType Directory -Path (Split-Path $arq) -Force | Out-Null
    $o = [ordered]@{ Personalizados = @($Cfg.Personalizados); Ocultos = @($Cfg.Ocultos | Select-Object -Unique) }
    [IO.File]::WriteAllText($arq, (ConvertTo-Json $o -Depth 5), (New-Object Text.UTF8Encoding $false))
}

# "winget install -e --id Mozilla.Firefox", "choco install vlc 7zip -y", "Mozilla.Firefox"...
# → uma entrada por pacote: @{ Gerenciador = winget|choco; Id; Fonte }
function ConvertFrom-KLinhaPacote([string]$Texto) {
    foreach ($linha in $Texto -split '[\r\n;]+|&&') {
        $tk = @([regex]::Matches($linha.Trim(), '"[^"]*"|''[^'']*''|\S+') | ForEach-Object { $_.Value.Trim('"', "'") } | Where-Object { $_ })
        if (-not $tk) { continue }
        $ger = 'winget'
        if ($tk[0] -match '^(winget|choco|cinst)(\.exe)?$') {
            $ger = if ($Matches[1] -eq 'winget') { 'winget' } else { 'choco' }
            $tk = @($tk | Select-Object -Skip 1)
            if ($Matches[1] -eq 'cinst') { $tk = @('install') + $tk }
        }
        if ($tk -and $tk[0] -in 'install', 'add', 'i', 'upgrade', 'show') { $tk = @($tk | Select-Object -Skip 1) }
        $ids = @(); $fonte = $null
        $comValor = '^(--?(version|v|scope|override|custom|location|l|architecture|a|locale|log|o|header|installer-type|params|package-parameters|install-arguments|ia|ua|source-name|cache|c))$'
        for ($i = 0; $i -lt $tk.Count; $i++) {
            $t = $tk[$i]
            if ($t -match '^--?(id|query|q)(=(.+))?$') { if ($Matches[3]) { $ids += $Matches[3] } elseif ($i + 1 -lt $tk.Count) { $ids += $tk[++$i] }; continue }
            if ($t -match '^--?(source|s)(=(.+))?$') { $fonte = if ($Matches[3]) { $Matches[3] } elseif ($i + 1 -lt $tk.Count) { $tk[++$i] }; continue }
            if ($t -match $comValor) { $i++; continue }
            if ($t -match '^-') { continue }
            $ids += $t
        }
        foreach ($id in $ids) {
            # Ids da Microsoft Store (9NKSQGP7F2NH) vêm da fonte msstore
            $f = if ($ger -eq 'choco') { 'choco' } elseif ($fonte) { $fonte } elseif ($id -match '^[0-9A-Z]{12}$') { 'msstore' } else { 'winget' }
            [pscustomobject]@{ Gerenciador = $ger; Id = $id; Fonte = $f }
        }
    }
}

# Categoria pelas marcas (tags) e pela descrição do pacote; $null = o usuário escolhe
function Get-KCategoriaSugerida([string[]]$Tags, [string]$Texto) {
    $t = (" $(@($Tags) -join ' ') $Texto ").ToLower()
    $regras = [ordered]@{
        'Navegadores'            = 'browser|navegador|chromium|web-browser'
        'Desenvolvimento'        = 'developer|development|programming|\bide\b|compiler|\bsdk\b|\bgit\b|python|nodejs|java|devops|terminal|editor de c[oó]digo|code-editor'
        'Jogos'                  = '\bgame|gaming|jogo|launcher de jogos|emulator'
        'Acesso remoto'          = 'remote|remoto|\bvnc\b|\brdp\b|remote-desktop'
        'Nuvem e comunicação'    = 'chat|messag|mensag|cloud|nuvem|\bsync|video-call|voip|meeting|e-?mail|social'
        'Documentos e Office'    = 'office|\bpdf\b|document|word|spreadsheet|planilha|ebook|reader|notes'
        'Design e mídia'         = 'media|video|vídeo|audio|áudio|music|música|player|image|imagem|photo|graphic|design|codec|stream|record|screenshot'
        'Ferramentas do técnico' = 'hardware|benchmark|\bdisk\b|sensor|driver|diagnos|antivirus|malware|security|usb|bios|monitor'
        'Utilitários'            = 'utility|utilit|zip|archive|compress|clipboard|file-manager|password|senha|search|backup|torrent'
        'Runtimes'               = 'runtime|redistributable|framework|vcredist'
    }
    foreach ($c in $regras.Keys) { if ($t -match $regras[$c]) { return $c } }
    $null
}

function Get-KCategoriasPacotes {
    @('Runtimes', 'Navegadores', 'Documentos e Office', 'Nuvem e comunicação', 'Design e mídia', 'Utilitários', 'Acesso remoto', 'Ferramentas do técnico', 'Jogos', 'Desenvolvimento') +
        @((Get-KConfigPacotes).Personalizados | ForEach-Object Categoria) | Where-Object { $_ } | Select-Object -Unique
}

# Busca os dados do pacote (winget show / API do Chocolatey) pra preencher o formulário
function Find-KPacote([string]$Texto) {
    foreach ($e in ConvertFrom-KLinhaPacote $Texto) {
        $info = if ($e.Gerenciador -eq 'choco') { Get-KInfoChoco $e.Id } else { Get-KInfoWinget $e.Id $(if ($e.Fonte -ne 'winget') { $e.Fonte }) }
        if (-not $info) {
            Write-KLog "$($e.Id): não achei no $(if ($e.Gerenciador -eq 'choco') { 'Chocolatey' } else { 'winget' })" Aviso
            continue
        }
        $existe = Get-KProgramas | Where-Object { @($_.Pacote -split ',') -contains $info.Id -and $_.Fonte -eq $e.Fonte } | Select-Object -First 1
        [pscustomobject]@{
            Pacote = $info.Id; Fonte = $e.Fonte; Nome = $info.Nome; Editor = $info.Editor; Descricao = $info.Descricao
            Site = $info.Site; Categoria = Get-KCategoriaSugerida $info.Tags "$($info.Nome) $($info.Descricao)"
            JaNaLista = $existe
        }
    }
}

function Add-KPacotePersonalizado {
    param([Parameter(Mandatory)][string]$Pacote, [Parameter(Mandatory)][string]$Fonte, [string]$Nome, [string]$Descricao, [string]$Categoria = 'Utilitários', [string]$Site)
    $cfg = Get-KConfigPacotes
    # Já existe na lista padrão (escondido): só volta a mostrar
    $padrao = Get-KCatalogoProgramas | Where-Object { @($_.Pacote -split ',') -contains $Pacote -and $_.Fonte -eq $Fonte } | Select-Object -First 1
    if ($padrao) {
        $cfg.Ocultos = @($cfg.Ocultos | Where-Object { $_ -ne $padrao.Id })
        Save-KConfigPacotes $cfg
        return $padrao.Id
    }
    $id = if ($Fonte -eq 'choco') { "choco:$Pacote" } else { $Pacote }
    $novo = [pscustomobject]@{ Id = $id; Nome = $(if ($Nome) { $Nome } else { $Pacote }); Descricao = "$Descricao"; Categoria = $Categoria
                               Pacote = $Pacote; Fonte = $Fonte; Site = "$Site" }
    $cfg.Personalizados = @($cfg.Personalizados | Where-Object { $_.Id -ne $id }) + $novo
    Save-KConfigPacotes $cfg
    Write-KLog "$($novo.Nome) adicionado em $Categoria" OK
    $id
}

# Tira da lista: o que o usuário adicionou some; o da lista padrão fica escondido (dá pra restaurar)
function Remove-KPacoteDaLista([Parameter(Mandatory)][string]$Id) {
    $cfg = Get-KConfigPacotes
    if ($cfg.Personalizados | Where-Object Id -eq $Id) { $cfg.Personalizados = @($cfg.Personalizados | Where-Object Id -ne $Id) }
    else { $cfg.Ocultos = @($cfg.Ocultos) + $Id }
    Save-KConfigPacotes $cfg
}

function Restore-KPacotesOcultos {
    $cfg = Get-KConfigPacotes
    $cfg.Ocultos = @()
    Save-KConfigPacotes $cfg
}

# Busca pelo nome nos dois gerenciadores (winget com a Microsoft Store, e Chocolatey).
# Marca o que já está na lista de pacotes, pra tela mostrar em vez de duplicar.
function Search-KPacotes([string]$Texto, [int]$Max = 12) {
    $t = "$Texto".Trim()
    if (-not $t) { return }
    $lista = @(Get-KProgramas)
    # O winget devolve até ~50 e nem sempre o principal vem antes (Firefox vem depois dos idiomas): pega todos e corta depois de ordenar
    $res = @(@(Search-KWinget $t) + @(Search-KChoco $t $Max))
    $saida = foreach ($r in $res) {
        $na = $lista | Where-Object { @($_.Pacote -split ',') -contains $r.Id -and $_.Fonte -eq $r.Fonte } | Select-Object -First 1
        $n = Get-KNotaPacote $t $r
        [pscustomobject]@{
            Nome = $r.Nome; Pacote = $r.Id; Fonte = $r.Fonte; Versao = $r.Versao
            Descricao = $(if ($r.PSObject.Properties['Descricao']) { $r.Descricao }); Site = $(if ($r.PSObject.Properties['Site']) { $r.Site })
            NaLista = $na; Nota = $n.Nota; Avisos = $n.Avisos; Recomendado = $false
            Downloads = $(if ($r.PSObject.Properties['Downloads']) { $r.Downloads } else { 0 })
        }
    }
    # Cada gerenciador em ordem do mais recomendado; o melhor de todos (winget primeiro, se for bom) leva a pílula
    $saida = @(@($saida | Where-Object Fonte -ne 'choco' | Sort-Object @{ e = 'Nota'; Descending = $true } | Select-Object -First $Max) +
               @($saida | Where-Object Fonte -eq 'choco' | Sort-Object @{ e = 'Nota'; Descending = $true }, @{ e = 'Downloads'; Descending = $true }))
    $melhor = $saida | Where-Object { $_.Nota -ge 50 -and -not $_.Avisos } | Sort-Object @{ e = { $_.Nota + $(if ($_.Fonte -ne 'choco') { 15 } else { 0 }) }; Descending = $true } | Select-Object -First 1
    if ($melhor) { $melhor.Recomendado = $true }
    $saida
}

# Nota do resultado pra ordenar: quanto o nome e o Id batem com o que foi buscado,
# menos variantes que quase nunca são as certas (versão chinesa, beta, portátil, outro idioma, achado só pela marca).
function Get-KNotaPacote([string]$Busca, $R) {
    $limpa = { param($x) ("$x".ToLower() -replace '[^a-z0-9]', '') }
    $q = & $limpa $Busca
    $nome = & $limpa ($R.Nome -replace '\s*\([^)]*\)\s*$', '')
    $segs = @("$($R.Id)" -split '\.')
    $nota = 0; $avisos = @()
    if ($nome -eq $q) { $nota += 50 } elseif ($nome.StartsWith($q)) { $nota += 25 } elseif ($nome.Contains($q)) { $nota += 10 }
    if ($R.Fonte -eq 'choco') {
        $id = & $limpa $R.Id
        if ($id -eq $q) { $nota += 40 } elseif ($id.StartsWith($q)) { $nota += 15 }
    } elseif ($R.Fonte -eq 'winget' -and $segs.Count -ge 2) {
        # Fabricante.Programa: "Canva.Canva", "Mozilla.Firefox", "VideoLAN.VLC"
        $fab = & $limpa $segs[0]; $prog = & $limpa $segs[1]
        if ($prog -eq $q) { $nota += 30 }
        if ($fab -eq $q) { $nota += 20 }
        if ($fab -eq $prog) { $nota += 10 }
        if ($segs.Count -eq 2) { $nota += 5 }   # o pacote "principal", sem sufixo
    }
    # Como o winget achou: pelo apelido oficial (Moniker: firefox) é bom sinal; só por uma marca (Tag) é app de terceiro
    if ($R.PSObject.Properties['Correspondencia']) {
        if ($R.Correspondencia -match "^(Moniker|Apelido):\s*$([regex]::Escape($Busca.Trim()))$") { $nota += 20 }
        elseif ($R.Correspondencia -match '^(Tag|Marca)') { $nota -= 20 }
    }
    $texto = " $($R.Id) $($R.Nome) "
    if ($texto -match '(?i)\.(CN|China)\b|\((China|CN)\)|\bChina\b') { $nota -= 45; $avisos += 'Versão chinesa' }
    elseif ($R.Fonte -eq 'winget' -and $segs.Count -ge 3 -and $segs[-1] -match '^[a-z]{2,3}(-[A-Za-z]{2,8})?$') {
        # Pacote por idioma (Mozilla.Firefox.pt-BR): o em português é o certo pro Brasil
        if ($segs[-1] -match '^pt-BR$') { $nota += 10 } else { $nota -= 25; $avisos += 'Outro idioma' }
    }
    elseif ($R.Fonte -eq 'winget' -and $segs.Count -ge 3) { $nota -= 10 }   # variante (ESR, MSIX, Nightly…): o principal vem antes
    if ($texto -match '(?i)\b(beta|preview|nightly|insiders?|canary|alpha|dev|developer edition|rc)\b') { $nota -= 30; $avisos += 'Beta / teste' }
    if ($texto -match '(?i)\bportable\b|port[aá]til') { $nota -= 10; $avisos += 'Portátil' }
    if ($texto -match '(?i)\bdeprecated\b') { $nota -= 60; $avisos += 'Descontinuado' }
    if ($R.Fonte -eq 'msstore') { $nota -= 5 }
    @{ Nota = $nota; Avisos = $avisos }
}

# Linha de instalação equivalente (pra "Pôr na lista", que busca os dados completos do pacote)
function Get-KLinhaPacote([string]$Pacote, [string]$Fonte) {
    if ($Fonte -eq 'choco') { "choco install $Pacote" } else { "winget install --id $Pacote --source $Fonte" }
}
