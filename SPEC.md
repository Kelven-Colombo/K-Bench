# K-Bench — Especificação

> Bancada de técnico para Windows: manutenção, diagnóstico, debloat, programas,
> runtimes e drivers, com perfis por tipo de atendimento.
> Substitui o WinUtil (Chris Titus) e evolui o `Manutencao-Windows.ps1` (v2).

Status: especificação levantada em 18/11/2026. Nada implementado ainda.

---

## 1. Decisões gerais

| Tema | Decisão |
|---|---|
| Tecnologia | PowerShell 5.1 + WPF (XAML). Roda em qualquer Windows sem instalar nada. |
| Interface | GUI (abas, checkboxes, presets) **e** CLI: os mesmos módulos rodam por parâmetro (silencioso/agendado). |
| Windows | **Foco no Windows 11** (~90% dos casos). Win 10 = melhor esforço: recurso exclusivo do 11 fica oculto no 10, nunca limita o projeto. |
| Distribuição | Repositório **público** no GitHub + one-liner `irm <url>/install.ps1 \| iex`. |
| Instaladores | Nunca hospedados no repo. Baixados na hora da fonte oficial (winget, site do fabricante). |
| Segredos | Nada sensível no repo (senhas, chaves, dados da loja). |
| Perfis | Criados/editados **dentro do programa** ("Salvar como perfil"). |
| Desfazer | **Por tweak**: cada ajuste sabe se reverter, + ponto de restauração antes de aplicar. |
| Visual | Inspirado no macOS: barra lateral escura, cartões arredondados, interruptores. Claro, escuro ou o do sistema (padrão). **Uma cor por área** (`src\Gui\Areas.ps1`) no menu, nos botões, nas abas e num fio embaixo do cabeçalho, que é liso e neutro como a barra de título; crítico, atenção e ok têm cor fixa. |
| Movimento | Curto, só opacidade e deslocamento (`src\Gui\Animacoes.ps1`): troca de tela, cascata do resultado, item resolvido, interruptor e botões. Desliga junto com os "Efeitos de animação" do Windows e em PC sem aceleração de vídeo. |
| Atendimentos/relatório pro cliente | Fora do escopo por enquanto. |

## 2. Módulos

### 2.1 Manutenção (evolução do script v2) — **MVP**
- Modos **Rápida** (semanal) e **Completa** (reparo), como hoje.
- Correções sobre a v2:
  - `Repair-Volume -Scan` no lugar de `chkdsk /scan`; `-SpotFix` quando possível (em vez de `fsutil dirty set`).
  - Verificar resultado do SFC: extrair linhas `[SR]` do `CBS.log` → "limpo / corrigido / não corrigível".
  - DISM com `-FonteISO` opcional (`install.wim` do pendrive) quando o WU falha (0x800f081f).
  - `DISM /StartComponentCleanup` (WinSxS) além do cleanmgr.
  - Remover pastas vazias nos temporários.
  - Ponto de restauração antes do modo Completa.
  - `-Silencioso`: sem `Read-Host`/`Pause`.
- Reparos direcionados (menu): reset do Windows Update, reset de rede, WMI,
  índice de pesquisa, cache de ícones, spooler de impressão, apps da Store,
  agendar teste de memória.
- Guiar reparo in-place (ISO "manter arquivos e apps" / "Corrigir problemas usando o Windows Update").

### 2.2 Diagnóstico — **MVP**
Objetivo: explicar **por que** o PC está lento, não só limpar.
- Disco do sistema em HDD (→ recomendar SSD), RAM total e pressão de memória.
- Programas na inicialização (Run, Startup, tarefas agendadas e serviços de terceiros).
- Bloatware / antivírus duplicado (McAfee, Norton + Defender, utilitários OEM).
- Uptime (Inicialização Rápida), plano de energia.
- SMART real via `smartctl` (setores realocados/pendentes, NVMe % usado) com veredito.
- Eventos: WHEA, disco (7/51/153), Kernel-Power 41, minidumps (BSOD).
- Monitor de Confiabilidade (apps que mais travam), drivers com erro (`Get-PnpDevice`).
- Bateria (capacidade vs. fábrica + `powercfg /batteryreport`).
- Saída: resumo na tela + relatório HTML local para o técnico.
- **Todo problema traz o que fazer** (`Solucoes.ps1`, um teste garante): resolver ali mesmo (plano Equilibrado, Inicialização Rápida,
  assinaturas do Defender, teste de memória, leitor SMART, verificar o disco, DISM/SFC), abrir a página certa já filtrada
  (Limpeza, Programas, Drivers, Bateria) ou a tela do Windows. Peça gasta vira texto, não botão. O que mexe em segurança só abre a tela.
