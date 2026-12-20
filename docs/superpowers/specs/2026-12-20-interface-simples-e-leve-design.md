# Guardião 1.2 — interface simples para idosos e sistema mais leve

Data: 20/12/2026 · Telas aprovadas: canvas "Guardião — telas simples" (claude.ai/artifact/LPbWgCu874YASNYj7BnXsr)

## Por quê

Uma pessoa idosa precisa conseguir usar o Guardião sozinha: ver os arquivos que estão no backup, procurar um
arquivo (pelo nome ou por palavras do texto), ver todas as versões dele e recuperar o que apagou sem querer.
Hoje a janela é técnica (tabela de 6 colunas, 6 botões, registro bruto) e o sistema pesa em PCs antigos.

## Objetivos

1. Interface minimalista, com tudo explicado em palavras simples e um tutorial na primeira vez.
2. Procurar arquivo por nome **ou por palavras dentro do texto** (Word e arquivos de texto), ver todas as versões, abrir para ver sem mudar nada, recuperar.
3. Tela de arquivos apagados (a [proposta já aprovada](../../proposta-arquivos-apagados.md)): nada sai do backup sem o usuário decidir.
4. Configurações separadas ("para quem instalou"), com as pastas protegidas em cartões.
5. Menos CPU, disco e processos em segundo plano, para PCs fracos e antigos.

## Não-objetivos

