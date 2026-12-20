# Guardião 1.2 — interface simples e sistema leve — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Interface minimalista para idosos (início, procurar por nome/texto com versões, apagados, configurações, tutorial) e um serviço mais leve para PCs antigos.

**Architecture:** O motor (`Guardiao.psm1`) ganha as regras de apagados e as otimizações; um módulo novo `Busca.psm1` faz extração de texto e buscas sem interface (testável); `guardiao.ps1` é reescrito com as telas do canvas; `servico.ps1` grava menos e limpa uma vez por dia.

**Tech Stack:** PowerShell 5.1, WinForms/.NET Framework 4.x, `System.IO.Compression` (assembly do Framework).

**Spec:** `docs/superpowers/specs/2026-12-20-interface-simples-e-leve-design.md` (telas: canvas claude.ai/artifact/LPbWgCu874YASNYj7BnXsr)

## Global Constraints

- PowerShell 5.1; proibido `Add-Type` com código-fonte (só `Add-Type -AssemblyName`).
- Arquivos novos ficam no primeiro nível de `programa\` (o instalador não copia subpastas).
- Formato no disco de backup inalterado: `Atual\`, `Versões\<rel>\yyyy-MM-dd_HH-mm-ss.ext`, `Lixeira\yyyy-MM-dd\<rel>`.
- Textos da interface em português simples, como no canvas; estado sempre em palavras além da cor.
- Cores: verde `#1E7B34`, laranja `#9A4A00`, vermelho `#B3261E`, azul `#1558C0`, texto `#1A1A1A`, texto suave `#3C4043`, fundo `#F4F5F7`, borda de controle `#8A8F96`.
- Fonte Segoe UI; texto ≥ 12 pt (16 px) × fator do `TamanhoLetra` (Normal 1,0 · Grande 1,15 · MuitoGrande 1,3); botões ≥ 48 px de altura.
- Layout só com `TableLayoutPanel`/`FlowLayoutPanel` + `AutoSize`/`Dock` (sem `Location` fixa).
- Testes: `.\testes\testes.ps1` inteiro passa ao fim de cada tarefa (os 19 de hoje + os novos).

## Review Focus

1. Nome de arquivo com acento ou maiúsculas diferentes ("cancao" × "Canção.docx") — deve achar. → Task 4, `ConvertTo-GNormal`.
2. `.docx` corrompido, protegido por senha ou que não é ZIP — a busca pula o arquivo e continua, sem erro. → Task 4.
3. Disco de um dos backups desconectado durante a busca — os outros backups continuam; aviso para o ausente. → Task 4.
4. Perfil antigo com `DiasLixeira: 0` gravado à mão — vira `Sempre`, nunca "1 dia". → Task 1.
5. Recuperar um apagado quando já existe arquivo com o mesmo nome no lugar — pergunta antes e guarda o de lá como versão. → Task 7.

---

### Task 1: Regras de apagados e versões + novas opções de configuração (motor)

**Files:**
- Modify: `programa/Guardiao.psm1` (`New-GPerfil`, `ConvertTo-GPerfil`, `New-GConfig`, `Read-GConfig`, `Clear-GVencidos`)
- Test: `testes/testes.ps1`

**Interfaces:**
- Produces:
  - Perfil: `RegraApagados` (`'Sempre'`|`'Prazo'`, padrão `'Sempre'`), `DiasLixeira` (padrão `365`, só vale com `Prazo`), `DiasVersoes` (padrão `0` = para sempre), `MaxVersoes` (padrão `10`).
  - Config: `AvisarDiscoAusenteDias` (int, padrão `3`, `0` desliga), `TamanhoLetra` (`'Normal'`|`'Grande'`|`'MuitoGrande'`), `TutorialVisto` (bool, padrão `$false`).
  - `Get-GResumoLixeira($ctx, [datetime]$antesDe) -> @{ Arquivos = [int]; Bytes = [int64] }` (pastas de dia anteriores a `$antesDe.Date`).
  - `Clear-GLixeiraAntesDe($ctx, [datetime]$antesDe) -> [int]` arquivos apagados de vez; registra no log.