- **Programas na inicialização:** liga/desliga por programa, no mesmo lugar do Gerenciador de Tarefas (`StartupApproved`); nada é apagado.
- Resolveu, só aquela verificação roda de novo (`Invoke-KVerificacao`); ao voltar de outra página ou do Windows, também. O relatório sai atualizado.

### 2.2.1 Bateria e energia (notebooks) — entregue junto com a F1
- Diagnóstico: saúde e ciclos, limite de carga (80%), consumo real em W pelas descargas do relatório do Windows,
  perda na suspensão, desligamentos incompletos (Kernel-Power 41 + `SleepInProgress`), Inicialização Rápida,
  ação da tampa, turbo/EPP/modo de energia na bateria, dispositivos e origens de ativação,
  GPU dedicada (estado D0/D3 + processos segurando ela), serviços que gastam à toa, CPU em repouso.
- Correções com desfazer (valor anterior em `C:\ProgramData\K-Bench\estado\energia.json`):
  Inicialização Rápida, turbo desligado na bateria, EPP 70, modo "Melhor eficiência",
  tela apaga em 5 min, timers de ativação, PCIe/USB, Wake-on-LAN,
  serviços Intel (PresentMon manual, Energy Server desativado), agentes de fabricante que pedem timer de 1 ms
  (detectados na Análise de 60 s e mapeados pra serviço/tarefa de logon).
- **Preferências** (`Test-KPreferenciaEnergia`): tampa suspende, suspender após 15 min e hibernar após 1 h. O dono não gosta delas como
  correção: nunca são recomendadas, contadas nem religadas, e o diagnóstico só mostra como estão. Só mudam se a pessoa ligar.
- **Dois cenários** (`Get-KCenarioCorrecao`): *Na tomada* (modo Melhor desempenho; turbo agressivo, EPP 0, nenhum núcleo
  estacionado, resfriamento ativo; PCIe, Wi-Fi e vídeo Intel sem economia), *Na bateria* (as de cima, mais vídeo Intel, Wi-Fi e
  Economia de energia em 30%) e *Nos dois*. Ficam nos valores AC e DC do plano: quem troca é o Windows, na hora em que o
  carregador entra ou sai, sem nada do K-Bench rodando.
- **USB e disco externo** por contexto: na tomada, sem suspensão, sem economia no link USB 3 e disco sem desligar (jogos no SSD externo,
  receptores no hub); na bateria, suspensão ligada, link em economia máxima e disco parado após 5 min.
- O EPP da tomada é gravado no plano **e** no modo "Melhor desempenho": com um modo ligado, vale o valor dele por cima do plano.
- Depois de gravar, cada ajuste é lido de volta. O diagnóstico aponta outro programa que muda a energia (eventos 12 e 51 do
  UserModePowerService) e monitor ligado na placa dedicada (ela não dorme enquanto ele estiver lá).
- A situação de cada correção olha o estado real do Windows: "Não pegou" quando foi registrada mas não teve efeito.
  Modo de energia via API `powrprof` (`PowerSetUserConfiguredDCPowerMode`); o registro é ignorado pelo Windows.
- Antes/depois: consumo (W) e Kernel-Power 41 comparados a partir da data da primeira correção.
- Ferramentas: `powercfg /energy` (60 s, lido por classe CSS) e relatório de bateria do Windows.
- Acer sem app do fabricante: limite de carga de 80% e calibração pela classe WMI `root\wmi\BatteryControl`
  ({79772EC5-04B1-4bfd-843C-61E7F77B6CC9}, a mesma do driver acer-wmi-battery do Linux). Gravado na BIOS/EC.
- Acer Nitro/Predator sem NitroSense (`src\Bateria\AcerPotencia.ps1`): perfil de potência (misc 0x0B), ventoinhas no automático
  ou no máximo, temperaturas e rotação pela classe `root\wmi\AcerGamingFunction`, com os números do driver acer-wmi do Linux.
  Testado no ANV15-51 (BIOS 1.60) em 25/12/2026: ventoinhas, Desempenho e a troca com o carregador funcionam; o Turbo é recusado.
  Só grava em modelo da lista daquele driver, depois de ler um perfil conhecido, e relê. Rotação fixa manual fica de fora:
  baixa demais, impede a ventoinha de reagir ao calor. A BIOS guarda um perfil só; a troca com o carregador é uma tarefa do
  Windows (evento 105 do Kernel-Power, ligar e acordar), com o comando escrito nela, sem arquivo solto rodando como SYSTEM.
- Teste de consumo guiado (parado / vídeo / navegação, brilho fixo em 40%): W pela taxa do controlador (`root\wmi BatteryStatus.DischargeRate`)
  e comparação com a queda da carga restante pra detectar **medidor da bateria descalibrado** (% despenca com consumo normal).
  O controlador pode congelar a leitura por até um minuto: aí vale a carga que saiu. O medidor RAPL separa processador do resto.
  A tela fica ligada durante o teste, e fase de vídeo ou navegação em que ninguém mexeu no PC não conta.
