using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;

namespace Guardiao.Core
{
    /// <summary>
    /// Observa a origem de um perfil em tempo real e aplica no backup:
    /// criar/alterar → copiar · renomear/mover → renomear · apagar → lixeira.
    /// </summary>
    public class Vigia : IDisposable
    {
        enum Acao { Copiar, Apagar }
        class Pendente { public DateTime Quando; public Acao Acao; public int Tentativas; }
        struct Evento { public WatcherChangeTypes Tipo; public string Caminho, Antigo; public bool Erro; }

        readonly MotorSync _motor;
        readonly Registro _log;
        readonly Action _pedirVarredura;
        readonly FileSystemWatcher _fsw;
        readonly BlockingCollection<Evento> _fila = new BlockingCollection<Evento>();
        readonly Dictionary<string, Pendente> _pend = new Dictionary<string, Pendente>(StringComparer.OrdinalIgnoreCase);
        readonly Thread _thread;
        readonly CancellationTokenSource _cts = new CancellationTokenSource();

        /// <summary>Espera sem alterações antes de copiar (o arquivo terminou de ser salvo).</summary>
        public TimeSpan EsperaCopia { get; set; } = TimeSpan.FromSeconds(4);
        /// <summary>Espera antes de mandar para a lixeira (o Word apaga e recria o arquivo ao salvar).</summary>
        public TimeSpan EsperaApagar { get; set; } = TimeSpan.FromSeconds(15);
        public TimeSpan EsperaNovaTentativa { get; set; } = TimeSpan.FromSeconds(30);
        public const int MaxTentativas = 20;

        public int Pendentes { get { lock (_pend) return _pend.Count; } }
        public event Action Atividade;

        public Vigia(MotorSync motor, Registro log, Action pedirVarredura)
        {
            _motor = motor;
            _log = log ?? Registro.Nulo();
            _pedirVarredura = pedirVarredura;

            _fsw = new FileSystemWatcher(motor.Mapa.Origem)
            {
                IncludeSubdirectories = true,
                InternalBufferSize = 64 * 1024,
                NotifyFilter = NotifyFilters.FileName | NotifyFilters.DirectoryName | NotifyFilters.LastWrite | NotifyFilters.Size
            };
            _fsw.Created += (s, e) => _fila.Add(new Evento { Tipo = WatcherChangeTypes.Created, Caminho = e.FullPath });
            _fsw.Changed += (s, e) => _fila.Add(new Evento { Tipo = WatcherChangeTypes.Changed, Caminho = e.FullPath });
            _fsw.Deleted += (s, e) => _fila.Add(new Evento { Tipo = WatcherChangeTypes.Deleted, Caminho = e.FullPath });
            _fsw.Renamed += (s, e) => _fila.Add(new Evento { Tipo = WatcherChangeTypes.Renamed, Caminho = e.FullPath, Antigo = e.OldFullPath });
            _fsw.Error += (s, e) => _fila.Add(new Evento { Erro = true });

            _thread = new Thread(Laco) { IsBackground = true, Priority = ThreadPriority.BelowNormal, Name = "Vigia " + motor.Perfil.Nome };
        }

        public void Iniciar()
        {
            _fsw.EnableRaisingEvents = true;
            _thread.Start();
        }

        /// <summary>Agenda a cópia de um arquivo (ex.: bloqueados encontrados na varredura).</summary>
        public void AgendarCopia(string rel)
        {
            lock (_pend) _pend[rel] = new Pendente { Quando = DateTime.Now.Add(EsperaNovaTentativa), Acao = Acao.Copiar };
        }

        void Agendar(string rel, Acao acao, TimeSpan atraso)
        {
            if (rel == null) return;
            lock (_pend) _pend[rel] = new Pendente { Quando = DateTime.Now.Add(atraso), Acao = acao };
        }

        void Laco()
        {
            var tk = _cts.Token;
            while (!tk.IsCancellationRequested)
            {
                try
                {
                    if (_fila.TryTake(out var ev, 500, tk))
                    {
                        Tratar(ev);
                        while (_fila.TryTake(out ev)) Tratar(ev);
                    }
                    Processar();
                }
                catch (OperationCanceledException) { break; }
                catch (Exception ex) { _log.Erro(_motor.Perfil.Nome, "Vigia: " + ex.Message); }
            }
        }