- [ ] **Step 1: Testes que falham** (em `testes.ps1`, seção Motor)
  - `'Apagados: para sempre não apaga nada antigo'`: perfil `RegraApagados='Sempre'`, lixeira com pasta de 800 dias → após `Clear-GVencidos` ainda existe.
  - `'Apagados: perfil antigo sem regra vira Sempre'`: `ConvertTo-GPerfil` de `{Nome:'x', DiasLixeira:0}` → `RegraApagados -eq 'Sempre'`; de `{DiasLixeira:90}` (sem regra) → `'Sempre'`.
  - `'Versões: 0 dias guarda para sempre, respeitando o limite'`: `DiasVersoes=0`, versão de 400 dias → mantida.
  - `'Liberar espaço: resumo e apagar antes da data'`: lixeira com dias −400 (2 arquivos de 5 bytes) e −10 (1 arquivo) → `Get-GResumoLixeira $ctx (Get-Date).AddDays(-365)` = `@{Arquivos=2; Bytes=10}`; `Clear-GLixeiraAntesDe` devolve 2 e a pasta de −10 continua.
  - `'Configuração: opções novas com padrão'`: `New-GConfig` → `AvisarDiscoAusenteDias -eq 3`, `TamanhoLetra -eq 'Normal'`, `TutorialVisto -eq $false`; gravar `Grande`/`5`/`$true` e reler mantém.
  - Ajustar o teste existente `'Limpeza: apaga só o que passou do prazo'` para usar `RegraApagados='Prazo'` (pôr `RegraApagados='Prazo'` em `New-Ambiente`).

- [ ] **Step 2:** `.\testes\testes.ps1 -SemServico -Filtro Apagados` → os novos FALHAM.
- [ ] **Step 3:** Implementar. Em `Clear-GVencidos`, lixeira só quando `RegraApagados -eq 'Prazo' -and DiasLixeira -gt 0`. `ConvertTo-GPerfil`: se o objeto de entrada não tem `RegraApagados` → `'Sempre'`; valores fora da lista → `'Sempre'`.
- [ ] **Step 4:** `.\testes\testes.ps1 -SemServico` → tudo PASSA.
- [ ] **Step 5:** Commit `feat(motor): apagados para sempre por padrão e opções novas de configuração`.

### Task 2: Motor mais leve (volumes, conferência, limpeza diária)

**Files:**
- Modify: `programa/Guardiao.psm1` (`Get-GVolumes`, `Resolve-GBase`, `Copy-GArquivo`, `Invoke-GVarredura`)
- Test: `testes/testes.ps1`

**Interfaces:**
- Produces:
  - `Get-GVolumes([switch]$SemCache)`: sem `-SemCache`, devolve o cache enquanto `[Environment]::GetLogicalDrives()` for igual ao da última leitura e ela tiver menos de 60 s; senão roda `mountvol`. `Resolve-GBase` deixa de chamar `-SemCache`.
  - `Copy-GArquivo($ctx, [string]$rel, [switch]$JaFiltrado)`: com `-JaFiltrado` pula `Test-GArquivo` e só chama `Test-GDestino` quando vai copiar ou dá erro.
  - `Invoke-GVarredura($ctx, $estado, [bool]$limpar = $true)`: com `$false` não chama `Remove-GPastasVazias` nem `Clear-GVencidos`. Usa `Copy-GArquivo -JaFiltrado`.

- [ ] **Step 1: Testes que falham**
  - `'Volumes: não roda mountvol de novo se os discos não mudaram'`: `Get-GVolumes -SemCache`; guarda `$t = & (Get-Module Guardiao) { $script:CacheVolumesEm }`; `Start-Sleep 6`; `Get-GVolumes`; afirma `$t -eq (& (Get-Module Guardiao) { $script:CacheVolumesEm })`.
  - `'Conferência sem limpeza não apaga vencidos'`: `RegraApagados='Prazo'`, `DiasLixeira=30`, pasta de −40 dias → `Invoke-GVarredura $ctx $null $false` mantém; com `$true` apaga.
- [ ] **Step 2:** Rodar com `-Filtro 'Volumes'` e `-Filtro 'sem limpeza'` → FALHAM.
- [ ] **Step 3:** Implementar.
- [ ] **Step 4:** `.\testes\testes.ps1` completo (inclui o serviço e `'Disco reconhecido pela identidade'`) → PASSA.
- [ ] **Step 5:** Commit `perf(motor): menos mountvol e conferência sem limpeza repetida`.

### Task 3: Serviço mais leve + disco visto pela última vez

**Files:**
- Modify: `programa/servico.ps1`
- Test: `testes/testes.ps1` (teste de serviço)