- Monitor na placa dedicada: pelo monitor presente cujo pai é a placa; a resolução do Win32_VideoController fica velha.

### 2.3 Debloat + tweaks — **entregue (v1, 19/11/2026)**
- Níveis: Seguro / Recomendado / Agressivo + Preferência (nunca marcado por nível). OneDrive removido; Edge só silenciado.
- Catálogo como função PowerShell (`src\Tweaks\Catalogo.ps1`) em vez de JSON: viaja no arquivo único e no runspace.
- Ajustes de HKCU também vão pro usuário padrão (contas novas). Situação "O Windows desfez" quando uma atualização reverte.
- Apps removidos: o desfazer tenta re-registrar e, se não der, abre a página na Microsoft Store.
- Remover apps inúteis, telemetria, Copilot/recomendações, ajustes do Explorer, plano de energia etc.
- Cada tweak: nome, descrição clara, categoria, versão mínima do Windows, **aplicar** e **desfazer**.
- Modelo declarativo (ver §4) para o desfazer ser automático e o valor original ficar salvo.

### 2.4 Programas — **entregue (v1, 19/11/2026)**
- Catálogo em `src\Programas\Catalogo.ps1` (~40 programas + runtimes), presets Básico / MC Serviços / Técnico / Runtimes.
- Situação lida do `winget export` (JSON, independe do idioma), Click-to-Run (Office) e recursos do Windows.
- Instala pra máquina toda (`--scope machine`) e cai pro escopo de usuário só quando o pacote não tem outro.
  Pacote de usuário é desinstalado sem elevação por uma tarefa agendada temporária (o winget elevado recusa).
- Microsoft 365: `setup.exe` do CDN oficial, com assinatura da Microsoft conferida; sem OneDrive/Teams/Access/Publisher.
- Sem winget (LTSC, Windows recém-instalado): registra o App Installer ou baixa de aka.ms/getwinget.
- Catálogo via **winget**, com categorias e presets.
- Microsoft 365 via **ODT** (Office Deployment Tool) com XML pronto. Ativação = conta/licença do cliente.
- Instaladores fora do winget: baixados da URL oficial do fabricante.
- Preferência por gratuitos/open source (ex.: Affinity em vez de Adobe).

### 2.4.0 Programas e Pacotes (v1.2, 03/12/2026)
- Aba **Programas** = gerenciador do que está instalado: lista com ícone, versão, atualização disponível (winget),
  filtro "Com atualização", atualizar (um, vários ou todos) e desinstalar completo (abaixo).
- Aba **Pacotes** (antiga Programas) = catálogo pra instalar, com ícone do site oficial (favicon em cache) e presets.
  WhatsApp **Beta** (Store 9NBDXK71NK08) é o padrão; o normal continua no catálogo. Categoria Inteligência artificial:
  ChatGPT (OpenAI.ChatGPT), Claude (Anthropic.Claude) e Gemini (Google.GeminiDesktop), todos de fonte oficial.
- Listas com caixinha (Programas, Drivers): cada clique alterna só aquela linha; Shift marca o intervalo.
- Ícone: K de três pílulas (haste branca, braços azul e rosa-violeta) no fundo grafite. O logo é vetorial, no `gui\MainWindow.xaml` (recurso `Logo`: janela, barra de tarefas e menu lateral);
  `tools\New-KIcone.ps1` gera o `launcher\kbench.ico` a partir dele.
  Dá pra tirar qualquer pacote da lista (os padrão ficam ocultos e voltam em "Mostrar ocultos") e adicionar outro
  colando a linha do winget ou do Chocolatey: o K-Bench lê nome, descrição e site, sugere a categoria e deixa trocar.
  Fica em `estado\pacotes.json`. Chocolatey é instalado pelo instalador oficial só quando um pacote dele é usado.
  **Procurar na internet** (botão, ou Enter no filtro): busca pelo nome no winget (com a Microsoft Store) e na API do
  Chocolatey, lista os resultados separados por gerenciador e deixa **Instalar** direto (sem pôr na lista) ou **Pôr na
  lista** (vai pro formulário de categoria). Resultado que já está na lista aparece marcado. (v1.4.0)
  Resultados em ordem do mais recomendado: nome e Id batendo com a busca (Fabricante.Programa, apelido oficial do winget)
  sobem; versão chinesa, outro idioma (o pt-BR sobe), beta/nightly, portátil, descontinuado e achado só por marca descem,
  com pílula de aviso. O melhor (winget antes do Chocolatey) leva a pílula "Recomendado". (v1.4.1)
