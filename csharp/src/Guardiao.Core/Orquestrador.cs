using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;

namespace Guardiao.Core
{
    /// <summary>Estado em tempo de execução de um perfil (o que a interface mostra).</summary>
    public class ControlePerfil
    {
        public Perfil Perfil { get; internal set; }
        public EstadoPerfil Estado { get; internal set; } = EstadoPerfil.Parado;
        public string Detalhe { get; internal set; } = "";
        public string Progresso { get; internal set; } = "";
        public DateTime? UltimaVarredura { get; internal set; }
        public string BaseAtual { get; internal set; }
        public int Pendentes => Vigia?.Pendentes ?? 0;
        public MotorSync Motor { get; internal set; }

        internal Vigia Vigia;
        internal volatile bool Varrendo;
        internal volatile bool PedidoVarredura;
        internal DateTime ProximaVarredura = DateTime.MinValue;
        internal CancellationTokenSource CtsVarredura;

        public string EstadoTexto
        {
            get
            {
                switch (Estado)
                {
                    case EstadoPerfil.EmDia: return "Em dia";
                    case EstadoPerfil.Copiando: return Pendentes > 0 && !Varrendo ? $"Copiando ({Pendentes} na fila)" : "Conferindo/copiando";
                    case EstadoPerfil.DiscoAusente: return "Disco de destino desconectado";
                    case EstadoPerfil.OrigemAusente: return "Pasta de origem não encontrada";
                    case EstadoPerfil.Pausado: return "Pausado";
                    case EstadoPerfil.Erro: return "Atenção";
                    default: return "Desativado";
                }
            }
        }
    }

    /// <summary>
    /// Liga/desliga vigias e varreduras de todos os perfis, percebe disco desconectado/reconectado
    /// (verifica a cada poucos segundos) e avisa a interface.
    /// </summary>
    public class Orquestrador : IDisposable
    {
        readonly Registro _log;
        readonly object _trava = new object();
        List<ControlePerfil> _perfis = new List<ControlePerfil>();
        Configuracao _cfg = new Configuracao();
        Timer _timer;
        int _noTick;
        DateTime? _pausadoAte;
        bool _pausado;
        DateTime _ultimaLimpezaLogs = DateTime.MinValue;

        public TimeSpan IntervaloVerificacao { get; set; } = TimeSpan.FromSeconds(3);

        /// <summary>Algo mudou no estado de um perfil (chamado fora da thread da interface).</summary>
        public event Action<ControlePerfil> EstadoMudou;
        /// <summary>Pedido de notificação: título, mensagem, é erro?</summary>
        public event Action<string, string, bool> Notificar;
        /// <summary>A configuração mudou sozinha (ex.: disco ganhou outra letra) e deve ser salva.</summary>
        public event Action ConfigAlterada;

        public Orquestrador(Registro log) { _log = log ?? Registro.Nulo(); }

        public IReadOnlyList<ControlePerfil> Perfis { get { lock (_trava) return _perfis.ToList(); } }
        public bool Pausado => _pausado;
        public DateTime? PausadoAte => _pausadoAte;

        public void Iniciar()
        {
            _timer = new Timer(_ => Tick(), null, TimeSpan.Zero, IntervaloVerificacao);
        }

        /// <summary>Aplica uma nova configuração (perfis adicionados/alterados/removidos).</summary>
        public void Aplicar(Configuracao cfg)
        {
            lock (_trava)
            {
                foreach (var c in _perfis) Desligar(c, EstadoPerfil.Parado, "", avisar: false);
                _cfg = cfg;
                _perfis = cfg.Perfis.Select(p => new ControlePerfil { Perfil = p }).ToList();
            }
            foreach (var c in Perfis) EstadoMudou?.Invoke(c);
            ThreadPool.QueueUserWorkItem(_ => Tick());
        }

        public void SincronizarAgora(string idPerfil = null)
        {
            foreach (var c in Perfis.Where(c => idPerfil == null || c.Perfil.Id == idPerfil)) c.PedidoVarredura = true;
            ThreadPool.QueueUserWorkItem(_ => Tick());
        }

        public void Pausar(TimeSpan? duracao)
        {
            _pausado = true;
            _pausadoAte = duracao.HasValue ? DateTime.Now.Add(duracao.Value) : (DateTime?)null;
            _log.Info(null, duracao.HasValue ? $"Backup pausado até {_pausadoAte:HH:mm}" : "Backup pausado");
            ThreadPool.QueueUserWorkItem(_ => Tick());
        }