**Interfaces:**
- Consumes: `Invoke-GVarredura($ctx,$estado,$limpar)` (Task 2).
- Produces:
  - `estado.json`: cada perfil ganha `DiscoVistoEm` (ISO 8601 ou `''`); o arquivo é regravado só quando o conteúdo (sem `Atualizado`) muda, ou a cada 15 s.
  - `dados\discos-vistos.json`: `{ "<IdPerfil>": "<ISO>" }`, gravado no máximo a cada 10 min por perfil e ao conectar/desconectar.
  - Limpeza diária: controle do perfil guarda `UltimaLimpeza` (data); passa `$limpar = (UltimaLimpeza -ne hoje)` à varredura.
  - Thread da conferência: `[Threading.Thread]::CurrentThread.Priority = 'Lowest'` no script do runspace.
  - `Invoke-Pendentes`/`Update-Perfil` sem `Where-Object`/`Sort-Object` (laços `foreach`).

- [ ] **Step 1: Teste que falha** — no teste de serviço, depois de `'primeira conferência'`:
  - `Afirmar ((Estado).DiscoVistoEm)` e `Afirmar (Existe "$dados\discos-vistos.json")`.
  - Com tudo em dia: `$t1 = [IO.File]::GetLastWriteTimeUtc("$dados\estado.json")`; `Start-Sleep 5`; `Igual $t1 ([IO.File]::GetLastWriteTimeUtc(...)) 'estado não regravado sem mudança'`.
- [ ] **Step 2:** `.\testes\testes.ps1 -Filtro Serviço` → FALHA.
- [ ] **Step 3:** Implementar.
- [ ] **Step 4:** `.\testes\testes.ps1` → PASSA (o resto do teste de serviço continua igual).
- [ ] **Step 5:** Commit `perf(serviço): grava estado só quando muda e limpa uma vez por dia`.

### Task 4: Módulo de busca (`Busca.psm1`)

**Files:**
- Create: `programa/Busca.psm1` (importa `Guardiao.psm1` do mesmo diretório; exporta `*-G*`)
- Modify: `programa/atualizar.ps1` (lista de obrigatórios ganha `Busca.psm1`)
- Test: `testes/testes.ps1` (seção "Busca"; atualizar o teste de pacote ruim para incluir `Busca.psm1` na lista)

**Interfaces:**
- Produces:
  - `ConvertTo-GNormal([string]$t) -> string`: minúsculas, sem acentos (`Normalize(FormD)` sem `NonSpacingMark`).
  - `Get-GTexto([string]$caminho, [int64]$maxBytes = 30MB) -> string|$null`: `.docx/.docm` (`word/document.xml` + `word/header*.xml`/`footer*.xml`), `.odt` (`content.xml`): tags removidas, `</w:p>`/`</text:p>` viram quebra de linha, entidades decodificadas; `.txt/.md/.csv`: BOM ou UTF-8 válido, senão `Encoding.Default`; `.rtf`: remove grupos `{\*...}`, comandos `\palavra`, converte `\'hh` (cp1252) e `\uN`; `.doc`: sequências de ≥ 4 caracteres imprimíveis em UTF-16LE e em cp1252. Qualquer exceção ou tamanho > `$maxBytes` → `$null`.
  - `Find-GTrecho([string]$texto, [string]$termo) -> string|$null`: todas as palavras do termo (normalizadas) presentes; trecho de ~80 caracteres em volta da primeira ocorrência da 1ª palavra, com `…` nas pontas e espaços colapsados.
  - `Search-GArquivos($alvos, [string]$termo, [string]$modo, $estado)`: `$alvos` = lista de `@{ Nome; Ctx }` (só discos conectados); `$modo` `'Nome'`|`'Texto'`; `$estado` = hashtable sincronizada com `Cancelar`, `Lidos`, `Total`, `Resultados` (`ArrayList` sincronizada), `Fim`. Cada resultado: `[pscustomobject]@{ Backup; Rel; Caminho; Lixeira; ApagadoEm; Trecho; Ctx }`. Procura em `Atual` e `Lixeira`; ignora `*.guardiao-tmp`; para em 300 resultados.
  - `Get-GApagados($alvos, [string]$termo) -> object[]`: `@{ Backup; Rel; Caminho; ApagadoEm; Tamanho; Ctx }`, mais recentes primeiro; termo vazio = todos; nome do arquivo sem o sufixo ` (n)` de `Get-GCaminhoLivre`.
  - `Get-GPasta($ctx, [string]$relPasta) -> object[]`: `@{ Nome; Rel; EhPasta; Tamanho; Modificado }` de `Atual\<relPasta>`, pastas primeiro, ordem alfabética.