- Instalação "pra máquina toda" pula o instalador portátil: quando o winget só tem o `portable` (zip numa pasta dele,
  sem atalho; o Telegram é assim), instala o instalador normal pro usuário. Se o K-Bench estiver elevado com outra
  conta (admin do técnico), a instalação por usuário roda como o usuário logado, pra cair no perfil certo. (v1.4.2)
- Listas de marcar com a mesma barra (`Initialize-KBarraSelecao`): "Marcar tudo · Desmarcar tudo" e, onde há sugestão
  do K-Bench, um botão que volta a ela ("Só os certos" nos rastros). Marcar pega só o que está aparecendo (respeita o
  filtro); desmarcar pega tudo. Em Pacotes, Programas, rastros, Drivers (só as atualizações), Limpeza, Manutenção e
  Reparos. (v1.4.2)
- Terminal ao vivo: aberto por uma tarefa, fica minimizado na barra (pelo conhost, que respeita o minimizado) e não rouba
  o foco; ligado pela chave, abre na frente. (v1.4.1)
- Progresso real: etapas aninhadas ("Instalando: Chrome (2 de 4)") + o % que winget, DISM, SFC e downloads mostram;
  aparece na barra, com número, e no ícone da barra de tarefas.
- Velocidade: runspaces abertos uma vez e reaproveitados; listas carregam em segundo plano ao abrir a janela;
  verificação dos ajustes, do .NET 3.5 e da confiabilidade sem as consultas lentas (de ~10 s pra milissegundos).

### 2.4.1 Desinstalador completo (tipo Revo) — **entregue (v1, 19/11/2026)**
- Lista o que está instalado (registro de desinstalação de máquina, 32 bits e usuário + apps da Store).
- Roda o desinstalador do programa em silêncio quando dá (MSI, Inno, NSIS, QuietUninstallString); senão, interativo.
  Instalação quebrada (desinstalador sumiu) vai direto pros rastros.
- Caça rastros: pasta de instalação, pastas com o nome do programa (Program Files, ProgramData, AppData, Documentos),
  chaves em HKLM/HKCU\Software, atalhos do Iniciar/Área de Trabalho, serviços, tarefas agendadas e inicialização.
- Confiança Alta (marcado) / Média (revisar: dados do usuário, pasta do fabricante). Nunca toca pasta protegida
  nem pasta que contém outro programa instalado. Apps do Chrome não confundem a pasta do Chrome.
- Backup: arquivos na Lixeira; registro (.reg), tarefas (.xml) e serviços em `estado\desinstalados\<data>_<programa>`.

#### 2.4.1.1 Varredura profunda e registro da instalação (v1.2.1, 03/12/2026) — `src\Programas\Rastros.ps1`
- **Por caminho** (pega o que não tem o nome do programa): tudo que aponta pra pasta dele em componentes COM
  (CLSID/TypeLib, 64 e 32 bits, máquina e usuário), tipos de arquivo e protocolos, associações de extensão e
  "Abrir com", itens do menu do botão direito (arquivos, pastas, fundo da pasta, por tipo), extensões do Explorer
  (menu, propriedades, arrastar, ícones sobrepostos, aprovadas), App Paths, Clients, entradas órfãs em Programas
  instalados, serviços e drivers, regras do firewall, PATH (máquina e usuário), MuiCache e histórico de compatibilidade.
- Tipo do Windows (txtfile, DVD, AudioCD) não sai inteiro: só o verbo que aponta pro programa. Tipo sai inteiro
  quando usa componente do programa ou tem o nome dele (inclui nome da pasta e dos .exe: "VLC.mp3.Document").
- Associação de .zip/.cab/.txt etc. volta pro padrão do Windows em vez de ficar vazia.
- Dezenas de tipos/associações viram uma linha só na lista (VLC: de 200+ linhas pra 19).
- **Registro da instalação** (tipo Revo Pro): o que a aba Pacotes instala por winget/choco é fotografado antes e
  depois (~0,2 s; pastas, chaves, tipos, CLSID, serviços, tarefas, atalhos, firewall, inicialização) em
  `estado\instalacoes\<Id>.json`. Na desinstalação, o que foi criado entra na lista; sem o nome do programa
  fica como Média (pode ter sido outro programa no mesmo minuto).
- Backup e restauração também pros valores (.reg da chave), regras do firewall (JSON) e PATH (`path.txt`).

### 2.5 Runtimes (presente em quase todos os perfis) — **entregue junto com a 2.4**
Equivalente aos "All-in-One", mas com pacotes **oficiais** via winget:
- Visual C++ 2005–2022 (x86 + x64).
- .NET Desktop Runtime 6 / 8 / 9 + .NET Framework 3.5.
- DirectX End-User Runtime (junho/2010).
- Opcionais: Java, XNA, OpenAL, WebView2.

