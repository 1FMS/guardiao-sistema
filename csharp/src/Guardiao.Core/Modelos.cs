using System;
using System.Collections.Generic;
using System.Runtime.Serialization;

namespace Guardiao.Core
{
    /// <summary>Um backup configurado: uma origem, um disco de destino e as regras.</summary>
    [DataContract]
    public class Perfil
    {
        [DataMember] public string Id { get; set; } = Guid.NewGuid().ToString("N");
        [DataMember] public string Nome { get; set; } = "";
        /// <summary>Pasta ou raiz de disco de origem, ex.: C:\Users\ana\Dropbox ou C:\</summary>
        [DataMember] public string Origem { get; set; } = "";

        /// <summary>Identidade do volume de destino (\\?\Volume{GUID}\) — não muda se a letra mudar.</summary>
        [DataMember] public string DestinoVolumeId { get; set; } = "";
        [DataMember] public string DestinoRotulo { get; set; } = "";
        [DataMember] public string DestinoUltimaLetra { get; set; } = "";
        /// <summary>Pasta dentro do disco de destino, ex.: Guardião\Dropbox</summary>
        [DataMember] public string DestinoPasta { get; set; } = "";

        /// <summary>Extensões incluídas (".docx"). Vazio = todos os arquivos.</summary>
        [DataMember] public List<string> Extensoes { get; set; } = new List<string>();
        /// <summary>Padrões excluídos: nomes de pasta/arquivo com curingas (node_modules, *.bak).</summary>
        [DataMember] public List<string> Exclusoes { get; set; } = new List<string>();

        [DataMember] public bool IgnorarSomenteNuvem { get; set; }
        [DataMember] public int MaxVersoes { get; set; } = 10;
        [DataMember] public int DiasVersoes { get; set; } = 90;
        [DataMember] public int DiasLixeira { get; set; } = 90;
        [DataMember] public bool Ativo { get; set; } = true;

        public Perfil Clonar()
        {
            var p = (Perfil)MemberwiseClone();
            p.Extensoes = new List<string>(Extensoes ?? new List<string>());
            p.Exclusoes = new List<string>(Exclusoes ?? new List<string>());
            return p;
        }

        public override string ToString() => Nome;
    }

    [DataContract]
    public class Configuracao
    {
        [DataMember] public List<Perfil> Perfis { get; set; } = new List<Perfil>();
        [DataMember] public bool IniciarComWindows { get; set; } = true;
        [DataMember] public int IntervaloVarreduraMinutos { get; set; } = 30;
    }

    public enum EstadoPerfil { Parado, EmDia, Copiando, DiscoAusente, OrigemAusente, Pausado, Erro }

    public class ResultadoVarredura
    {
        public int Verificados, Copiados, Erros, ParaLixeira;
        public bool LimpezaSuspensa, DestinoAusente;
        public string Aviso;
    }

    public enum ResultadoCopia { Copiado, JaAtualizado, Ignorado, Bloqueado, SemEspaco, DestinoAusente, Erro }

    public static class GruposArquivo
    {
        public static readonly (string Nome, string[] Extensoes)[] Todos =
        {
            ("Documentos (Word, PDF, texto)", new[] { ".doc", ".docx", ".odt", ".rtf", ".txt", ".pdf", ".md" }),
            ("Planilhas (Excel, CSV)",        new[] { ".xls", ".xlsx", ".xlsm", ".ods", ".csv" }),
            ("Apresentações (PowerPoint)",    new[] { ".ppt", ".pptx", ".odp", ".key" }),
            ("Imagens e fotos",               new[] { ".jpg", ".jpeg", ".png", ".gif", ".bmp", ".tif", ".tiff", ".heic", ".webp", ".raw", ".cr2", ".nef", ".psd", ".cdr", ".ai", ".svg" }),
            ("Vídeos",                        new[] { ".mp4", ".mov", ".avi", ".mkv", ".wmv", ".m4v", ".3gp" }),
            ("Áudio",                         new[] { ".mp3", ".wav", ".m4a", ".aac", ".flac", ".ogg", ".wma" }),
            ("Compactados (ZIP, RAR)",        new[] { ".zip", ".rar", ".7z" }),
            ("E-mails (Outlook)",             new[] { ".pst", ".ost", ".msg", ".eml" }),
        };
    }
}
