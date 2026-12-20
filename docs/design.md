# Guardião de Arquivos — Design (v1)

Aplicativo Windows para qualquer pessoa manter um backup **sincronizado em tempo real** de
qualquer pasta (ou de um disco inteiro) em outro disco — interno ou externo — escolhendo
quais tipos de arquivo entram no backup.

Decisões tomadas: app Windows nativo · ícone na bandeja · guarda versões anteriores · interface em português.

> **Atualização:** o comportamento descrito aqui continua valendo, mas a implementação em uso é em
> **PowerShell** (pasta `programa/`), não C#. O `.exe` C# (pasta `csharp/`) é bloqueado pelo Smart App
> Control do Windows 11 sem assinatura digital. A versão PowerShell separa o backup num serviço sem janela
> (`servico.ps1`, iniciado pelo Agendador de Tarefas) e a interface (`guardiao.ps1`), que conversam por
> arquivos (`estado.json` e `comandos/`).

---

## 1. Como a pessoa usa

1. Abre o **Guardião** → clica em **Novo backup**.
2. Assistente em 4 passos:
   - **O que copiar:** escolhe a pasta de origem (ex.: `Dropbox`, `Documentos`) ou um disco inteiro (`C:`).
   - **Tipos de arquivo:** marca grupos prontos ou digita extensões:
     - Documentos (doc, docx, odt, rtf, txt, pdf) · Planilhas (xls, xlsx, ods, csv)
     - Apresentações (ppt, pptx, odp) · Imagens (jpg, png, heic, tif, psd, cdr…)
     - Vídeos · Áudio · **Todos os arquivos** · Personalizado (`.dwg, .xml`…)
     - Exclusões opcionais (ex.: `node_modules`, `*.tmp`).
   - **Para onde:** lista dos discos com nome, tipo (interno/externo/USB) e espaço livre.
   - **Versões e lixeira:** quantas versões guardar (padrão: 10, por até 90 dias) e por quanto tempo manter apagados (padrão: 90 dias).
3. Primeira cópia começa na hora, com barra de progresso. Depois disso tudo é automático.

Na bandeja (perto do relógio) o ícone mostra o estado:
🟢 em dia · 🔵 copiando · 🟡 disco de destino desconectado / pausado · 🔴 erro.
Menu: *Abrir · Sincronizar agora · Pausar 1 h / até reiniciar · Restaurar arquivos · Sair*.

## 2. Comportamento da sincronização (o que já foi provado nos scripts)

| No PC (origem) | No backup |
|---|---|
| Criar / salvar | Copia em ~4 s (espera o arquivo parar de mudar) |
| Alterar | Versão anterior vai para `Versões\`, a nova substitui |
| Renomear arquivo/pasta | Renomeia no backup, sem recopiar |
| Mover | A cópia acompanha |
| Apagar | Vai para `Lixeira\<data>\` (esvaziada após o prazo configurado) |
| Salvamento do Word (apaga/recria com temporários) | Tratado como simples alteração |
| PC desligado / disco desconectado | Ao voltar, varredura completa recupera tudo |

**Varredura completa:** no início do app, quando o disco reaparece, a cada 30 min e quando o
vigia perde eventos (buffer cheio). Compara tamanho + data; detecta órfãos (originais que
sumiram) e manda para a lixeira — com **trava de segurança**: se >20% dos arquivos
"sumirem" de uma vez, não mexe em nada e avisa (ex.: Dropbox desconectado da conta).

## 3. Estrutura no disco de destino

```
E:\Guardião\
  Dropbox\                      ← um por perfil
    .guardiao.json              ← identifica o perfil (permite restaurar em outro PC)
    Atual\...                   ← espelho dos arquivos
    Versões\pasta\arquivo.docx\2026-12-19_22-47-13.docx
    Lixeira\2026-12-19\pasta\arquivo.docx
  logs\
