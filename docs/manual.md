GUARDIÃO DE ARQUIVOS — Manual
=============================

Backup sincronizado em tempo real de qualquer pasta (ou de um disco inteiro) para outro disco
— HD externo, pendrive ou outro disco interno. Guarda as versões anteriores e os arquivos
apagados. A janela é simples, com letra grande e explicação em cada tela.


INSTALAR
--------
Com um comando: abra o PowerShell (menu Iniciar > digite PowerShell), cole a linha abaixo e
tecle Enter. Ele baixa a versão mais nova do GitHub e abre o instalador.

  irm https://raw.githubusercontent.com/1FMS/guardiao-sistema/main/instalar-online.ps1 | iex

Ou pela pasta:
1. Copie a pasta do Guardião para o computador (pendrive, rede ou git clone).
2. Dê dois cliques em Instalar.cmd e responda "Sim".

Nos dois casos:
- Não precisa de administrador.
- Ele passa a abrir sozinho com o Windows e ganha atalho no Menu Iniciar e na Área de Trabalho.
- Na primeira vez, o assistente "Novo backup" abre sozinho.

Para atualizar na hora: rode o mesmo comando, ou o Instalar.cmd da versão nova. Backups e
configurações são mantidos. (Normalmente não precisa: ele se atualiza sozinho.)

Requisitos: Windows 10 ou 11. Usa o PowerShell 5.1 e o .NET Framework que já vêm no Windows;
nada precisa ser baixado.


CRIAR UM BACKUP (4 passos)
--------------------------
1. O que proteger — escolha uma pasta (Dropbox, OneDrive, Documentos, Área de Trabalho…) ou um
   disco inteiro. Em disco inteiro, as pastas do Windows, dos programas e o AppData são ignorados.
2. Tipos de arquivo — "Todos os arquivos" ou só grupos (Documentos, Planilhas, Imagens, Vídeos…).
   Dá para digitar outras extensões e o que ignorar (ex.: node_modules, *.bak, ou um caminho
   completo como C:\Users\ana\Dropbox).
3. Para qual disco — escolha na lista. O disco é reconhecido pela identidade dele: se o Windows
   trocar a letra (E:, F:…), o backup continua funcionando.
4. Quando apagar do backup — o que acontece quando você apaga um arquivo no computador:
   "Guardar no backup para sempre" (recomendado: fica em Arquivos apagados até você decidir)
   ou "Guardar por N dias e depois apagar". E quantas versões anteriores guardar (padrão 10)
   e por quanto tempo (padrão: sempre). Se você encurtar o prazo de um backup que já existe,
   o Guardião mostra quantos arquivos vão sair do backup e pede confirmação.

A primeira cópia começa na hora. Depois disso é tudo automático.


O QUE ACONTECE SOZINHO
----------------------
  No computador                      No backup
  ---------------------------------  ----------------------------------------------
  Criar ou salvar um arquivo         Copiado em poucos segundos
  Alterar um arquivo                 A versão anterior fica guardada em "Versões"
  Renomear ou mover                  O backup acompanha (sem copiar de novo)
  Apagar                             Fica guardado em "Arquivos apagados"
  Ligar o PC / reconectar o disco    Confere tudo e copia o que mudou nesse meio-tempo
  Disco de backup desconectado       Ícone laranja + aviso; nada se perde, espera o disco
  Disco esquecido por 3 dias         Aviso perto do relógio, uma vez por dia (ajustável)
  A cada 30 minutos                  Conferência completa (pega qualquer coisa que escapou)

Arquivos abertos (ex.: uma planilha aberta no Excel) são copiados assim que possível.
Arquivos "somente online" do Dropbox/OneDrive são baixados para entrar no backup
(dá para desligar isso no passo 4 do assistente).


FECHAR A JANELA NÃO PARA O BACKUP
---------------------------------
O backup roda num serviço separado, sem janela, que inicia junto com o Windows.
- Fechar a janela (X) só a esconde; o escudo continua perto do relógio.
- Mesmo se a interface fechar ou travar, o serviço continua copiando.
- Só "Sair" (botão direito no escudo) para o backup — e ele pergunta antes.


O ÍCONE PERTO DO RELÓGIO
------------------------
  Verde ......... tudo em dia
  Azul .......... copiando alterações
  Laranja ....... disco de backup desconectado, ou pausado
  Vermelho ...... precisa de atenção (abra o Guardião para ver o motivo)

Clique no escudo para abrir. Botão direito: Abrir o Guardião, Procurar um arquivo, Arquivos
apagados, Pausar (1 hora, 4 horas, até eu retomar) / Retomar, Sair.


A JANELA
--------
A tela inicial tem um quadro que diz se está tudo bem (verde) ou o que fazer (laranja), e três
botões grandes: "Procurar um arquivo", "Arquivos apagados" e "Como usar". Em toda tela há o
botão "Ajuda desta tela" e o botão "Voltar ao início" (ou a tecla Esc).

Como usar: um passo a passo de 4 telas que mostra o quadro, os botões e o ícone perto do
relógio. Abre sozinho na primeira vez e pode ser visto de novo quando quiser.


