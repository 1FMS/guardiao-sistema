using System;
using System.Collections.Generic;
using System.IO;

namespace Guardiao.Core
{
    public enum NivelRegistro { Info, Aviso, Erro }

    public class EntradaRegistro
    {
        public DateTime Quando { get; set; }
        public NivelRegistro Nivel { get; set; }
        public string Perfil { get; set; }
        public string Mensagem { get; set; }
        public override string ToString() =>
            $"{Quando:dd/MM HH:mm:ss}  {(Nivel == NivelRegistro.Info ? "" : Nivel.ToString().ToUpper() + ": ")}{(string.IsNullOrEmpty(Perfil) ? "" : "[" + Perfil + "] ")}{Mensagem}";
    }

    /// <summary>Log diário em arquivo + últimas entradas em memória para a interface.</summary>
    public class Registro
    {
        readonly string _pasta;
        readonly object _trava = new object();
        readonly LinkedList<EntradaRegistro> _recentes = new LinkedList<EntradaRegistro>();
        public const int MaxRecentes = 1000;

        public event Action<EntradaRegistro> NovaEntrada;

        public Registro(string pastaLogs)
        {
            _pasta = pastaLogs;
            if (_pasta != null) Directory.CreateDirectory(_pasta);
        }

        public static Registro Nulo() => new Registro(null);

        public void Info(string perfil, string msg) => Escrever(NivelRegistro.Info, perfil, msg);
        public void Aviso(string perfil, string msg) => Escrever(NivelRegistro.Aviso, perfil, msg);
        public void Erro(string perfil, string msg) => Escrever(NivelRegistro.Erro, perfil, msg);

        public void Escrever(NivelRegistro nivel, string perfil, string msg)
        {
            var e = new EntradaRegistro { Quando = DateTime.Now, Nivel = nivel, Perfil = perfil, Mensagem = msg };
            lock (_trava)
            {
                _recentes.AddLast(e);
                while (_recentes.Count > MaxRecentes) _recentes.RemoveFirst();
                if (_pasta != null)
                {
                    try { File.AppendAllText(Path.Combine(_pasta, $"{e.Quando:yyyy-MM-dd}.log"), e.ToString() + Environment.NewLine); }
                    catch { /* log nunca derruba o app */ }
                }
            }
            NovaEntrada?.Invoke(e);
        }

        public List<EntradaRegistro> Recentes()
        {
            lock (_trava) return new List<EntradaRegistro>(_recentes);
        }

        /// <summary>Apaga logs com mais de N dias.</summary>
        public void LimparAntigos(int dias)
        {
            if (_pasta == null) return;
            foreach (var f in Directory.GetFiles(_pasta, "*.log"))
                try { if (File.GetLastWriteTime(f) < DateTime.Now.AddDays(-dias)) File.Delete(f); } catch { }
        }
    }
}