        public void Retomar()
        {
            _pausado = false; _pausadoAte = null;
            _log.Info(null, "Backup retomado");
            SincronizarAgora();
        }

        /// <summary>Pior estado entre os perfis (para a cor do ícone).</summary>
        public EstadoPerfil EstadoGeral
        {
            get
            {
                var ps = Perfis.Where(c => c.Perfil.Ativo).ToList();
                if (ps.Count == 0) return EstadoPerfil.Parado;
                if (_pausado) return EstadoPerfil.Pausado;
                if (ps.Any(c => c.Estado == EstadoPerfil.Erro || c.Estado == EstadoPerfil.OrigemAusente)) return EstadoPerfil.Erro;
                if (ps.Any(c => c.Estado == EstadoPerfil.DiscoAusente)) return EstadoPerfil.DiscoAusente;
                if (ps.Any(c => c.Estado == EstadoPerfil.Copiando)) return EstadoPerfil.Copiando;
                return EstadoPerfil.EmDia;
            }
        }

        void Tick()
        {
            if (Interlocked.Exchange(ref _noTick, 1) == 1) return;
            try
            {
                if (_pausado && _pausadoAte.HasValue && DateTime.Now >= _pausadoAte) Retomar();
                foreach (var c in Perfis)
                {
                    try { Verificar(c); }
                    catch (Exception ex) { Definir(c, EstadoPerfil.Erro, ex.Message); _log.Erro(c.Perfil.Nome, ex.Message); }
                }
                if (DateTime.Now - _ultimaLimpezaLogs > TimeSpan.FromDays(1)) { _log.LimparAntigos(60); _ultimaLimpezaLogs = DateTime.Now; }
            }
            finally { Interlocked.Exchange(ref _noTick, 0); }
        }

        void Verificar(ControlePerfil c)
        {
            var p = c.Perfil;
            if (!p.Ativo) { Desligar(c, EstadoPerfil.Parado, ""); return; }
            if (_pausado) { Desligar(c, EstadoPerfil.Pausado, ""); return; }

            var letraAntes = p.DestinoUltimaLetra;
            var baseDestino = Discos.ResolverBase(p);
            if (letraAntes != p.DestinoUltimaLetra) ConfigAlterada?.Invoke();

            if (baseDestino == null)
            {
                if (c.Estado != EstadoPerfil.DiscoAusente)
                {
                    var nome = string.IsNullOrEmpty(p.DestinoRotulo) ? "de backup" : $"\"{p.DestinoRotulo}\"";
                    Desligar(c, EstadoPerfil.DiscoAusente, $"Conecte o disco {nome}");
                    _log.Aviso(p.Nome, $"Disco {nome} desconectado — backup em espera");
                    Notificar?.Invoke("Disco de backup desconectado", $"{p.Nome}: conecte o disco {nome}. As alterações serão copiadas quando ele voltar.", false);
                }
                return;
            }
            if (!Directory.Exists(p.Origem))
            {
                if (c.Estado != EstadoPerfil.OrigemAusente)
                {
                    Desligar(c, EstadoPerfil.OrigemAusente, p.Origem);
                    _log.Aviso(p.Nome, "Pasta de origem não encontrada: " + p.Origem);
                    Notificar?.Invoke("Pasta de origem não encontrada", $"{p.Nome}: {p.Origem}", true);
                }
                return;
            }

            if (c.Vigia == null || !string.Equals(c.BaseAtual, baseDestino, StringComparison.OrdinalIgnoreCase))
            {
                bool voltou = c.Estado == EstadoPerfil.DiscoAusente || c.Estado == EstadoPerfil.OrigemAusente;
                Desligar(c, c.Estado, c.Detalhe, avisar: false);
                Ligar(c, baseDestino);
                if (voltou)
                {
                    _log.Info(p.Nome, "Disco reconectado — conferindo o que mudou");
                    Notificar?.Invoke("Disco de backup reconectado", $"{p.Nome}: conferindo e copiando o que mudou.", false);
                }
                c.PedidoVarredura = true;
            }

            var intervalo = TimeSpan.FromMinutes(Math.Max(5, _cfg.IntervaloVarreduraMinutos));
            if (!c.Varrendo && (c.PedidoVarredura || DateTime.Now >= c.ProximaVarredura))
                IniciarVarredura(c, intervalo);
            else if (!c.Varrendo && c.Estado != EstadoPerfil.Erro)
                Definir(c, c.Pendentes > 0 ? EstadoPerfil.Copiando : EstadoPerfil.EmDia, c.Pendentes > 0 ? "" : c.Detalhe);
            else if (c.Varrendo)
                EstadoMudou?.Invoke(c);   // atualiza progresso
        }

