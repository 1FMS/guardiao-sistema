# Proposta: o usuário decide quando (e se) um arquivo apagado sai do backup

> Situação: **implementada na versão 1.2.0**. Padrão "para sempre" (`RegraApagados = Sempre`), opção "guardar por N dias"
> (`Prazo`), aviso ao encurtar o prazo e a tela **Arquivos apagados** com *Liberar espaço*. O **espelho** (apagar do
> backup junto com o computador) **ficou de fora**: contradiz "nada sai daqui sem você decidir".

## O problema

Hoje, um arquivo apagado no computador vai para a lixeira do backup e é **apagado de vez depois de 90 dias**
(`DiasLixeira = 90`). As versões anteriores seguem a mesma regra (`DiasVersoes = 90`).

Uma pessoa pode apagar um arquivo sem querer e só sentir falta dele meses depois, já passado o prazo.
Quando for procurar no backup, ele não estará mais lá.

## A ideia

**Nada sai do backup sem o usuário decidir.** Cada backup tem a sua regra para arquivos apagados, escolhida no
assistente e mudável em *Editar*:

| Regra | O que acontece | Observação |
|---|---|---|
| **Guardar para sempre** (padrão, recomendado) | Fica na lixeira do backup até o usuário apagar | Usa mais espaço |
| **Guardar por X dias** | Sai da lixeira depois do prazo (30 dias, 1 ano, 5 anos…) | Como hoje, com prazo livre |
| **Apagar do backup também** (espelho) | Sai do backup assim que sai do computador | Aviso em vermelho. **A decidir: entra ou fica de fora** |

```mermaid
flowchart TD
    A[Você apaga no computador<br/>espera 15 s - salvar do Word] --> B[Vai para a lixeira do backup<br/>pode ser restaurado]
    B --> C[Para sempre<br/>fica até você apagar]
    B --> D[Por X dias<br/>sai depois do prazo]
    B --> E[Apagar também<br/>sai na hora]
    C --> F[Disco cheio: só avisa,<br/>você decide o que limpar]
```

### Passo 4 do assistente (e tela Editar)

```
┌ Novo backup · passo 4 de 4 ─────────────────────────────────────────┐
│ Quando você apagar um arquivo no computador                         │
│  (•) Guardar no backup para sempre                    [Recomendado] │
│      Fica na lixeira do backup até você mesmo apagar.               │
│  ( ) Guardar por [ 365 ] dias e depois apagar                       │
│  ( ) Apagar do backup também                                        │
│      O backup fica igual ao computador. Apagou sem querer, perdeu.  │
│                                                                     │
│ Versões anteriores de cada arquivo                                  │
│  Guardar até [ 10 ] versões, por [ sempre ▾ ]                        │
│                                                                     │
│ ⚠ Guardar para sempre usa mais espaço. Se o disco ficar cheio,      │
│   o Guardião avisa e não apaga nada sozinho.                        │
│                                              [Voltar]  [Concluir]   │
└─────────────────────────────────────────────────────────────────────┘
```

### Tela nova: lixeira do backup

```
┌ Lixeira do backup · Documentos do PC ───────────────────────────────┐
│  Arquivos apagados: 312     Espaço usado: 1,4 GB    Regra: Para sempre│
│  [ Procurar pelo nome…                                        ]     │
│  Arquivo                         Apagado em     Há                  │
│  Contrato Silva 2025.docx        03/02/2026     320 dias            │
│  Procuração antiga.pdf           15/08/2025     1 ano               │
│  Rascunho parecer.docx           18/12/2026     2 dias              │
│                                                                     │
│  Liberar espaço: apagar de vez o que foi apagado há mais de [2 anos]│
│                                    [Apagar de vez…]  [Restaurar]    │
└─────────────────────────────────────────────────────────────────────┘
```

## Regras de comportamento

1. **Padrão "para sempre"** para backups novos. Na atualização, os backups existentes passam de 90 dias para
   "para sempre" (mais seguro; o usuário pode voltar a um prazo em *Editar*).
2. **Versões** ganham a mesma escolha: "sempre" ou um prazo, mantendo o limite de quantidade (padrão 10 por
   arquivo) para não crescer sem fim.
3. **Disco cheio nunca apaga nada sozinho.** O Guardião avisa perto do relógio (estado "Disco de backup cheio")
   e o usuário limpa pela tela da lixeira.
4. **Mudar a regra:** aumentar o prazo ou trocar para "para sempre" vale na hora. Trocar de "para sempre" para
   um prazo, ou diminuir o prazo, **pede confirmação** mostrando quantos arquivos e quanto espaço sairiam.
5. **Apagar de vez** na tela da lixeira pede confirmação e diz que não tem volta.
6. A **trava contra sumiço em massa** continua valendo em todas as regras, inclusive no espelho.

## Notas para implementar

- **Motor (`programa/Guardiao.psm1`):** `Clear-GVencidos` já ignora a limpeza quando `DiasLixeira` ou
  `DiasVersoes` é `0` (`-gt 0`). Ou seja, "para sempre" pode ser `0`; o que falta é a interface permitir.
  - Sugestão: campo novo `RegraApagados` (`Sempre` | `Prazo` | `Espelho`) no perfil, mantendo `DiasLixeira`
    para o prazo. Em `ConvertTo-GPerfil`, perfis antigos sem o campo viram `Sempre` (regra 1).
  - Espelho: em `Remove-GItem` e na parte de órfãos de `Invoke-GVarredura`, apagar direto em vez de mover para
    `Lixeira\` (só se a opção entrar).
- **Interface (`programa/guardiao.ps1`):** passo 4 de `Show-Assistente` (hoje usa `New-Numero 1 3650` para
  `DiasLixeira`/`DiasVersoes`, que impede o `0`): trocar por opções + campo de dias. Confirmação ao reduzir o
  prazo (regra 4). Tela da lixeira: pode nascer de `Show-Restaurar` (que já lista a lixeira) com o resumo de
  espaço e o "liberar espaço".
- **Serviço:** já existe o estado `SemEspaco` → "Disco de backup cheio"; conferir o aviso na bandeja.
- **Testes (`testes/testes.ps1`):** regra "para sempre" não apaga nada antigo; prazo apaga só o vencido;
  perfil antigo sem o campo vira "para sempre"; espelho (se entrar) apaga e respeita a trava.
- **Manual e README:** atualizar a seção de segurança e o passo 4.

## Até lá

Para deixar um backup guardando os apagados para sempre já agora, dá para pôr `"DiasLixeira": 0` (e, se quiser,
`"DiasVersoes": 0`) no perfil em `%USERPROFILE%\Guardiao\dados\config.json`. O serviço recarrega sozinho.
**Cuidado:** depois disso, **não abra esse backup em *Editar*** na interface atual. Ela não aceita `0` e, ao
concluir, grava **1 dia**, e a limpeza seguinte apagaria quase toda a lixeira. A implementação desta proposta
remove esse risco.