- [ ] **Step 1: Testes que falham** (helper no teste: `New-Docx($caminho, $texto)` cria ZIP com `word/document.xml` = `<w:document><w:body><w:p><w:r><w:t>$texto</w:t></w:r></w:p></w:body></w:document>`):
  - `'Busca: normaliza acentos e maiúsculas'`: `ConvertTo-GNormal 'Canção ÁGUA'` = `'cancao agua'`.
  - `'Busca: lê texto de docx, odt, txt, rtf e doc'`: docx `'Aluguel do Apartamento'` contém `aluguel`; odt idem; txt ANSI (`[IO.File]::WriteAllText(..., [Text.Encoding]::Default)`) com `'pão'` → contém `pão`; rtf `{\rtf1 cl\'e1usula \b aluguel\b0}` → contém `cláusula aluguel`; `.doc` com bytes aleatórios + `'reajuste anual'` em UTF-16LE → contém `reajuste anual`; arquivo `.docx` que não é ZIP → `$null`; `Get-GTexto $txt 3` (maxBytes) → `$null`.
  - `'Busca: trecho exige todas as palavras'`: `Find-GTrecho 'o valor do aluguel do apartamento será reajustado' 'apartamento ALUGUEL'` contém `aluguel do apartamento`; com `'aluguel casa'` → `$null`.
  - `'Busca: por nome em dois backups e na lixeira'`: dois ambientes, `Contrato A.docx` no Atual do 1º, `contrato b.pdf` na Lixeira do 2º → modo `Nome`, termo `'CONTRATO'` → 2 resultados, o da lixeira com `Lixeira -eq $true` e `ApagadoEm` = data da pasta.
  - `'Busca: por texto com trecho'`: docx com `'recibo do aluguel de março'` → modo `Texto`, termo `'aluguel marco'` → 1 resultado com `Trecho` contendo `aluguel`.
  - `'Busca: Cancelar interrompe e disco ausente não quebra'`: `$estado.Cancelar = $true` antes → `Resultados.Count -eq 0` e `Fim`; alvo com `Ctx.Base` inexistente → sem exceção.
  - `'Busca: apagados e pastas'`: `Get-GApagados` ordena por `ApagadoEm` decrescente e tira ` (1)`; `Get-GPasta $ctx ''` lista pasta antes de arquivo.
- [ ] **Step 2:** `.\testes\testes.ps1 -SemServico -Filtro Busca` → FALHA (módulo não existe).
- [ ] **Step 3:** Implementar `Busca.psm1` (`Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem`) e acrescentar `'Busca.psm1'` à lista de `atualizar.ps1:68`.
- [ ] **Step 4:** `.\testes\testes.ps1 -SemServico` → PASSA.
- [ ] **Step 5:** Commit `feat(busca): busca por nome e por texto (Word, ODT, RTF, TXT, DOC)`.

### Task 5: Interface — base visual, início, ícone perto do relógio e configurações

**Files:**
- Modify (reescrita): `programa/guardiao.ps1` — mantém: instância única, eventos `Mostrar`/`Sair`, `trap`, `-Bandeja`, `-Captura`, partida do serviço, atualização (`Start-ProcuraAtualizacao`, `Update-Atualizacao`, `Show-AvisoVersaoNova`), `New-Escudo`.
- Test: `testes/testes.ps1` — `'Interface: sem erros de sintaxe'` (`[Management.Automation.Language.Parser]::ParseFile` em `guardiao.ps1`, `servico.ps1`, `Busca.psm1` sem erros).