- Busca em PDF (exigiria instalar outro programa; o Guardião não instala nada).
- Índice de busca em segundo plano. A busca por texto é feita **só na hora da pesquisa** (decisão do usuário).
- Usar a Pesquisa do Windows (não indexa HD externo e pesa em PC antigo).
- Mudar o formato do backup no disco (`Atual\`, `Versões\`, `Lixeira\`) — backups existentes continuam valendo.
- Reescrever em outra linguagem: continua PowerShell 5.1 + WinForms (Smart App Control).

## Anti-objetivos (seria fracasso mesmo funcionando)

- O idoso apagar ou estragar o backup sem querer pela interface.
- A busca travar a janela ou deixar o PC lento enquanto o usuário espera.
- Perder arquivos antigos da lixeira por uma regra que o usuário não escolheu (o bug atual do *Editar* gravando 1 dia).
- Estado mostrado só por cor.

## Restrições

- PowerShell 5.1 e .NET Framework do Windows; sem `Add-Type` com código C# (compila DLL sem assinatura → Smart App Control). `Add-Type -AssemblyName` de assemblies do Framework é permitido.
- O instalador copia só os arquivos do primeiro nível de `programa\` (sem subpastas); `atualizar.ps1` confere uma lista de arquivos obrigatórios.
- PCs com 1366×768 e zoom de 100–150%.
- 19 testes existentes continuam passando.

## Abordagens consideradas para a busca por texto

| Abordagem | Prós | Contras |
|---|---|---|
| **Ler o texto só na hora da busca (escolhida)** | Zero custo no dia a dia; simples | Busca demorada em muitos arquivos (≈1 min para ~2.000 documentos num HD USB lento) |
| Índice montado aos poucos pelo serviço | Busca instantânea, inclusive em versões | Trabalho contínuo no PC antigo; primeira indexação de horas; mais complexidade e espaço |
| Pesquisa do Windows | Nada a fazer na leitura | Não olha HD externo; indexador pesado |

Para a tela inicial foram desenhadas duas opções; **escolhida a A** (um quadro de estado e três botões). Os cartões
da opção B foram para a tela de Configurações.

## Telas (como aprovadas no canvas)

Visual comum: Segoe UI, texto de 16 a 32 pt, botões com no mínimo 48 px de altura, contraste ≥ 4,5:1
(verde `#1E7B34`, laranja `#9A4A00`, azul `#1558C0`, texto `#1A1A1A`/`#3C4043`, fundo `#F4F5F7`). Estado sempre em
palavras além da cor. Layout por painéis com tamanho automático (nada em coordenadas fixas), para funcionar com
zoom e com o tamanho de letra escolhido.

1. **Início**: quadro de estado (escudo + frase + "última cópia hoje às 14:32" + "N backups · N arquivos"), três
   botões grandes — *Procurar um arquivo*, *Arquivos apagados*, *Como usar* — e, no rodapé, "Pode fechar esta
   janela…" + botão *Configurações*. Quando há problema, o quadro fica laranja/vermelho e diz o que fazer.
2. **Procurar**: escolha *pelo nome do arquivo* / *por palavras dentro do texto*; caixa grande + *Procurar*;
   *Ver as pastas* (navegar pelo backup dentro do próprio Guardião). Resultados em linhas grandes ("Em Documentos ›
   Contratos", "5 versões guardadas" ou o trecho do texto com as palavras grifadas; apagados marcados "Você apagou em…").
   Ao escolher um arquivo, a lista de versões em datas faladas ("Hoje, às 10:12", "Ontem, às 16:40"); botões
   *Abrir para ver* (cópia só-leitura no TEMP) e *Recuperar esta versão*, e um link menor *Salvar uma cópia em…*.
   Dica fixa explicando a diferença. Busca em todos os backups de uma vez. Barra de progresso e *Parar* durante a busca por texto.
3. **Arquivos apagados**: frase "Nada sai daqui sem você decidir", busca, grupos *Apagados esta semana* / *há mais
   tempo*, *Recuperar* em cada linha; rodapé com quantidade e espaço ocupado e *Liberar espaço…*.
4. **Configurações** ("para quem instalou"): cartões das pastas protegidas (nome, origem → destino, tipos, estado em
   palavras, *Alterar*, *Remover*), *Proteger outra pasta*, *Conferir tudo agora*, *Pausar por 1 hora*/*Retomar*;
   opções: começar com o Windows, atualizar sozinho, *Procurar atualização agora*, avisar se o disco ficar N dias sem
   ser conectado, tamanho da letra (A− / A+), *Ver o registro técnico*, versão.
5. **Tutorial** (4 passos, abre sozinho na primeira vez que a janela abre com um backup configurado; reabre em *Como
   usar*): escurece a janela e destaca uma parte de cada vez — 1) o quadro de estado, 2) *Procurar um arquivo*,
   3) *Arquivos apagados*, 4) "pode fechar, ele fica perto do relógio". Botões *Próximo*/*Voltar*/*Pular o tutorial*.
6. **Assistente Novo backup / Alterar**: os mesmos 4 passos, com o visual novo; o passo 4 vira o da proposta
   (apagados: *para sempre* (padrão) ou *por X dias*; versões: até N, por *sempre* ou X dias).
7. **Ícone perto do relógio**: menu reduzido — *Abrir o Guardião*, *Procurar um arquivo*, *Arquivos apagados*,
   *Pausar* ▸ / *Retomar*, *Sair*.

## Regras de comportamento

### Busca

- **Pelo nome**: parte do nome, sem diferenciar maiúsculas e acentos ("cancao" acha "Canção").
- **Por texto**: todas as palavras digitadas precisam aparecer no arquivo (em qualquer ordem), sem diferenciar
  maiúsculas e acentos. O trecho mostrado é o de ~80 caracteres em volta da primeira ocorrência.
- Formatos lidos: `.docx`, `.docm`, `.odt` (XML dentro do ZIP), `.txt`, `.md`, `.csv` (detecção de codificação),
  `.rtf` (limpeza de comandos), `.doc` antigo (melhor esforço: trechos de texto do arquivo binário). Arquivos acima
  de 30 MB são pulados.
- Onde procura: arquivos atuais e lixeira de todos os backups cujo disco está conectado. Versões antigas não entram
  na busca por texto (aparecem ao escolher o arquivo). Backup com disco desconectado: aviso "o disco de X não está
  conectado".
- Roda numa thread separada; resultados aparecem enquanto chegam; limite de 300 resultados; *Parar* interrompe.

### Arquivos apagados e versões (da proposta aprovada)

- Perfil ganha `RegraApagados` = `Sempre` | `Prazo`, com `DiasLixeira` para o prazo. **Espelho fica de fora** (decisão
  minha: é exatamente o anti-objetivo de perder arquivos; pode voltar à discussão depois).
- Versões: `DiasVersoes = 0` significa "para sempre", mantendo o limite `MaxVersoes` (padrão 10).
- Backups novos: apagados *para sempre*, versões 10 *para sempre*. Na atualização, perfis antigos sem `RegraApagados`
  viram `Sempre`; `DiasVersoes` existente é mantido.
- Diminuir o prazo (ou trocar de *para sempre* para prazo) pede confirmação mostrando quantos arquivos e quanto espaço sairiam.
- *Liberar espaço…*: "apagar de vez o que foi apagado há mais de [1 ano ▾]", com confirmação dizendo que não tem volta.
- Disco cheio nunca apaga nada sozinho: estado "Disco de backup cheio" + orientação para *Arquivos apagados › Liberar espaço*.
- *Recuperar* um apagado volta para o local original; se já existe um arquivo com esse nome lá, pergunta antes (o de lá vira versão no backup).

### Aviso de disco esquecido

- Configuração `AvisarDiscoAusenteDias` (padrão 3; 0 desliga). O serviço guarda quando cada disco esteve conectado
  pela última vez (`dados\discos-vistos.json`). Passado o prazo, aviso perto do relógio uma vez por dia: "O HD
  Externo não é conectado há 5 dias. Conecte-o para o backup continuar."

### Tamanho da letra

- `TamanhoLetra` = `Normal` (padrão, já grande) | `Grande` | `MuitoGrande` (×1,0 / ×1,15 / ×1,3). Vale para as janelas abertas a partir da mudança.

## Leveza (decisões minhas, sem mudar o uso)

1. **Procurar o disco sem abrir programa**: `Get-GVolumes` só roda o `mountvol.exe` quando o conjunto de letras de
   disco muda (`[Environment]::GetLogicalDrives()`), com revalidação no máximo a cada 60 s. Hoje, com o disco
   desconectado, roda a cada ~3 s.
2. **Estado gravado só quando muda**, mais um sinal de vida a cada 15 s (a interface considera o serviço parado após 45 s).
3. **Limpeza dos prazos e de pastas vazias uma vez por dia** por backup, não a cada conferência.
4. **Conferência mais barata**: a varredura não refaz o filtro nem confere a existência do disco a cada arquivo;
   a thread da conferência roda com prioridade mínima.
5. **Laço do serviço sem pipelines** (`Where-Object`/`Sort-Object`) sobre a fila de pendentes.
6. **Interface**: o temporizador só relê `estado.json` quando o arquivo mudou; as telas só redesenham o que mudou;
   busca e listagens fora da thread da janela.

## Estrutura do código (decisão minha)

- `programa/Guardiao.psm1`: motor (com as mudanças de regra e leveza).
- `programa/Busca.psm1` **(novo)**: extração de texto, normalização, busca por nome/texto, listagem de apagados — sem
  interface, testável. Entra na lista de arquivos obrigatórios do `atualizar.ps1`.
- `programa/guardiao.ps1`: interface reescrita (telas acima). Arquivo único continua (instalador copia só o 1º nível).
- `programa/servico.ps1`: leveza + discos vistos.
- `testes/testes.ps1`: novos testes para busca, extração de texto, regras de apagados/migração, `Get-GVolumes` sem processo.
- `docs/manual.md`, `README.md`, capturas em `docs/telas/`, `programa/versao.txt` → 1.2.0.

## Deixado para quem constrói

Detalhes de layout WinForms, mensagens de erro exatas no mesmo tom das telas, ordem das linhas na tela de apagados
dentro de cada grupo (mais recentes primeiro), textos do tutorial a partir das telas.
