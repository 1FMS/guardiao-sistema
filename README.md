# Guardião de Arquivos

Backup sincronizado **em tempo real** de qualquer pasta, ou de um disco inteiro, para outro disco (HD externo, pendrive ou disco interno), com **versões anteriores** e **lixeira**. Para Windows 10/11, em português.

- Copia em segundos o que você cria ou salva e acompanha renomear, mover e apagar.
- Guarda as versões anteriores de cada arquivo (padrão: 10 versões por 90 dias).
- O que você apaga vai para uma lixeira no backup, nunca é apagado de vez na hora.
- Reconhece o disco de backup pela identidade, não pela letra. Se o disco for desconectado, espera, e ao reconectar copia o que mudou.
- Você escolhe os tipos de arquivo: todos, ou grupos como Documentos, Planilhas, Imagens, Vídeos etc.
- Ícone perto do relógio, janela simples, assistente de 4 passos e tela para restaurar versões.
- **Não precisa instalar nada nem ser administrador**: usa só o PowerShell 5.1 e o .NET Framework que já vêm no Windows. Por isso funciona mesmo com o *Smart App Control* do Windows 11 ligado, sem precisar de certificado de assinatura.

![Janela principal](docs/telas/principal.png)

## Instalar

1. Copie esta pasta para o computador (pendrive, rede ou `git clone`).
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

São 17 testes. Eles cobrem o motor e o serviço rodando de verdade em segundo plano: tempo real, salvamento estilo Word, renomear pasta, lixeira, disco desconectado e reconectado, e pausa. Os testes usam só pastas temporárias.

## Estrutura

```
Instalar.cmd, instalar.ps1     instalação
programa/                      o que é instalado
testes/                        testes automatizados
ferramentas/                   migração dos scripts antigos (SyncD) para o Guardião
docs/                          manual, design e telas
csharp/                        primeira versão (.exe), arquivada (precisa de assinatura digital)
```

## Ideias para próximas versões

- Verificação de integridade (hash) dos arquivos do backup.
- Dois destinos ao mesmo tempo (ex.: HD + nuvem), na linha da regra 3-2-1.
- Alerta de "backup parado há X dias".
- Cópia de arquivos travados via *Shadow Copy*.
- Criptografia opcional do backup.
- Relatório semanal por notificação.
