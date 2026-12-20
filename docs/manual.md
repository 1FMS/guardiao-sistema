GUARDIÃO DE ARQUIVOS — Manual
=============================

Backup sincronizado em tempo real de qualquer pasta (ou de um disco inteiro) para outro disco
— HD externo, pendrive ou outro disco interno. Guarda versões anteriores e uma lixeira.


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
4. Versões e lixeira — quantas versões guardar (padrão 10, por até 90 dias) e por quanto tempo
   manter apagados (padrão 90 dias).

A primeira cópia começa na hora. Depois disso é tudo automático.


O QUE ACONTECE SOZINHO
----------------------
  No computador                      No backup
  ---------------------------------  ----------------------------------------------
  Criar ou salvar um arquivo         Copiado em poucos segundos
  Alterar um arquivo                 A versão anterior fica guardada em "Versões"
  Renomear ou mover                  O backup acompanha (sem copiar de novo)
  Apagar                             Vai para a "Lixeira" do backup
  Ligar o PC / reconectar o disco    Confere tudo e copia o que mudou nesse meio-tempo
  Disco de backup desconectado       Ícone amarelo + aviso; nada se perde, espera o disco
  A cada 30 minutos                  Conferência completa (pega qualquer coisa que escapou)

Arquivos abertos (ex.: uma planilha aberta no Excel) são copiados assim que possível.
Arquivos "somente online" do Dropbox/OneDrive são baixados para entrar no backup
(dá para desligar isso no passo 4).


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
  Amarelo ....... disco de backup desconectado, ou pausado
  Vermelho ...... precisa de atenção (abra o Guardião para ver o motivo)

Clique no escudo para abrir. Botão direito: Sincronizar agora, Pausar, Restaurar, Sair.


RECUPERAR UM ARQUIVO
--------------------
1. Abra o Guardião > "Restaurar arquivos…".
2. Digite parte do nome e clique em Procurar ("Incluir apagados" mostra também a lixeira).
3. Selecione o arquivo; embaixo aparecem a versão atual e as anteriores.
4. Escolha a versão e clique em:
   - "Restaurar no local original" (a versão de agora continua guardada no histórico), ou
   - "Salvar uma cópia em…", ou "Abrir esta versão" só para olhar.

Sem o programa (ex.: em outro PC), os arquivos estão no disco de backup, em pastas normais:
  Guardião\<nome do backup>\Atual      cópia de tudo, igual ao computador
  Guardião\<nome do backup>\Versões    versões anteriores (uma pasta por arquivo; nome = data)
  Guardião\<nome do backup>\Lixeira    apagados, por dia


SEGURANÇA DOS SEUS DADOS
------------------------
- Nada é apagado de vez na hora: apagados vão para a lixeira do backup e só são removidos
  depois do prazo que você escolheu.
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
- "Procurar atualização agora": no menu do ícone perto do relógio.
- Para não atualizar sozinho, desmarque "Atualizar automaticamente" no rodapé da janela.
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
%USERPROFILE%\Guardiao\dados\logs\        registro diário do que foi copiado (link na janela)
Agendador de Tarefas: "Guardião de Arquivos - Serviço" e "Guardião de Arquivos - Bandeja"


PERGUNTAS FREQUENTES
--------------------
Posso usar o mesmo disco da origem?
  Pode, mas o assistente avisa: protege contra arquivos apagados por engano, não contra defeito
  ou perda do disco. Prefira outro disco.

Posso ter vários backups?
  Sim — por exemplo Dropbox → HD externo e Documentos → outro disco interno. Cada um aparece
  numa linha da janela principal.

O Windows bloqueou o Instalar.cmd ou os scripts.
  O Smart App Control / SmartScreen do Windows pode bloquear arquivos baixados da internet.
  Nesse caso a mensagem do Windows diz o motivo; o Guardião não tenta contornar esse bloqueio.