### 2.6 Drivers — **entregue (v1, 19/11/2026)**
Objetivo: "tipo Driver Booster, do jeito certo" — tudo de fonte oficial e rastreável.

Como ficou na v1:
- **Windows Update pela API do próprio Windows** (Microsoft.Update.Session, `Type='Driver'`), casando pelo Hardware ID de cada
  dispositivo. Funciona mesmo com o ajuste "drivers fora do Windows Update" ligado (ele só tira os drivers do automático).
  Primeira busca: 1 a 3 min.
- Só sugere driver **mais novo que o instalado**, como o Windows decide: pela data do driver e, na mesma data, pela versão.
  O Windows Update pode oferecer vários pro mesmo aparelho (inclusive mais velhos que um baixado do fabricante): fica o
  mais novo; se todos forem mais velhos, a linha mostra "Já é mais novo" com a oferta e a data, e o log diz o que foi
  ignorado. As colunas Instalado e Disponível mostram versão e data. Extensão (ex.: painel da Intel) só entra se for
  mais nova que o driver do aparelho. (v1.3.2)
- **NVIDIA**: consulta oficial por Device ID (a mesma do app da NVIDIA), compara com a versão instalada (32.0.16.2124 = 621.24),
  baixa o pacote do site da NVIDIA (assinatura conferida) e instala em silêncio. AMD/Intel: Windows Update + Intel DSA (Programas).
- **Fabricante**: Dell Command | Update (CLI), Lenovo System Update (linha Think, CLI), HP Image Assistant (linhas
  Elite/Pro/ZBook, só drivers), Samsung Update (Store). Acer, Positivo, ASUS, linhas domésticas Lenovo/HP e PCs montados:
  abre a página oficial de suporte com o número de série copiado.
- Antes de instalar: ponto de restauração + `pnputil /export-driver` dos drivers que vão ser trocados (`estado\drivers\<data>`).
- **Backup/restaurar** (pra formatar sem caçar driver): exporta só os em uso + extensões/componentes/impressoras/scanners
  (o repositório guarda versões velhas: exportar tudo dava 7 GB neste Acer). Opção de deixar o vídeo de fora (~4 GB).
- **Limpar versões antigas** do repositório (substituídas e fora de uso; `pnputil /delete-driver` sem /force).
- Perfil: opção "Atualizar drivers" (ligada em MC e Clientes), roda logo depois dos ajustes.

Plano original:
1. **Microsoft Update Catalog** por Hardware ID (cobre qualquer dispositivo com driver publicado).
2. **Fabricantes de chip** (chipset/vídeo): NVIDIA (consulta do driver mais recente por GPU), AMD (instaladores silenciosos), Intel.
3. **Fabricantes de PC**: Lenovo (catálogo por machine type), Dell (Command Update CLI), HP (Image Assistant).
   Acer / Samsung / Positivo (sem API oficial): camadas 1 e 2 + abrir a página de suporte exata pelo número de série.
4. **Tela de comparação**: dispositivo · versão instalada · versão disponível · fonte · status
   (atualizado / desatualizado / sem driver).

Marcas mais frequentes: Samsung, Acer, Positivo, Lenovo, montados. Máquina de teste: Acer Nitro V15 ANV15-51.

### 2.6.1 Impressoras — **entregue (v1, 19/11/2026)**
- Procura na rede: varredura do /24 (portas 631/9100/515) + WS-Discovery (o mesmo anúncio que o Windows usa). Modelo por
  IPP → SNMP (hrDeviceDescr) → metadados WSD → título da página web; o log mostra, por IP, as portas e de onde veio o modelo.
  Lista com nome editável; você marca quais adicionar.
- IP muda (DHCP): a porta se chama `KB_<MAC>` e aponta pro **nome** da impressora (Epson = `EPSON` + 6 últimos do MAC) quando ele resolve;
  senão, pelo IP — e cada "Procurar na rede" corrige o IP da porta sozinho.
- Gerenciador (impressoras deste PC): renomear, página de teste, tornar padrão, atualizar driver (quando o catálogo tem versão mais nova),
  trocar pro driver oficial, remover só a impressora ou impressora + driver (o driver só sai se nenhuma outra usar).
- Driver oficial por modelo (Epson Brasil, assinatura da Epson conferida): o pacote autoextraível é um zip, então
  o K-Bench extrai e instala só o INF do modelo (`pnputil` + `Add-PrinterDriver`), sem telas. Epson Scan 2: `Setup.exe /SI`.
