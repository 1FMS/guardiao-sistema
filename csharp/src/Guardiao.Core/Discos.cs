using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;

namespace Guardiao.Core
{
    public class InfoDisco
    {
        public string Letra { get; set; }          // "D:\"
        public string Rotulo { get; set; }
        public string VolumeId { get; set; }       // \\?\Volume{...}\
        public DriveType Tipo { get; set; }
        public long Livre { get; set; }
        public long Total { get; set; }
        public string Formato { get; set; }

        public string TipoTexto => Tipo == DriveType.Removable ? "Removível (USB)" :
                                   Tipo == DriveType.Fixed ? "Disco interno/externo" :
                                   Tipo == DriveType.Network ? "Rede" : Tipo.ToString();
        public string Descricao => $"{Letra.TrimEnd('\\')}  {(string.IsNullOrEmpty(Rotulo) ? "(sem nome)" : Rotulo)}";
        public override string ToString() => Descricao;
    }

    /// <summary>Encontra discos e resolve o destino pela identidade do volume (a letra pode mudar).</summary>
    public static class Discos
    {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool GetVolumeNameForVolumeMountPoint(string mountPoint, StringBuilder volumeName, int bufferLength);

        public static string VolumeIdDe(string letra)
        {
            try
            {
                var raiz = Path.GetPathRoot(Path.GetFullPath(letra));
                var sb = new StringBuilder(64);
                return GetVolumeNameForVolumeMountPoint(raiz, sb, sb.Capacity) ? sb.ToString() : "";
            }
            catch { return ""; }
        }

        public static List<InfoDisco> Listar()
        {
            // Cada disco é consultado em paralelo com limite de tempo: um disco/rede que não responde não trava a lista.
            var tarefas = DriveInfo.GetDrives()
                .Where(d => d.DriveType == DriveType.Fixed || d.DriveType == DriveType.Removable || d.DriveType == DriveType.Network)
                .Select(d => System.Threading.Tasks.Task.Run(() =>
                {
                    try
                    {
                        if (!d.IsReady) return null;
                        return new InfoDisco
                        {
                            Letra = d.Name, Rotulo = d.VolumeLabel, Tipo = d.DriveType, Formato = d.DriveFormat,
                            Livre = d.AvailableFreeSpace, Total = d.TotalSize, VolumeId = VolumeIdDe(d.Name)
                        };
                    }
                    catch { return null; }
                })).ToArray();
            System.Threading.Tasks.Task.WaitAll(tarefas, TimeSpan.FromSeconds(4));
            return tarefas.Where(t => t.Status == System.Threading.Tasks.TaskStatus.RanToCompletion && t.Result != null)
                          .Select(t => t.Result).OrderBy(d => d.Letra).ToList();
        }

        /// <summary>Raiz atual do destino do perfil ("E:\"), ou null se o disco não está conectado.</summary>
        public static string ResolverRaiz(Perfil p)
        {
            if (!string.IsNullOrEmpty(p.DestinoVolumeId))
            {
                // Caminho rápido: a última letra conhecida ainda é o mesmo volume?
                if (!string.IsNullOrEmpty(p.DestinoUltimaLetra) && Directory.Exists(p.DestinoUltimaLetra) &&
                    string.Equals(VolumeIdDe(p.DestinoUltimaLetra), p.DestinoVolumeId, StringComparison.OrdinalIgnoreCase))
                    return p.DestinoUltimaLetra;
                // Procura o volume em todas as letras locais. Não usa IsReady/tamanho (podem travar em discos lentos).
                foreach (var d in DriveInfo.GetDrives())
                {
                    if (d.DriveType != DriveType.Fixed && d.DriveType != DriveType.Removable) continue;
                    if (string.Equals(VolumeIdDe(d.Name), p.DestinoVolumeId, StringComparison.OrdinalIgnoreCase) && Directory.Exists(d.Name))
                    { p.DestinoUltimaLetra = d.Name; return d.Name; }
                }
                return null;
            }
            // Sem identidade (ex.: pasta de rede): usa a letra/caminho salvo.
            return !string.IsNullOrEmpty(p.DestinoUltimaLetra) && Directory.Exists(p.DestinoUltimaLetra) ? p.DestinoUltimaLetra : null;
        }

        /// <summary>Pasta base do backup do perfil (ex.: E:\Guardião\Dropbox), ou null se indisponível.</summary>
        public static string ResolverBase(Perfil p)
        {
            var raiz = ResolverRaiz(p);
            return raiz == null ? null : Path.Combine(raiz, p.DestinoPasta ?? "");
        }

        public static string FormatarTamanho(long bytes)
        {
            string[] u = { "B", "KB", "MB", "GB", "TB" };
            double v = bytes; int i = 0;
            while (v >= 1024 && i < u.Length - 1) { v /= 1024; i++; }
            return $"{v:0.#} {u[i]}";
        }
    }
}
