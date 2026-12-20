# Versão C# (arquivada)

Primeira versão do Guardião, como aplicativo .NET Framework 4.8 (WinForms) compilado em um único `Guardiao.exe`.

Ela **não é a versão em uso**. No Windows 11 com o Smart App Control ligado, um `.exe` sem assinatura digital é
bloqueado, e assinar exige um certificado de assinatura de código. A versão em uso é a em PowerShell
(pasta `programa/` na raiz), que faz o mesmo sem precisar de certificado.

Fica aqui como referência e como caminho caso um dia o Guardião seja distribuído com assinatura:

- `src/Guardiao.Core` — motor (mesmas regras da versão PowerShell)
- `src/Guardiao.App` — interface e auto-instalação
- `tests/` — 24 testes xUnit (`tools/testar.ps1`)
- `tools/publicar.ps1` — compila, assina (com `-Certificado` ou `-Pfx`) e empacota

Requer o .NET SDK 8 para compilar.