- **Epson (v1.4.2): instalador completo da Epson.** Só o driver numa porta TCP/IP RAW deixava o frente e verso manual e o
  nível de tinta travados (precisam do Status Monitor, que conversa com a impressora) e a conexão instável quando o IP
  mudava. Agora, ao adicionar uma Epson do catálogo (aba Impressoras ou impressora lembrada no perfil), o K-Bench abre o
  `SETUP\SETUP64.EXE` do pacote oficial (o mesmo do site): o assistente da Epson pede USB ou rede e instala driver, Status
  Monitor, EpsonNet Print (porta que acompanha a impressora pelo MAC) e suporte USB. A fila criada ganha o nome escolhido.
  Sem opção silenciosa documentada, então o assistente aparece (2 ou 3 cliques).
  Epson já configurada só com o driver ou na porta `KB_*` ganha a pílula "Sem o software da Epson" e o botão
  "Software da Epson", que roda o instalador e troca a fila antiga pela nova com o mesmo nome (e padrão, se era).
  Software completo = desinstalador com `/P:"EPSON <modelo> Series"` no registro (o nome muda com o idioma).
  **USB primeiro (v1.4.3).** "Procurar impressoras" acha as do USB (dispositivos `USBPRINT\*` presentes, com ou sem
  driver; modelo pelo nome do dispositivo) e as da rede, com as do USB no topo. Ao adicionar, as do USB vão primeiro:
  sem o software da Epson, abre o assistente dela (escolher USB); com o driver já no PC, `pnputil /scan-devices` e o
  Windows cria a fila sozinho, que o K-Bench renomeia. Depois as da rede do mesmo modelo **reaproveitam** o software
  sem assistente: o K-Bench cria a porta EpsonNet Print igual à do instalador (registro em
  `Monitors\EpsonNet Print Port\Ports\EP<fim do MAC>:<MODELO> SERIES`, PrinterAddressType 4 = acha pelo nome, LPR 515,
  e reinicia o spooler, porque o monitor só lê as portas ao iniciar) e põe a impressora no driver da Epson.
  Pré-instalar driver pelo perfil continua silencioso: só o INF que o instalador da Epson usa (`INFNAME` do
  `EPSETUP10.EIF`; o pacote traz o mesmo driver em 3 INFs) e o utilitário USB com `/install`.
- Catálogo: L3250 (L3251), L4150, L4160 e L6171 (o INF chama de "EPSON L6170 Series"; driver da Epson América Latina).
  Modelo fora do catálogo: driver que já esteja no Windows, senão o genérico "Microsoft IPP Class Driver".
- O modelo achado na rede fica no comentário da impressora ("Modelo: ..."). Impressora com driver genérico ganha a
  pílula "Driver genérico" e o botão "Driver oficial" quando o catálogo tem o modelo.
- Na busca, as impressoras já configuradas neste PC ficam num grupo escondido à parte (não vêm marcadas).

### 2.7 Perfis — **entregue (v1, 19/11/2026)**
- Padrão no código (Meu / MC / Clientes); editar grava `C:\ProgramData\K-Bench\perfis\<id>.json`, que passa a valer. "Restaurar padrão" apaga a cópia.
- Editor na GUI: ajustes, programas, impressoras (drivers + impressoras da rede lembradas pelo MAC), manutenção no fim, contas novas.
- "Copiar deste PC" monta o perfil a partir da máquina atual. Exportar/importar .json (pendrive). `-Perfil arquivo.json` na CLI.
- Aplicar = ponto de restauração → ajustes pendentes → programas que faltam → drivers/scanner/impressoras lembradas → manutenção.
Um perfil = seleção de tweaks + programas + runtimes + drivers/impressoras + configurações.

| Perfil | Conteúdo inicial |
|---|---|
| **Meu** | Configuração pessoal do técnico. |
| **MC Serviços** (loja da família: documentos, consultas online, design, gráfica rápida) | Epson **L3250, L4150, L4160 e L6171** (driver + Epson Scan 2), manutenção rápida, 38 ajustes. Chrome Beta, Brave, Firefox, Google Drive, Microsoft 365, WhatsApp Beta, ChatGPT, Claude, Gemini, Affinity, Inkscape, K-Lite, Spotify, WinRAR, Everything, Revo, Rufus, UniGetUI, qBittorrent e runtimes (com XNA e OpenAL). Definido em 08/12/2026. |
| **Clientes** | Debloat, programas básicos, Microsoft 365, runtimes. Sem impressoras. |

### 2.8 Limpeza (v1.3, 05/12/2026) — `src\Limpeza\Limpeza.ps1`
- Aba própria: analisa ao abrir (poucos segundos), mostra o tamanho por categoria e o total do que está marcado.
- Recomendado (marcado): temporários (> 2 dias), cache dos navegadores (Chrome/Edge/Brave/Opera/Vivaldi/Firefox, sem
  tocar em senha, histórico ou login), downloads do Windows Update e Otimização de Entrega (para o serviço antes),
  relatórios de erro (despejos de tela azul das últimas 2 semanas ficam), miniaturas, shaders, sobras de instaladores
  (winget, Chocolatey, `cache\drivers`, C:\NVIDIA, C:\AMD), versões antigas de apps Squirrel (`app-x.y.z`; fica a atual
  e a que estiver aberta) e **inicialização órfã**.