        void Tratar(Evento ev)
        {
            if (ev.Erro)
            {
                _log.Aviso(_motor.Perfil.Nome, "Muitas alterações de uma vez — fazendo varredura completa");
                _pedirVarredura?.Invoke();
                return;
            }
            var mapa = _motor.Mapa;
            var filtro = _motor.Filtro;
            var rel = mapa.Relativo(ev.Caminho);
            ev.Caminho = Mapeador.Longo(ev.Caminho);   // para Directory.Exists funcionar em caminhos longos

            switch (ev.Tipo)
            {
                case WatcherChangeTypes.Created:
                case WatcherChangeTypes.Changed:
                    if (rel == null) return;
                    if (Directory.Exists(ev.Caminho))
                    {
                        if (ev.Tipo == WatcherChangeTypes.Created && filtro.IncluirCaminhoPasta(rel)) AgendarPasta(ev.Caminho);
                    }
                    else if (filtro.IncluirArquivo(rel)) Agendar(rel, Acao.Copiar, EsperaCopia);
                    break;

                case WatcherChangeTypes.Deleted:
                    if (rel != null && _motor.ExisteNoBackup(rel)) Agendar(rel, Acao.Apagar, EsperaApagar);
                    break;

                case WatcherChangeTypes.Renamed:
                    var relVelho = mapa.Relativo(ev.Antigo);
                    lock (_pend) if (relVelho != null) _pend.Remove(relVelho);
                    if (Directory.Exists(ev.Caminho))
                    {
                        bool incluiNovo = rel != null && filtro.IncluirCaminhoPasta(rel);
                        if (incluiNovo && relVelho != null && _motor.Renomear(relVelho, rel)) { }
                        else if (!incluiNovo && relVelho != null && _motor.ExisteNoBackup(relVelho)) Agendar(relVelho, Acao.Apagar, EsperaApagar);
                        if (incluiNovo) AgendarPasta(ev.Caminho);   // confere se falta algo
                    }
                    else
                    {
                        bool incVelho = relVelho != null && filtro.IncluirArquivo(relVelho);
                        bool incNovo = rel != null && filtro.IncluirArquivo(rel);
                        if (incVelho && incNovo) { _motor.Renomear(relVelho, rel); Agendar(rel, Acao.Copiar, EsperaCopia); }
                        else if (incNovo) Agendar(rel, Acao.Copiar, EsperaCopia);            // temporário → nome real (Word salvando)
                        else if (incVelho && _motor.ExisteNoBackup(relVelho)) Agendar(relVelho, Acao.Apagar, EsperaApagar); // nome real → temporário
                    }
                    break;
            }
        }

        void AgendarPasta(string pasta)
        {
            try
            {
                foreach (var f in Directory.EnumerateFiles(Mapeador.Longo(pasta), "*", SearchOption.AllDirectories))
                {
                    var r = _motor.Mapa.Relativo(f);
                    if (r != null && _motor.Filtro.IncluirArquivo(r)) Agendar(r, Acao.Copiar, EsperaCopia);
                }
            }
            catch (Exception ex) { _log.Aviso(_motor.Perfil.Nome, $"Não foi possível ler a pasta {pasta}: {ex.Message}"); }
        }

        void Processar()
        {
            List<KeyValuePair<string, Pendente>> prontos;
            var agora = DateTime.Now;
            lock (_pend) prontos = _pend.Where(p => p.Value.Quando <= agora).ToList();
            if (prontos.Count == 0) return;

            foreach (var kv in prontos)
            {
                if (_cts.IsCancellationRequested) return;
                var rel = kv.Key; var p = kv.Value;
                bool concluido = true;
                if (p.Acao == Acao.Copiar)
                {
                    var r = _motor.Copiar(rel);
                    if (r == ResultadoCopia.DestinoAusente)
                    {
                        // Disco saiu: mantém na fila sem contar tentativa; o orquestrador pausa o vigia
                        // e a varredura ao reconectar garante a cópia.
                        concluido = false;
                        lock (_pend) if (_pend.TryGetValue(rel, out var atual) && atual == p) p.Quando = DateTime.Now.Add(EsperaNovaTentativa);
                    }
                    else if (r == ResultadoCopia.Bloqueado || r == ResultadoCopia.SemEspaco || r == ResultadoCopia.Erro)
                    {
                        p.Tentativas++;
                        if (p.Tentativas >= MaxTentativas)
                            _log.Erro(_motor.Perfil.Nome, $"Desistindo de copiar {rel} após {p.Tentativas} tentativas (arquivo aberto ou com erro). A próxima varredura tenta de novo.");
                        else
                        {
                            concluido = false;
                            var espera = r == ResultadoCopia.SemEspaco ? TimeSpan.FromMinutes(5) : EsperaNovaTentativa;
                            lock (_pend) if (_pend.TryGetValue(rel, out var atual) && atual == p) p.Quando = DateTime.Now.Add(espera);
                        }
                    }
                }
                else
                {
                    var origem = _motor.Mapa.NaOrigem(rel);
                    if (!File.Exists(origem) && !Directory.Exists(origem)) _motor.Apagar(rel);   // senão voltou a existir: nada a fazer
                }
                if (concluido) lock (_pend) if (_pend.TryGetValue(rel, out var atual) && atual == p) _pend.Remove(rel);
            }
            Atividade?.Invoke();
        }

        public void Dispose()
        {
            _fsw.EnableRaisingEvents = false;
            _cts.Cancel();
            if (_thread.IsAlive) _thread.Join(3000);
            _fsw.Dispose();
        }
    }
}