PROCURAR UM ARQUIVO E VER AS VERSÕES
------------------------------------
1. Na tela inicial, clique em "Procurar um arquivo".
2. Escolha "pelo nome do arquivo" ou "por palavras dentro do texto". A busca por texto lê
   documentos do Word (.docx e .doc), do LibreOffice (.odt), RTF e arquivos de texto; não lê
   PDF. Ela procura só na hora, sem deixar o computador lento no resto do tempo; o botão
   "Parar" interrompe na hora. Cada arquivo encontrado diz quantas versões estão guardadas.
3. Clique no arquivo. Do lado direito aparecem todas as versões guardadas, a mais nova em cima
   ("Hoje, às 10:12", "Ontem, às 16:40", …).
4. Escolha a versão e clique em:
   - "Abrir para ver": abre uma cópia só para olhar; não muda nada no computador;
   - "Recuperar esta versão": coloca esta versão no lugar do arquivo (a versão de agora
     continua guardada no backup);
   - "Salvar uma cópia em…": grava a versão em outro lugar.
"Ver as pastas" mostra o backup como pastas, para quem prefere navegar.


ARQUIVOS APAGADOS
-----------------
Quando você apaga um arquivo no computador, ele continua guardado no backup. Na tela inicial,
clique em "Arquivos apagados": a lista mostra os apagados esta semana e os de antes, com o
lugar onde cada um estava. Clique em "Recuperar" e ele volta para a mesma pasta (e sai da
lista). Se já existir um arquivo com esse nome lá, o Guardião pergunta antes de trocar (e guarda
o de lá no backup).

Liberar espaço: se o disco de backup encher, o Guardião avisa e não apaga nada sozinho. Em
"Liberar espaço…" você escolhe apagar de vez o que foi apagado há mais de 3 meses, 6 meses,
1 ano ou 2 anos; ele mostra quantos arquivos e quanto espaço antes de confirmar.

O que não tem volta aparece num botão vermelho, e a tecla Enter escolhe sempre a opção segura
("Cancelar" ou "Voltar").


CONFIGURAÇÕES
-------------
Botão no canto da tela inicial. Mostra cada pasta protegida num cartão (com "Alterar" e
"Remover"), e os botões "Proteger outra pasta", "Conferir tudo agora" e "Pausar por 1 hora".
Outras opções: começar junto com o Windows, atualizar sozinho, avisar se o disco de backup
ficar N dias sem ser conectado, tamanho da letra (A− / A+: Normal, Grande, Muito grande) e o
registro técnico.


Sem o programa (ex.: em outro PC), os arquivos estão no disco de backup, em pastas normais:
  Guardião\<nome do backup>\Atual      cópia de tudo, igual ao computador
  Guardião\<nome do backup>\Versões    versões anteriores (uma pasta por arquivo; nome = data)
  Guardião\<nome do backup>\Lixeira    arquivos apagados, por dia


SEGURANÇA DOS SEUS DADOS
------------------------
- Nada sai do backup sem você decidir: arquivos apagados ficam guardados para sempre, a não ser
  que você escolha um prazo no assistente ou use "Liberar espaço".
- Trava de segurança: se muitos arquivos "sumirem" de uma vez da origem (ex.: Dropbox
  desconectado da conta), o Guardião não mexe no backup e registra um aviso.
- Cópia segura: cada arquivo é gravado como temporário e só depois renomeado — se a energia
  cair no meio, nunca fica arquivo pela metade no backup.
- Remover um backup da lista, ou desinstalar o programa, NÃO apaga o que já foi copiado.


ATUALIZAÇÕES
------------
O Guardião se atualiza sozinho. Ao entrar no Windows e a cada 6 horas, ele procura no GitHub
uma versão nova publicada. Se achar, baixa, confere e instala sem perguntar: fecha por alguns
segundos e abre de novo. Seus backups e configurações continuam como estão, e um aviso perto
do relógio mostra a versão nova.
- "Procurar atualização agora": em Configurações.
- Para não atualizar sozinho, desmarque "Atualizar o Guardião sozinho" em Configurações.
- Se uma atualização falhar, o Guardião continua na versão que já estava instalada e anota o
  motivo no registro.


DESINSTALAR
-----------
Configurações do Windows > Aplicativos > Aplicativos instalados > Guardião de Arquivos >
Desinstalar. Os backups no disco de destino continuam lá.


ONDE FICAM AS COISAS
--------------------
%USERPROFILE%\Guardiao\programa\          o programa
%USERPROFILE%\Guardiao\dados\config.json  backups configurados
%USERPROFILE%\Guardiao\dados\logs\        registro diário (Configurações > Ver o registro técnico)
Agendador de Tarefas: "Guardião de Arquivos - Serviço" e "Guardião de Arquivos - Bandeja"


PERGUNTAS FREQUENTES
--------------------
Posso usar o mesmo disco da origem?
  Pode, mas o assistente avisa: protege contra arquivos apagados por engano, não contra defeito
  ou perda do disco. Prefira outro disco.

Posso ter vários backups?
  Sim — por exemplo Dropbox → HD externo e Documentos → outro disco interno. Cada um aparece
  num cartão em Configurações, e a busca procura em todos os que estão conectados.

O Windows bloqueou o Instalar.cmd ou os scripts.
  O Smart App Control / SmartScreen do Windows pode bloquear arquivos baixados da internet.
  Nesse caso a mensagem do Windows diz o motivo; o Guardião não tenta contornar esse bloqueio.