- Inicialização órfã: valores Run/RunOnce (máquina, 32 bits e cada usuário logado), atalhos da pasta Inicializar e
  tarefas agendadas de terceiros que apontam pra um programa que não existe mais (ex.: RiotClient depois de
  desinstalar o Riot), mais as marcas de liga/desliga do Gerenciador de Tarefas sem valor. Só conta caminho completo.
  Backup em `estado\limpeza\<data>`: registro em `.reg`, atalho movido, tarefa exportada em XML.
- Só quando precisar (sem volta, pede confirmação): drivers antigos, lixeira, Windows.old (cleanmgr) e pontos de
  restauração antigos (fica o mais recente).
- Depois de "Atualizar programas", limpa sozinho as versões antigas dos apps e os downloads do winget/Chocolatey.

### 2.9 Várias tarefas ao mesmo tempo (v1.3)
- Cada tarefa tem uma fila: Instalador (o Windows roda um instalador por vez), Sistema (manutenção, limpeza, reparos,
  otimizações), Impressoras e Medição. Fila diferente roda junto; mesma fila espera (o log diz quem está esperando).
- Botões não travam mais. A barra mostra a média das tarefas; o botão "N tarefas" abre o painel com o % de cada uma
  e "Tirar da fila".
- **Log recolhido** (`src\Gui\Log.ps1`): a página usa a altura toda. "Ver log", na barra de baixo, abre o registro e, fechado, conta
  os erros e avisos novos; a escolha fica lembrada. O teste de consumo abre o log sozinho, porque as instruções saem nele.
- **Tela apertada:** toda página tem uma área que rola com pelo menos 200 de altura (80 com o log aberto) na menor janela
  (980 × 620), e nenhum botão fica fora dela; o passo "Tela apertada" dos testes confere. Cartão fixo em cima de lista é o que
  causa o problema: ponha os dois na mesma rolagem ou separe em abas, como em Bateria (Achados, Correções, Controle e testes).
- Terminal ao vivo (opcional, lembra a escolha): janela do PowerShell com o log e a saída dos programas (winget,
  DISM, pnputil) em tempo real, com cores e o nome da tarefa quando há mais de uma.
- Desempenho: a varredura profunda de rastros caiu de ~14 s pra ~5 s por programa (filtro por regex compilado e
  leitura do registro sem chamadas de função no laço).

### 2.10 Mais rápido, mais completo (v1.5)

**Desempenho**
- Lançador: guarda o script em `C:\Program Files\K-Bench` (só administrador escreve) e pergunta a versão ao GitHub em vez
  de baixar ~700 KB a cada abertura. Espera no máximo 1,5 s; internet lenta abre com a que tem e baixa por trás.
- Listas grandes desenhadas em pedaços (`Start-KDesenho`): Pacotes travava a janela por 1,3 s, agora por ~0,1 s.
- Diagnóstico com as etapas ao mesmo tempo (`Invoke-KParalelo`). Tarefas agendadas pelo COM e registro, planos de energia
  e serviços pela API do Windows, não pelos comandos do PowerShell.
- Rastros de um programa: de 5–7 s pra 2–3 s. Ponto de restauração da última hora é reaproveitado (menos em drivers e
  manutenção). `cleanmgr` parado (sem CPU por 2 min) é encerrado em vez de prender a limpeza.

**Ajustes**
- 89 ajustes (eram 44), em `Catalogo.ps1` + `CatalogoExtra.ps1`, com busca na página. DNS por conexão em `Dns.ps1`.
- `tools\Compare-KWinutil.ps1` baixa a lista atual do WinUtil e mostra o que falta aqui. O mapa dentro dele diz o par de
  cada um, ou por que ficou de fora: remover o Edge (WebView2), bloquear a ativação da Adobe, desligar o Sensor de
  Armazenamento (aqui é o contrário), O&O ShutUp (terceiro).
- `Aviso = $true` pede confirmação mesmo fora do Agressivo; `SoBateria`/`SemBateria` separam notebook e PC de mesa.
- Widgets: o Windows 11 novo protege a política (`Dsh`); passou a remover os pacotes.

**Rastros** (caso real: Silhouette Studio deixava `%AppData%\com.aspexsoftware.Silhouette_Studio.8`)
- `Test-KNomeRastro` reconhece identificador com pontos, versão no fim e complementos (cache, settings...). Outra palavra
  a mais = outro programa.
