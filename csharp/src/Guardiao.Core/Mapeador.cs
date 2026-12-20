using System;
using System.Globalization;
using System.IO;

namespace Guardiao.Core
{
    /// <summary>Traduz caminhos da origem para Atual / Versões / Lixeira no destino.</summary>
    public class Mapeador
    {
        public const string PastaAtual = "Atual", PastaVersoes = "Versões", PastaLixeira = "Lixeira";
        public const string FormatoVersao = "yyyy-MM-dd_HH-mm-ss";

        public string Origem { get; }
        public string Base { get; }

        public Mapeador(string origem, string baseDestino)
        {
            Origem = Normalizar(origem);
            Base = Normalizar(baseDestino);
        }

        static string Normalizar(string c)
        {
            c = Path.GetFullPath(c);
            return c.Length > 3 ? c.TrimEnd('\\') : c;   // mantém "C:\"
        }

        // Todos os caminhos devolvidos para operações de arquivo levam o prefixo \\?\ (caminhos longos).
        public string RaizAtual => Longo(Path.Combine(Base, PastaAtual));
        public string RaizVersoes => Longo(Path.Combine(Base, PastaVersoes));
        public string RaizLixeira => Longo(Path.Combine(Base, PastaLixeira));

        /// <summary>Relativo à origem, ou null se o caminho não está dentro dela.</summary>
        public string Relativo(string caminhoOrigem)
        {
            caminhoOrigem = Curto(caminhoOrigem);
            if (string.IsNullOrEmpty(caminhoOrigem)) return null;
            var o = Origem.EndsWith("\\") ? Origem : Origem + "\\";
            if (!caminhoOrigem.StartsWith(o, StringComparison.OrdinalIgnoreCase)) return null;
            var r = caminhoOrigem.Substring(o.Length).TrimEnd('\\');
            return r.Length == 0 ? null : r;
        }

        public string NaOrigem(string rel) => Longo(Path.Combine(Origem, rel));
        public string NoAtual(string rel) => Path.Combine(RaizAtual, rel);
        /// <summary>Pasta que guarda as versões de um arquivo: Versões\pasta\arquivo.docx\</summary>
        public string PastaDeVersoes(string rel) => Path.Combine(RaizVersoes, rel);
        public string NovaVersao(string rel, DateTime quando) =>
            Path.Combine(PastaDeVersoes(rel), quando.ToString(FormatoVersao, CultureInfo.InvariantCulture) + Path.GetExtension(rel));
        public string NaLixeira(string rel, DateTime dia) =>
            Path.Combine(RaizLixeira, dia.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture), rel);

        /// <summary>
        /// Prefixo \\?\ para o Windows aceitar caminhos com mais de 260 caracteres
        /// (funciona mesmo com "caminhos longos" desligado no sistema).
        /// </summary>
        public static string Longo(string c)
        {
            if (string.IsNullOrEmpty(c) || c.StartsWith(@"\\?\")) return c;
            if (c.StartsWith(@"\\")) return @"\\?\UNC\" + c.Substring(2);
            return @"\\?\" + c;
        }

        /// <summary>Remove o prefixo \\?\ (para mostrar ao usuário ou passar ao Explorer).</summary>
        public static string Curto(string c)
        {
            if (c == null) return null;
            if (c.StartsWith(@"\\?\UNC\")) return @"\\" + c.Substring(8);
            if (c.StartsWith(@"\\?\")) return c.Substring(4);
            return c;
        }

        public static bool TentarLerDataVersao(string arquivoVersao, out DateTime quando) =>
            DateTime.TryParseExact(Path.GetFileNameWithoutExtension(arquivoVersao), FormatoVersao,
                                   CultureInfo.InvariantCulture, DateTimeStyles.None, out quando);
    }
}