**Interfaces:**
- Consumes: config da Task 1; `estado.json` da Task 3.
- Produces (usado pelas Tasks 6–9):
  - `$Escala` (double do `TamanhoLetra`); `Get-Fonte([double]$pt, [switch]$Negrito) -> Drawing.Font` (aplica `$Escala`, cache).
  - `New-Rotulo($texto, $pt = 12, $cor = $Cor.Texto, [switch]$Negrito)`, `New-Botao($texto, [ValidateSet('Principal','Normal','Link')]$tipo = 'Normal')` (altura mínima 48 × escala), `New-Tela($titulo) -> @{ Form; Corpo }` (cabeçalho com *Voltar ao início* quando não é o início e *Ajuda desta tela*), `Show-Ajuda([string]$titulo, [string]$texto)` (janela com letra grande e *Entendi*).
  - Tela de início = `$Janela` com `$Quadro` (escudo 88 px, título, frase, resumo), três botões `$bProcurar`, `$bApagados`, `$bComoUsar`, rodapé com frase e `$bConfig`. Frases do quadro por estado: `EmDia` "Seus arquivos estão protegidos" / "A última cópia foi feita {Format-Quando}. O {disco} está conectado."; `Copiando` "Copiando suas alterações…"; `DiscoAusente` "Conecte o {disco}" / "O backup continua quando ele for conectado. Nada se perde."; `Pausado`; `Erro`; `SemEspaco` "O disco de backup está cheio" / "Abra Arquivos apagados › Liberar espaço."; `SemServico`; sem backups "Vamos proteger seus arquivos" + botão *Proteger uma pasta*.
  - `Show-Configuracoes`: cartões por perfil (nome 15 pt negrito, "origem → disco · tipos", estado em palavras com ícone, *Alterar*, *Remover*), *+ Proteger outra pasta*, *Conferir tudo agora*, *Pausar por 1 hora*/*Retomar*, opções (iniciar com Windows, atualizar sozinho, *Procurar atualização agora*, avisar disco ausente N dias, tamanho da letra A−/A+), *Ver o registro técnico* (janela com as últimas 200 linhas do log de hoje), versão.
  - Menu do ícone: *Abrir o Guardião*, *Procurar um arquivo*, *Arquivos apagados*, —, *Pausar* ▸ (1 hora, 4 horas, Até eu retomar) / *Retomar*, *Sair*.
  - Temporizador 2 s; relê `estado.json` só se `LastWriteTimeUtc` mudou; serviço "parado" após 45 s sem atualização; quadro e cartões só são reescritos quando o texto/estado muda.
- [ ] **Step 1:** Escrever o teste de sintaxe; rodar → PASSA para os arquivos atuais (é rede de segurança da reescrita).
- [ ] **Step 2:** Reescrever a base, o início, o ícone e `Show-Configuracoes` (o assistente atual continua sendo chamado por *Alterar*/*Proteger outra pasta* até a Task 8).
- [ ] **Step 3:** `-Captura` passa a salvar `inicio.png` e `configuracoes.png`. Rodar `powershell -File programa\guardiao.ps1 -Dados <pasta de teste com config de 3 perfis e estado.json> -Captura <scratchpad>` e conferir as imagens contra as telas A e Configurações do canvas (texto inteiro visível, nada cortado, botões ≥ 48 px).
- [ ] **Step 4:** `.\testes\testes.ps1` → PASSA.
- [ ] **Step 5:** Commit `feat(interface): início simples, configurações em cartões e menu reduzido`.

### Task 6: Interface — Procurar, versões e Ver as pastas

**Files:** Modify `programa/guardiao.ps1` (`Show-Procurar`).