- Procura em todas as contas: Roaming, Local, LocalLow, VirtualStore, dentro da pasta de qualquer fabricante, dados de app
  da Store que já saiu, despejos de erro, relatórios de falha e Prefetch.
- Três classes: **Certo** (marcado), **Dados** (configurações, presets e cache: botão "Limpeza total" ou `-LimpezaTotal`)
  e **Conferir** (Documentos, pasta pessoal, outra versão instalada: só à mão).

**Energia**
- Correção nova "Sobreposição da NVIDIA desligada": desliga a própria opção do NVIDIA App (`IsShadowPlayEnabled` e
  `IsShadowPlayEnabledUser`). Pôr o serviço em manual não servia: o NVIDIA App o volta pra automático ao abrir.
  **Medido em 22/12/2026: sozinha não faz a placa dormir** (85% acordada, ~22 W, com a sobreposição desligada). Parar os
  serviços da Intel, da Acer e o NvContainer também não resolveu (60%).
- **Causa achada: o "Ajuste automático" (overclock) do NVIDIA App**, aplicado em 20/12 e reposto a cada início do serviço.
  Com ele, placa 70 a 100% acordada e ~24 W; restaurado e desligado, mediana de ~9 W. O diagnóstico lê o estado em
  `nvtopps.log` e avisa. Não há correção automática: só o app desliga, e só com o carregador ligado.
- Serviços novos da Intel na lista (coletor, telemetria, Driver Assistant). EPP abaixo de 70 passa a ser apontado.
- O diagnóstico amostra a GPU 10 vezes em 5 s (uma foto só enganava) e conta o limite de 80% na autonomia.

## 3. CLI (exemplos)

```powershell
# GUI
irm <url>/install.ps1 | iex

# Sem interface
.\kbench.ps1 -Manutencao Rapida -Silencioso
.\kbench.ps1 -Perfil mc -Modulos Runtimes,Programas,Tweaks
.\kbench.ps1 -Diagnostico -Saida C:\K-Bench\relatorio.html
```

## 4. Arquitetura proposta

```
K-Bench/
├─ install.ps1            # bootstrap do one-liner: baixa a release e abre o K-Bench
├─ kbench.ps1             # ponto de entrada (GUI ou CLI conforme parâmetros)
├─ build.ps1              # junta tudo num único .ps1 pra distribuição (como o WinUtil)
├─ src/
│  ├─ Core/               # log, checagem de admin, versão do Windows, download, winget
│  ├─ Manutencao/
│  ├─ Diagnostico/
│  ├─ Tweaks/
│  ├─ Programas/
│  ├─ Runtimes/
│  ├─ Drivers/
│  └─ Perfis/
├─ gui/MainWindow.xaml
├─ config/
│  ├─ tweaks.json         # tweaks declarativos (registro, serviço, appx, tarefa, script)
│  ├─ apps.json           # catálogo winget / URLs oficiais
│  └─ runtimes.json
└─ perfis/                # meu.json, mc.json, clientes.json
```

**Tweak declarativo** (o desfazer sai de graça):

```json
{
  "id": "desativar-copilot",
  "nome": "Desativar Copilot",
  "descricao": "Remove o Copilot da barra e desativa via política.",
  "categoria": "Privacidade",
  "minBuild": 22000,
  "acoes": [
    { "tipo": "registro", "caminho": "HKCU:\\Software\\Policies\\Microsoft\\Windows\\WindowsCopilot",
      "nome": "TurnOffWindowsCopilot", "valor": 1, "tipoValor": "DWord" }
  ]
}
```
Ao aplicar, o valor original é salvo em `C:\ProgramData\K-Bench\estado\`; o desfazer restaura exatamente o que havia.

Logs: `C:\ProgramData\K-Bench\logs\<PC>_<data>.log`.

## 5. Roadmap

| Fase | Entrega |
|---|---|
| **F1 — MVP** | Core + estrutura + build em arquivo único; Manutenção (com correções) + Diagnóstico; CLI; GUI básica com aba Manutenção/Diagnóstico. |
| F2 | Runtimes + Programas (winget, presets, Microsoft 365 via ODT). |
| F3 | Debloat/tweaks com desfazer por tweak. |
| F4 | Editor de perfis na GUI + perfis Meu / MC / Clientes (Epson L3250). |
| F5 ✅ | Drivers (Windows Update por Hardware ID, NVIDIA, ferramentas OEM, tela de comparação, backup/restaurar). |
| Futuro | Registro de atendimentos e relatório para o cliente. |

## 6. Pendências
- Detalhar o perfil MC Serviços (outros equipamentos, configurações do Chrome, scanner).
- Criar o repositório público no GitHub (usuário/nome).
- Nome definitivo (provisório: **K-Bench**).
