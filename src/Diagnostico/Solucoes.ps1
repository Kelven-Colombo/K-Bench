# ============================================================
#  O que fazer com cada achado do diagnóstico.
#  Get-KSolucoes diz quais botões o achado ganha (regra, sem tela);
#  Invoke-KSolucao executa as que o K-Bench resolve sozinho.
#  Tipos: Resolver (roda aqui), Pagina (leva à área do K-Bench),
#         Windows (abre a tela do Windows), Peca (só trocando: é texto, não botão)
# ============================================================

function New-KSolucao {
    param([string]$Acao, [string]$Texto, [ValidateSet('Resolver', 'Pagina', 'Windows', 'Peca')][string]$Tipo = 'Resolver', [string]$Dica, [string]$Confirma, $Dados)
    [pscustomobject]@{ Acao = $Acao; Texto = $Texto; Tipo = $Tipo; Dica = $Dica; Confirma = $Confirma; Dados = $Dados; Etapa = '' }
}

function Get-KSolucoes {
    param([Parameter(Mandatory)]$Achado)
    $a = $Achado
    $ruim = $a.Status -in 'Critico', 'Atencao'

    # Estas valem também quando está tudo bem (escolher, voltar atrás, completar)
    switch ($a.Id) {
        'Inicializacao' { if ($a.Dados) { New-KSolucao 'Inicio' 'Escolher o que abre' Pagina 'Liga e desliga cada programa. Nada é apagado.' }; return }
        'PlanoEnergia' {
            if ($ruim) { New-KSolucao 'PlanoEquilibrado' 'Usar Equilibrado' -Dica 'Troca o plano agora. Dá pra voltar ao anterior aqui mesmo.' }
            elseif ($a.Dados) { New-KSolucao 'PlanoAnterior' 'Voltar ao plano anterior' -Dica 'Desfaz a troca feita pelo K-Bench' }
            return
        }
        'SemSmart' {
            New-KSolucao 'InstalarSmart' 'Instalar o leitor SMART' -Dica 'smartmontools, pelo winget. Sai pela página Programas.' `
                -Confirma "Instalar o smartmontools (gratuito, pelo winget)?`n`nÉ ele que lê o desgaste e os setores ruins do disco. Depois o K-Bench confere os discos de novo. Pra tirar, use a página Programas."
            return
        }
    }
    if (-not $ruim -and $a.Id -ne 'AppsTravando') { return }

    $historico = New-KSolucao 'Confiabilidade' 'Ver o histórico' Windows 'Monitor de Confiabilidade: o que falhou em cada dia'
    $memoria = New-KSolucao 'TesteMemoria' 'Agendar teste de memória' -Dica 'Roda antes do Windows abrir, na próxima vez que reiniciar' `
        -Confirma "Agendar o teste de memória do Windows?`n`nEle roda na próxima vez que o PC reiniciar, leva de 15 a 40 minutos e mostra o resultado depois do login. Dá pra cancelar antes de reiniciar."
    $reiniciar = New-KSolucao 'Reiniciar' 'Reiniciar agora' Windows 'Pergunta antes'
    switch ($a.Id) {
        'WindowsVersao'  { New-KSolucao 'WindowsUpdate' 'Abrir o Windows Update' Windows 'Mostra se o PC aceita o Windows 11' }
        'Memoria'        { New-KSolucao 'Peca' 'Resolve trocando a peça: mais memória' Peca; New-KSolucao 'Inicio' 'Aliviar a inicialização' Pagina 'Menos programas abertos, mais memória livre' }
        'PressaoMemoria' { New-KSolucao 'Inicio' 'Aliviar a inicialização' Pagina 'Menos programas abertos, mais memória livre' }
        'DiscoSistema'   { New-KSolucao 'Peca' 'Resolve trocando a peça: SSD' Peca }
        'Espaco' {
            if ($a.Dados -eq $env:SystemDrive.TrimEnd(':')) { New-KSolucao 'Limpeza' 'Liberar espaço' Pagina 'Abre a Limpeza e mostra quanto dá pra liberar' }
            New-KSolucao 'Armazenamento' 'Ver o que ocupa' Windows 'Configurações > Armazenamento'
        }
        'TempoLigado' {
            $reiniciar
            if ($a.Dados) {
                New-KSolucao 'InicioRapido' 'Desativar a Inicialização Rápida' -Dica 'Desligar passa a zerar o sistema. Desfazer: página Bateria e energia.' `
                    -Confirma "Desativar a Inicialização Rápida?`n`nDesligar passa a zerar o sistema de verdade; ligar pode levar alguns segundos a mais. Dá pra desfazer na página Bateria e energia."
            }
        }
        'Antivirus'      { New-KSolucao 'Programas' 'Escolher qual desinstalar' Pagina 'Abre Programas já filtrado' -Dados $a.Dados }
        'DefenderDesligado' { New-KSolucao 'Defender' 'Abrir a Segurança do Windows' Windows 'Ligue "Proteção em tempo real"' }
        'DefenderVelho'  { New-KSolucao 'AtualizarDefender' 'Atualizar agora' -Dica 'Baixa as assinaturas mais novas' }
        'Bloatware'      { New-KSolucao 'Programas' 'Escolher o que desinstalar' Pagina 'Abre Programas já filtrado' -Dados $a.Dados }
        'Disco'          { New-KSolucao 'Peca' $(if ($a.Status -eq 'Critico') { 'Copie os arquivos e troque o disco' } else { 'Mantenha uma cópia dos arquivos em dia' }) Peca }
        'Desligamentos'  { $historico; $memoria }
        'TelasAzuis'     { $memoria; $historico }
        'Whea'           { $memoria; $historico }
        'ErrosDisco'     { New-KSolucao 'VerificarDisco' 'Verificar o disco' -Dica 'Procura erros no volume do Windows, sem reiniciar' }
        'Estabilidade'   { $historico; New-KSolucao 'RepararWindows' 'Reparar o Windows' -Dica 'Ponto de restauração, DISM e SFC' `
                               -Confirma "Reparar os arquivos do Windows?`n`nCria um ponto de restauração e roda DISM e SFC. Leva de 10 a 40 minutos; dá pra continuar usando o PC." }
        'AppsTravando'   { New-KSolucao 'AtualizarApps' 'Atualizar os programas' Pagina 'Abre Programas nos que têm versão nova'; $historico }
        'Dispositivos'   { New-KSolucao 'Drivers' 'Procurar drivers' Pagina 'Abre Drivers e já procura' }
        'Bateria' {
            if ($a.Status -eq 'Critico') { New-KSolucao 'Peca' 'Resolve trocando a peça: bateria' Peca }
            New-KSolucao 'Bateria' 'Ver como gastar menos' Pagina 'Abre a análise de bateria e energia'
        }
        'Reinicio'       { $reiniciar }
    }
}

# Põe em cada achado as soluções e de qual verificação ele veio (pra conferir só ela depois)
function Add-KSolucoes([object[]]$Achados, [string]$Etapa) {
    foreach ($a in $Achados) {
        if (-not $a) { continue }
        $a.Etapa = $Etapa
        $a.Solucoes = @(Get-KSolucoes $a)
        foreach ($s in $a.Solucoes) { $s.Etapa = $Etapa }
        $a
    }
}

# ── Execução (só as do tipo Resolver) ──────────────────────────
# Devolve @{ Feito; Nota; Solucoes }: nota e botões novos quando conferir de novo não mudaria nada
function Invoke-KSolucao {
    param([Parameter(Mandatory)][string]$Acao)
    $r = @{ Feito = $false; Nota = ''; Solucoes = $null }
    switch ($Acao) {
        'PlanoEquilibrado' { $r.Feito = Set-KPlanoEquilibrado }
        'PlanoAnterior'    { $r.Feito = Restore-KPlanoAnterior }
        'InicioRapido'     {
            Invoke-KCorrecaoEnergia 'FastStartup'
            $r.Feito = (Get-KValorReg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled') -ne 1
        }
        'AtualizarDefender' {
            Write-KLog 'Atualizando as assinaturas do Defender' Info
            try { Update-MpSignature -ErrorAction Stop; $r.Feito = $true; Write-KLog 'Assinaturas atualizadas' OK }
            catch { Write-KLog "Não atualizou: $($_.Exception.Message)" Erro }
        }
        'InstalarSmart' {
            $p = [pscustomobject]@{ Nome = 'smartmontools'; Id = 'smartmontools'; Fonte = 'winget'; Pacote = 'smartmontools.smartmontools'; Custom = ''; Override = '' }
            $r.Feito = (Install-KPrograma $p) -ne 'Erro' -and [bool](Find-KSmartctl)
        }
        'TesteMemoria' {
            $x = Invoke-KNativo bcdedit.exe '/bootsequence', '{memdiag}' -SemLog
            $r.Feito = $x.Codigo -eq 0
            if ($r.Feito) {
                Write-KLog 'Teste de memória agendado pro próximo reinício' OK
                $r.Nota = 'Teste de memória agendado: roda quando o PC reiniciar e mostra o resultado depois do login.'
                $r.Solucoes = @((New-KSolucao 'Reiniciar' 'Reiniciar agora' Windows 'Pergunta antes'), (New-KSolucao 'CancelarMemoria' 'Cancelar o teste'))
            } else { Write-KLog 'Não foi possível agendar o teste de memória' Erro }
        }
        'CancelarMemoria' {
            $x = Invoke-KNativo bcdedit.exe '/deletevalue', '{bootmgr}', 'bootsequence' -SemLog
            $r.Feito = $x.Codigo -eq 0
            if ($r.Feito) { Write-KLog 'Teste de memória cancelado' OK } else { Write-KLog 'Não havia teste agendado' Aviso }
        }
        'VerificarDisco' {
            Test-KSistemaArquivos
            $r.Feito = $true
            $r.Nota = 'Volume do Windows verificado; o resultado está no log abaixo. Os erros antigos continuam contando por 30 dias.'
        }
        'RepararWindows' {
            Invoke-KManutencao -Modo Completa -Etapas 'PontoRestauracao', 'Dism', 'Sfc'
            $r.Feito = $true
            $r.Nota = 'Reparo executado; o resultado está no log abaixo. O índice leva alguns dias pra subir.'
        }
        default { Write-KLog "Solução desconhecida: $Acao" Erro }
    }
    [pscustomobject]$r
}

# ── Plano de energia (guarda o anterior) ───────────────────────
function Get-KArquivoPlano { Join-Path $KB.Raiz 'estado\plano-energia.txt' }
function Get-KPlanoEquilibrado { '381b4222-f694-41f0-9685-ff5bb260df2e' }
function Get-KPlanoAtivo { if (((powercfg.exe /getactivescheme) -join ' ') -match '([0-9a-f]{8}-[0-9a-f-]{27})') { $Matches[1] } }

# O plano de antes da troca, se o Equilibrado posto pelo K-Bench ainda é o que vale
function Get-KPlanoAnterior([string]$Ativo) {
    $arq = Get-KArquivoPlano
    if ($Ativo -ne (Get-KPlanoEquilibrado) -or -not (Test-Path -LiteralPath $arq)) { return }
    $g = "$(Get-Content -LiteralPath $arq -Raw -ErrorAction SilentlyContinue)".Trim()
    if ($g -match '^[0-9a-f]{8}-[0-9a-f-]{27}$') { $g }
}

function Set-KPlanoEquilibrado {
    $eq = Get-KPlanoEquilibrado
    $antes = Get-KPlanoAtivo
    if ($antes -eq $eq) { return $true }
    # O jeito de voltar é gravado antes de trocar
    $arq = Get-KArquivoPlano
    try { New-Item -ItemType Directory (Split-Path $arq) -Force | Out-Null; [IO.File]::WriteAllText($arq, $antes) }
    catch { Write-KLog "Plano não trocado (não deu pra guardar o atual): $($_.Exception.Message)" Erro; return $false }
    powercfg.exe /setactive $eq 2>$null | Out-Null
    if ((Get-KPlanoAtivo) -ne $eq) {   # o fabricante tirou o Equilibrado: recria do modelo do Windows
        powercfg.exe /duplicatescheme $eq $eq 2>$null | Out-Null
        powercfg.exe /setactive $eq 2>$null | Out-Null
    }
    $ok = (Get-KPlanoAtivo) -eq $eq
    if ($ok) { Write-KLog 'Plano de energia: Equilibrado' OK } else { Remove-Item -LiteralPath $arq -ErrorAction SilentlyContinue; Write-KLog 'O Windows não aceitou o plano Equilibrado' Erro }
    $ok
}

function Restore-KPlanoAnterior {
    $antes = Get-KPlanoAnterior (Get-KPlanoAtivo)
    if (-not $antes) { Write-KLog 'Nenhum plano anterior guardado' Aviso; return $false }
    powercfg.exe /setactive $antes 2>$null | Out-Null
    $ok = (Get-KPlanoAtivo) -eq $antes
    if ($ok) { Remove-Item -LiteralPath (Get-KArquivoPlano) -ErrorAction SilentlyContinue; Write-KLog 'Plano de energia anterior de volta' OK }
    else { Write-KLog 'O plano anterior não existe mais' Erro }
    $ok
}
