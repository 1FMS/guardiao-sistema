# Guardião de Arquivos

Backup sincronizado **em tempo real** de qualquer pasta, ou de um disco inteiro, para outro disco (HD externo, pendrive ou disco interno), com **versões anteriores** e **lixeira**. Para Windows 10/11, em português.

- Copia em segundos o que você cria ou salva e acompanha renomear, mover e apagar.
- Guarda as versões anteriores de cada arquivo (padrão: 10 versões por 90 dias).
- O que você apaga vai para uma lixeira no backup, nunca é apagado de vez na hora.
- Reconhece o disco de backup pela identidade, não pela letra. Se o disco for desconectado, espera, e ao reconectar copia o que mudou.
- Você escolhe os tipos de arquivo: todos, ou grupos como Documentos, Planilhas, Imagens, Vídeos etc.
- Ícone perto do relógio, janela simples, assistente de 4 passos e tela para restaurar versões.
- **Atualiza sozinho** quando uma versão nova é publicada aqui no GitHub (*Releases*).
- **Não precisa instalar nada nem ser administrador**: usa só o PowerShell 5.1 e o .NET Framework que já vêm no Windows. Por isso funciona mesmo com o *Smart App Control* do Windows 11 ligado, sem precisar de certificado de assinatura.

![Janela principal](docs/telas/principal.png)

## Instalar

### Com um comando (recomendado)

Abra o **PowerShell** (menu Iniciar › digite *PowerShell*), cole e tecle Enter:

```powershell
irm https://raw.githubusercontent.com/1FMS/guardiao-sistema/main/instalar-online.ps1 | iex
```

Ele baixa a versão mais nova daqui do GitHub e abre o instalador, que pergunta antes de instalar. Não precisa ser administrador. Depois, o assistente **Novo backup** abre na primeira vez. O mesmo comando serve para reinstalar ou atualizar na hora.

### Sem internet ou pelo pendrive

1. Copie esta pasta para o computador (`git clone`, *Code › Download ZIP*, pendrive ou rede).
2. Dê dois cliques em **`Instalar.cmd`** e responda *Sim*.
3. O assistente **Novo backup** abre na primeira vez.

O manual completo está em [docs/manual.md](docs/manual.md). Para desinstalar, use *Configurações › Aplicativos*. Os backups já feitos continuam no disco.

### Telas

| Assistente: tipos de arquivo | Assistente: disco de destino | Restaurar versões |
|---|---|---|
| ![](docs/telas/assistente-2.png) | ![](docs/telas/assistente-3.png) | ![](docs/telas/restaurar.png) |

## Como funciona

| Peça | O que faz |
|---|---|
| `programa/servico.ps1` | Serviço sem janela, iniciado no login pelo Agendador de Tarefas. Vigia as pastas (`FileSystemWatcher`), confere os discos a cada 3 s e faz uma conferência completa ao iniciar, ao reconectar o disco e a cada 30 min. |
| `programa/Guardiao.psm1` | Motor: filtro, cópia segura (temporário + renomear), versões, renomear/mover, lixeira, varredura com trava contra sumiço em massa, limpeza dos prazos e identificação de discos (`mountvol`). |
| `programa/guardiao.ps1` | Interface WinForms: ícone na bandeja, janela principal, assistente, restauração. Conversa com o serviço por arquivos (`estado.json` e `comandos/`). |
| `programa/atualizar.ps1` | Atualização automática: ao entrar no Windows e a cada 6 h, procura a *release* mais nova do repositório em `programa/repositorio.txt`, confere o pacote e roda o instalador sem perguntar. |
| `instalar.ps1` / `programa/desinstalar.ps1` | Instalação por usuário em `%USERPROFILE%\Guardiao`, tarefas agendadas, atalhos e entrada em *Aplicativos instalados*. |

No disco de backup, tudo fica em pastas normais, que podem ser abertas sem o programa:

```
<disco>\Guardião\<nome do backup>\
    Atual\      cópia igual ao computador
    Versões\    <arquivo>\yyyy-MM-dd_HH-mm-ss.ext  (versões anteriores)
    Lixeira\    yyyy-MM-dd\...                     (apagados, por dia)
```

## Testes

```powershell
.\testes\testes.ps1
```

São 19 testes. Eles cobrem o motor, a escolha de versão da atualização automática (e a recusa de pacotes ruins) e o serviço rodando de verdade em segundo plano: tempo real, salvamento estilo Word, renomear pasta, lixeira, disco desconectado e reconectado, e pausa. Os testes usam só pastas temporárias.

## Publicar uma versão nova (atualiza todos os PCs)

Os PCs com o Guardião procuram versão nova ao entrar no Windows e a cada 6 horas. Só uma **release publicada** dispara a atualização; enviar para a `main` sozinho não muda nada nos PCs.

1. Faça e teste a mudança (`.\testes\testes.ps1`) e envie para a `main`.
2. Atualize `programa/versao.txt` (ex.: `1.2.0`).
3. No GitHub: **Releases › Draft a new release**, crie a tag **`v1.2.0`** (sempre maior que a anterior), escreva o que mudou e clique em **Publish release**.

Para testar antes num PC só, marque **Set as a pre-release**: pré-lançamentos e rascunhos são ignorados pela atualização automática. Nesse PC, instale pelo `Instalar.cmd` de um `git clone`.

No Guardião, o menu do ícone tem **Procurar atualização agora**, e a opção **Atualizar automaticamente** fica no rodapé da janela. Quem consegue publicar releases neste repositório controla o que roda nos PCs: use a verificação em duas etapas na conta do GitHub.

## Estrutura

```
Instalar.cmd, instalar.ps1     instalação
instalar-online.ps1            instalação por um comando (baixa do GitHub)
programa/                      o que é instalado
testes/                        testes automatizados
ferramentas/                   migração dos scripts antigos (SyncD) para o Guardião
docs/                          manual, design e telas
csharp/                        primeira versão (.exe), arquivada (precisa de assinatura digital)
```

## Ideias para próximas versões

- **Arquivos apagados guardados para sempre, ou pelo prazo que o usuário escolher**: proposta pronta para
  implementar em [docs/proposta-arquivos-apagados.md](docs/proposta-arquivos-apagados.md).

- Verificação de integridade (hash) dos arquivos do backup.
- Dois destinos ao mesmo tempo (ex.: HD + nuvem), na linha da regra 3-2-1.
- Alerta de "backup parado há X dias".
- Cópia de arquivos travados via *Shadow Copy*.
- Criptografia opcional do backup.
- Relatório semanal por notificação.