        void Ligar(ControlePerfil c, string baseDestino)
        {
            Directory.CreateDirectory(baseDestino);
            try { File.WriteAllText(Path.Combine(baseDestino, ".guardiao.json"), ConfigStore.Serializar(c.Perfil)); } catch { }
            c.Motor = new MotorSync(c.Perfil, baseDestino, _log);
            c.Vigia = new Vigia(c.Motor, _log, () => c.PedidoVarredura = true);
            c.Vigia.Atividade += () => EstadoMudou?.Invoke(c);
            c.Vigia.Iniciar();
            c.BaseAtual = baseDestino;
            _log.Info(c.Perfil.Nome, $"Vigiando {c.Perfil.Origem} → {baseDestino}");
        }

        void Desligar(ControlePerfil c, EstadoPerfil estado, string detalhe, bool avisar = true)
        {
            c.CtsVarredura?.Cancel();
            if (c.Vigia != null) { try { c.Vigia.Dispose(); } catch { } c.Vigia = null; }
            c.Motor = null;
            c.BaseAtual = null;
            if (avisar) Definir(c, estado, detalhe);
        }

        void IniciarVarredura(ControlePerfil c, TimeSpan intervalo)
        {
            var motor = c.Motor; var vigia = c.Vigia;
            if (motor == null) return;
            c.Varrendo = true;
            c.PedidoVarredura = false;
            var cts = c.CtsVarredura = new CancellationTokenSource();
            Definir(c, EstadoPerfil.Copiando, "Conferindo arquivos…");
            var t = new Thread(() =>
            {
                try
                {
                    var bloqueados = new List<string>();
                    var r = motor.Varrer(cts.Token, prog => { c.Progresso = prog; EstadoMudou?.Invoke(c); }, bloqueados);
                    if (cts.IsCancellationRequested) return;
                    foreach (var b in bloqueados) vigia?.AgendarCopia(b);
                    c.UltimaVarredura = DateTime.Now;
                    c.ProximaVarredura = DateTime.Now.Add(intervalo);
                    c.Progresso = "";
                    if (r.DestinoAusente) return;   // o próximo Tick marca o disco como desconectado
                    if (r.Copiados > 0 || r.ParaLixeira > 0 || r.Erros > 0)
                        _log.Info(c.Perfil.Nome, $"Varredura: {r.Verificados} verificados, {r.Copiados} copiados, {r.ParaLixeira} para a lixeira, {r.Erros} erros");
                    if (r.Aviso != null)
                    {
                        Definir(c, EstadoPerfil.Erro, r.Aviso);
                        Notificar?.Invoke("Guardião: atenção", $"{c.Perfil.Nome}: {r.Aviso}", true);
                    }
                    else Definir(c, c.Pendentes > 0 ? EstadoPerfil.Copiando : EstadoPerfil.EmDia,
                                 bloqueados.Count > 0 ? $"{bloqueados.Count} arquivo(s) aberto(s) aguardando" : "");
                }
                catch (Exception ex)
                {
                    _log.Erro(c.Perfil.Nome, "Erro na varredura: " + ex.Message);
                    Definir(c, EstadoPerfil.Erro, ex.Message);
                }
                finally { c.Varrendo = false; EstadoMudou?.Invoke(c); }
            })
            { IsBackground = true, Priority = ThreadPriority.BelowNormal, Name = "Varredura " + c.Perfil.Nome };
            t.Start();
        }

        void Definir(ControlePerfil c, EstadoPerfil estado, string detalhe)
        {
            bool mudou = c.Estado != estado || c.Detalhe != detalhe;
            c.Estado = estado; c.Detalhe = detalhe ?? "";
            if (mudou) EstadoMudou?.Invoke(c);
        }

        public void Dispose()
        {
            _timer?.Dispose();
            foreach (var c in Perfis) Desligar(c, EstadoPerfil.Parado, "", avisar: false);
        }
    }
}