```

## 4. Arquitetura

Linguagem C#, compilado para **.NET Framework 4.8** (já vem em todo Windows 10/11 → o `.exe`
roda sem instalar nada). Desenvolvimento com o .NET SDK (instalado só nesta máquina).

```
Guardiao.Core   (biblioteca, sem interface — 100% testável)
  Perfil / Filtros / Política de versões e lixeira
  ConfigStore        %APPDATA%\Guardiao\config.json
  MapeadorCaminhos   origem ↔ Atual / Versões / Lixeira
  ResolvedorDisco    acha o destino pelo NÚMERO DE SÉRIE do volume, não pela letra
                     (o HD externo pode virar E: ou F: e o backup continua)
  MotorSync          cópia segura (arquivo temporário + renomear), preserva datas,
                     versões, varredura, órfãos, trava de segurança
  Vigia              FileSystemWatcher + fila com espera; renomear/mover/apagar
  Limpeza            remove versões e lixeira vencidas
  Registro           log diário + histórico consultável na interface

Guardiao.App    (WinForms)
  Ícone na bandeja · Janela principal (lista de backups, status, última cópia, tamanho)
  Assistente "Novo backup" · Tela Restaurar · Histórico · Configurações
  Iniciar com o Windows (registro HKCU\...\Run — sem administrador)

Guardiao.Tests  (xUnit) — motor, mapeamento, filtros, versões, renomear, trava de segurança
```

## 5. Detalhes que fazem diferença

- **Arquivos "somente online" (Dropbox/OneDrive):** opção por perfil —
  *baixar e copiar* (padrão, backup completo) ou *ignorar os que estão só na nuvem*
  (não enche o C: nem gasta internet).
- **Cópia segura:** grava em `arquivo.guardiao-tmp` e só depois renomeia → nunca fica um arquivo pela metade no backup se o PC desligar no meio.
- **Arquivo aberto/bloqueado:** tenta de novo a cada 30 s; aparece como "pendente" na interface.
- **Disco cheio:** checa espaço antes de copiar; avisa e pausa o perfil em vez de falhar repetidamente.
- **Prioridade baixa de disco/CPU:** não deixa o PC lento durante a primeira cópia.
- **Exclusões automáticas** ao escolher um disco inteiro: Windows, Arquivos de Programas, AppData, Lixeira, temporários.
- **Uma instância só**; se o app fechar inesperadamente, a varredura no próximo início recupera.

## 6. Fora da v1 — sugestões de melhoria (por prioridade)

1. **Verificação de integridade:** checagem semanal por hash (SHA-256) para detectar arquivos corrompidos no HD de backup.
2. **Criptografia do backup** (senha) — HD externo perdido/roubado não expõe documentos.
3. **Dois destinos (regra 3-2-1):** ex. HD externo + NAS/pasta de rede, ou + nuvem.
4. **Alerta de "backup parado":** notificação se o disco ficou desconectado por mais de X dias.
5. **Cópia de arquivos travados** (Outlook .pst, bancos de dados) via Shadow Copy — exige administrador.
6. **Instalador assinado** (assinatura de código) para o Windows SmartScreen não bloquear, e atualização automática.
7. **Restaurador portátil** gravado no próprio HD de backup — restaurar em outro PC sem instalar.
8. **Agendamento/limite:** sincronizar só em certos horários ou limitar velocidade (útil para destinos de rede).
9. **Relatório semanal** por e-mail ou notificação: quantos arquivos protegidos, espaço usado.
10. **Desduplicação** de arquivos idênticos para economizar espaço nas versões.

## 7. Migração do que já existe

Ao final: desativar as tarefas agendadas atuais ("Vigia em tempo real - Backup D" e
"Sincronizar Dropbox e Word para D") e criar no Guardião dois perfis equivalentes:
- **Dropbox** → D:, todos os arquivos
- **Documentos do PC** → C: inteiro, doc/docx/pdf, exclusões de sistema

aproveitando a cópia já existente em `D:\Backup PC` (sem recopiar ~1 GB).