**Interfaces:**
- Consumes: `Search-GArquivos`, `Get-GPasta` (Task 4); `Get-GVersoes`, `Copy-GArquivo`, `Get-GCaminhoOrigem`, `Resolve-GBase`, `New-GContexto` (motor); `New-Tela`, `New-Botao` (Task 5).
- Produces: `Show-Procurar([string]$modoInicial = 'Nome')`; `Format-DataFalada([datetime]$d) -> string` ("Hoje, às 10:12", "Ontem, às 16:40", "Segunda-feira, 15/12, às 09:05" até 6 dias, depois "02/12/2026, às 18:30").
- Comportamento: escolha *pelo nome* / *por palavras dentro do texto* (botões de opção grandes); Enter procura; busca roda num runspace (`[powershell]::Create()`, importa `Busca.psm1`), temporizador de 300 ms move resultados de `$estado.Resultados` para a lista; durante a busca o botão vira *Parar* e aparece "Lendo 340 de 2.000 arquivos…"; perfis sem disco viram linha de aviso "O disco de {backup} não está conectado". Linhas de resultado: nome (negrito), "Em {Backup} › {pasta}" ou "Estava em … · Você apagou em dd/MM/yyyy", e "N versões guardadas" ou o trecho. Versões em lista de opção única, a mais nova em cima marcada "Versão de agora, igual ao seu computador"; para apagados a primeira é "Como estava quando você apagou". Botões *Abrir para ver* (cópia só-leitura em `%TEMP%\Guardiao-versoes\`), *Recuperar esta versão* (mesma lógica de hoje: guarda a versão de agora antes; confirmação "Colocar a versão de {data} no lugar de {nome}? A versão de agora continua guardada."), link *Salvar uma cópia em…*. *Ver as pastas*: a lista mostra pastas e arquivos de um backup escolhido, com caminho clicável no topo e *Subir uma pasta*.
- [ ] **Step 1:** Implementar.
- [ ] **Step 2:** `-Captura` salva `procurar.png` (modo texto, com resultados de uma pasta de teste com docx). Conferir contra o canvas.
- [ ] **Step 3:** Teste manual numa pasta de teste: procurar por nome e por texto, *Parar* no meio, *Abrir para ver*, *Recuperar* (confere que a versão anterior foi para `Versões\`).
- [ ] **Step 4:** `.\testes\testes.ps1` → PASSA.
- [ ] **Step 5:** Commit `feat(interface): procurar por nome ou texto e ver todas as versões`.

### Task 7: Interface — Arquivos apagados e Liberar espaço

**Files:** Modify `programa/guardiao.ps1` (`Show-Apagados`).

**Interfaces:**
- Consumes: `Get-GApagados` (Task 4), `Get-GResumoLixeira`, `Clear-GLixeiraAntesDe` (Task 1).
- Produces: `Show-Apagados()`.
- Comportamento: frase "Quando você apaga um arquivo no computador, ele continua guardado aqui. **Nada sai daqui sem você decidir.**"; busca; grupos *Apagados esta semana* (≤ 7 dias) e *Apagados há mais tempo*; linha com nome, "Estava em {Backup} › {pasta} · apagado {Format-DataFalada}", *Recuperar*. Recuperar: destino = `Get-GCaminhoOrigem`; se existe arquivo lá → pergunta "Já existe um arquivo com esse nome lá. Trocar pelo que foi apagado? O de lá continua guardado no backup." e chama `Copy-GArquivo` no de lá antes; copia (não move) da lixeira. Rodapé: "{N} arquivos apagados guardados, ocupando {Format-GTamanho} do {disco}." (calculado em segundo plano) + *Liberar espaço…*: janela "Apagar de vez o que foi apagado há mais de [3 meses | 6 meses | 1 ano | 2 anos]", mostra o resumo ao escolher, confirmação "Apagar de vez {N} arquivos ({tamanho})? Isso não tem volta." → `Clear-GLixeiraAntesDe` em cada backup.
- [ ] **Step 1:** Implementar.
- [ ] **Step 2:** `-Captura` salva `apagados.png`; conferir contra o canvas.
- [ ] **Step 3:** Teste manual: recuperar com e sem arquivo no lugar; liberar espaço de "1 ano" numa lixeira de teste com pastas antigas.
- [ ] **Step 4:** `.\testes\testes.ps1` → PASSA.
- [ ] **Step 5:** Commit `feat(interface): tela de arquivos apagados e liberar espaço`.

### Task 8: Interface — assistente com o visual novo e o passo 4 da proposta

**Files:** Modify `programa/guardiao.ps1` (`Show-Assistente`).

**Interfaces:**
- Consumes: perfil da Task 1, `Get-GResumoLixeira`.
- Comportamento: mesmos 4 passos e validações de hoje, com layout por painéis e letra grande. Passo 4: "Quando você apagar um arquivo no computador" → ( ) *Guardar no backup para sempre* [Recomendado] / ( ) *Guardar por [365] dias e depois apagar*; "Versões anteriores de cada arquivo: guardar até [10] versões, por [sempre ▾ | 30 dias | 90 dias | 1 ano | 2 anos]"; aviso "Guardar para sempre usa mais espaço. Se o disco ficar cheio, o Guardião avisa e não apaga nada sozinho."; opção de arquivos só na nuvem mantida. Ao salvar um perfil existente em que o prazo efetivo da lixeira diminui (Sempre→Prazo ou menos dias): para cada backup com disco conectado, `Get-GResumoLixeira` com a nova data limite; se `Arquivos -gt 0`, confirmar "Com essa mudança, {N} arquivos apagados ({tamanho}) vão sair do backup de vez. Continuar?"; "Não" volta ao passo 4.
- [ ] **Step 1:** Implementar.
- [ ] **Step 2:** `-Captura` salva `assistente-1..4.png`; conferir.
- [ ] **Step 3:** Teste manual: editar um perfil com `RegraApagados='Sempre'` e salvar sem mudar → config continua `Sempre` (o bug de gravar 1 dia não existe mais); mudar para 30 dias com lixeira antiga → aparece a confirmação.
- [ ] **Step 4:** `.\testes\testes.ps1` → PASSA.
- [ ] **Step 5:** Commit `feat(interface): assistente com letra grande e escolha de quando apagar`.

### Task 9: Tutorial, ajuda das telas, tamanho da letra e aviso de disco esquecido

**Files:** Modify `programa/guardiao.ps1`.

**Interfaces:**
- Consumes: `TutorialVisto`, `TamanhoLetra`, `AvisarDiscoAusenteDias` (Task 1); `DiscoVistoEm` (Task 3); `$Quadro`, `$bProcurar`, `$bApagados`, rodapé (Task 5).
- Produces: `Show-Tutorial()`: janela-sombra sem borda (`Opacity 0.6`, preta, dona = `$Janela`, `Region` = retângulo da janela menos o controle destacado + 8 px) e balão branco abaixo do controle com "Passo N de 4", título, texto, pontos de progresso, *Voltar*/*Próximo* (*Terminar* no último) e *Pular o tutorial*. Passos (textos do canvas): 1) quadro — "Este quadro diz se está tudo bem"; 2) *Procurar um arquivo* — "Aqui você acha qualquer arquivo, pelo nome ou por palavras do texto, e vê todas as versões dele"; 3) *Arquivos apagados* — "Apagou sem querer? Ele continua guardado aqui. É só clicar em Recuperar"; 4) rodapé — "Pode fechar a janela: o Guardião continua trabalhando perto do relógio. Clique no escudo para abrir de novo". Abre sozinho quando a janela aparece com ≥ 1 backup e `TutorialVisto -eq $false`; ao terminar ou pular grava `TutorialVisto = $true`. *Como usar* sempre abre.
  - Cada `New-Tela` tem o texto de *Ajuda desta tela* (início, procurar, apagados, configurações).
  - Tamanho da letra: A−/A+ grava `TamanhoLetra` e avisa "O novo tamanho aparece quando você abrir a próxima tela." (o início é reconstruído na hora).
  - Aviso de disco: a cada tick, para cada perfil com `DiscoVistoEm` mais antigo que `AvisarDiscoAusenteDias` dias, balão no ícone uma vez por dia (data guardada em memória e em `dados\avisos.json`): "O {disco} não é conectado há {N} dias" / "Conecte-o para o backup de {backup} continuar."
- [ ] **Step 1:** Implementar.
- [ ] **Step 2:** `-Captura` salva `tutorial-1.png`; conferir contra o canvas.
- [ ] **Step 3:** Teste manual: config com `TutorialVisto=false` abre o tutorial; *Pular* grava `true`; `DiscoVistoEm` de 5 dias atrás com aviso em 3 → balão aparece uma vez.
- [ ] **Step 4:** `.\testes\testes.ps1` → PASSA.
- [ ] **Step 5:** Commit `feat(interface): tutorial, ajuda por tela, tamanho da letra e aviso de disco esquecido`.

### Task 10: Documentação, capturas e versão 1.2.0

**Files:** `programa/versao.txt` (`1.2.0`), `README.md`, `docs/manual.md`, `docs/proposta-arquivos-apagados.md` (situação: implementada, espelho fora), `docs/telas/*.png` (novas capturas pelo `-Captura`).
- [ ] **Step 1:** Gerar capturas novas e substituir as de `docs/telas/` (nomes: `inicio.png`, `procurar.png`, `apagados.png`, `configuracoes.png`, `tutorial-1.png`, `assistente-4.png`); atualizar referências no README.
- [ ] **Step 2:** Manual: seções "Procurar um arquivo", "Arquivos apagados", "Configurações", passo 4 novo; README: tabela de peças com `Busca.psm1`, número de testes.
- [ ] **Step 3:** `.\testes\testes.ps1` → PASSA; anotar o total de testes no README.
- [ ] **Step 4:** Commit `docs: Guardião 1.2.0 — interface simples e sistema leve`.
