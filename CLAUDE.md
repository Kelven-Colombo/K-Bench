# K-Bench

Ferramenta de manutenção do Windows para técnico (PowerShell 5.1 + WPF). Textos e conversa em pt-BR.

- **O que faz e decisões:** `SPEC.md`. **Pastas e uso:** `README.md`.
- **Testar** (não altera o sistema): `powershell -ExecutionPolicy Bypass -File tools\Test-KBench.ps1`
- **Compilar:** `powershell -ExecutionPolicy Bypass -File build.ps1` (gera `dist\kbench.ps1` e `dist\K-Bench.exe`)

## Cuidados

- `.ps1` sempre em UTF-8 **com BOM**; sem ele o PowerShell 5.1 estraga os acentos.
- Todos os `src\*.ps1` são carregados no mesmo escopo: função com nome repetido substitui a outra sem avisar. Procure `function <Nome>` antes de criar.
- Função pública no formato `Verbo-KNome`; nenhuma variável global além de `$KB`.
- Tudo que altera o sistema precisa ter como desfazer.
- Versão nova: subir a versão no Core, rodar os testes, compilar e publicar a release com os dois arquivos de `dist\`. Só publicar quando o dono pedir.
