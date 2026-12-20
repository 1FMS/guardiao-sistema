using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace Guardiao.Core
{
    /// <summary>Decide o que entra no backup.</summary>
    public class Filtro
    {
        // Sempre ignorados: temporários do Office, metadados de sincronizadores, nosso próprio temporário.
        static readonly string[] ArquivosSempreIgnorados =
            { "~$*", "~*.tmp", "*.tmp", "desktop.ini", "thumbs.db", ".dropbox", ".dropbox.attr", "*" + MotorSync.SufixoTemp, ".ds_store" };
        static readonly string[] PastasSempreIgnoradas =
            { ".dropbox.cache", "$recycle.bin", "system volume information", ".~lock*" };
        // Ignoradas quando a origem é um disco inteiro (ou contém o perfil do usuário).
        static readonly string[] PastasDeSistema =
            { "windows", "windows.old", "program files", "program files (x86)", "programdata", "recovery",
              "perflogs", "$winreagent", "onedrivetemp", "appdata", "$windows.~bt", "$windows.~ws", "msocache" };

        readonly HashSet<string> _ext;
        readonly Regex[] _exclArquivo, _exclPasta;
        readonly bool _origemEhDisco;
        readonly string _origem;
        readonly string[] _exclCaminhos;   // exclusões com caminho completo (ex.: C:\Users\ana\Dropbox)

        public Filtro(Perfil p)
        {
            _ext = new HashSet<string>((p.Extensoes ?? new List<string>()).Select(NormalizarExtensao).Where(e => e != null),
                                       StringComparer.OrdinalIgnoreCase);
            var todas = (p.Exclusoes ?? new List<string>()).Select(e => e.Trim()).Where(e => e.Length > 0).ToList();
            bool EhCaminho(string e) => e.Contains(":") || e.StartsWith(@"\\");
            _exclCaminhos = todas.Where(EhCaminho).Select(e => e.TrimEnd('\\') + "\\").ToArray();
            var excl = todas.Where(e => !EhCaminho(e)).ToList();
            _origem = (p.Origem ?? "").TrimEnd('\\');
            _exclArquivo = ArquivosSempreIgnorados.Concat(excl).Select(Curinga).ToArray();
            _origemEhDisco = Path.GetPathRoot(p.Origem ?? "")?.TrimEnd('\\').Equals((p.Origem ?? "").TrimEnd('\\'), StringComparison.OrdinalIgnoreCase) == true;
            var pastas = PastasSempreIgnoradas.AsEnumerable();
            if (_origemEhDisco) pastas = pastas.Concat(PastasDeSistema);
            else pastas = pastas.Concat(new[] { "appdata" });
            _exclPasta = pastas.Concat(excl).Select(Curinga).ToArray();
        }

        public bool TodosOsArquivos => _ext.Count == 0;

        public static string NormalizarExtensao(string e)
        {
            if (string.IsNullOrWhiteSpace(e)) return null;
            e = e.Trim().TrimStart('*').ToLowerInvariant();
            return e.StartsWith(".") ? e : "." + e;
        }

        static Regex Curinga(string padrao) =>
            new Regex("^" + Regex.Escape(padrao.Trim()).Replace(@"\*", ".*").Replace(@"\?", ".") + "$",
                      RegexOptions.IgnoreCase | RegexOptions.Compiled | RegexOptions.CultureInvariant);

        /// <summary>A pasta (nome simples) deve ser percorrida?</summary>
        public bool IncluirPasta(string nomePasta) => !_exclPasta.Any(r => r.IsMatch(nomePasta));

        /// <summary>Caminho relativo à origem: o arquivo entra no backup?</summary>
        bool CaminhoExcluido(string relativo)
        {
            if (_exclCaminhos.Length == 0) return false;
            var completo = _origem + "\\" + relativo + "\\";
            return _exclCaminhos.Any(e => completo.StartsWith(e, StringComparison.OrdinalIgnoreCase));
        }

        public bool IncluirArquivo(string relativo)
        {
            if (string.IsNullOrEmpty(relativo) || CaminhoExcluido(relativo)) return false;
            var partes = relativo.Split('\\');
            for (int i = 0; i < partes.Length - 1; i++)
                if (!IncluirPasta(partes[i])) return false;
            var nome = partes[partes.Length - 1];
            if (_exclArquivo.Any(r => r.IsMatch(nome))) return false;
            return TodosOsArquivos || _ext.Contains(Path.GetExtension(nome));
        }

        /// <summary>Caminho relativo de uma pasta: está dentro de uma área excluída?</summary>
        public bool IncluirCaminhoPasta(string relativo)
        {
            if (string.IsNullOrEmpty(relativo)) return true;
            return !CaminhoExcluido(relativo) && relativo.Split('\\').All(IncluirPasta);
        }
    }
}
