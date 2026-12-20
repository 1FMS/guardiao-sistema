using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Forms;
using Guardiao.Core;
using Microsoft.Win32;

namespace Guardiao.App
{
    /// <summary>Vida do app: ícone na bandeja, configuração, orquestrador e janela principal.</summary>
    class ContextoApp : ApplicationContext
    {
        public static ContextoApp Atual { get; private set; }

        public ConfigStore Store { get; }
        public Configuracao Config { get; private set; }
        public Registro Log { get; }
        public Orquestrador Orq { get; }

        readonly NotifyIcon _icone;
        readonly Control _ui;
        readonly System.Windows.Forms.Timer _timer;
        FormPrincipal _form;
        EstadoPerfil _ultimoEstado = (EstadoPerfil)(-1);
        bool _avisouBandeja;

        public ContextoApp(EventWaitHandle sinalMostrar, bool mostrarJanela)
        {
            Atual = this;
            _ui = new Control(); _ = _ui.Handle;   // para voltar à thread da interface

            Store = new ConfigStore(Path.Combine(ConfigStore.PastaDados, "config.json"));
            Log = new Registro(Path.Combine(ConfigStore.PastaDados, "logs"));
            Config = Store.Carregar();
            ImportarSeHouver();
            AplicarInicializacao(Config.IniciarComWindows);

            Orq = new Orquestrador(Log);
            Orq.Notificar += (t, m, erro) => NaUI(() => _icone.ShowBalloonTip(6000, t, m, erro ? ToolTipIcon.Warning : ToolTipIcon.Info));
            Orq.ConfigAlterada += () => NaUI(Salvar);

            _icone = new NotifyIcon { Icon = Visual.IconeDe(EstadoPerfil.Parado), Visible = true, Text = "Guardião de Arquivos", ContextMenuStrip = CriarMenu() };
            _icone.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) MostrarJanela(); };
            _icone.BalloonTipClicked += (s, e) => MostrarJanela();

            _timer = new System.Windows.Forms.Timer { Interval = 1000 };
            _timer.Tick += (s, e) => Atualizar();
            _timer.Start();

            Orq.Aplicar(Config);
            Orq.Iniciar();
            Log.Info(null, $"Guardião iniciado ({Config.Perfis.Count} backup(s))");

            new Thread(() => { while (true) { sinalMostrar.WaitOne(); NaUI(MostrarJanela); } }) { IsBackground = true }.Start();
            // Pedido para fechar sem perguntar (atualização ou desinstalação).
            var sinalSair = new EventWaitHandle(false, EventResetMode.AutoReset, Instalacao.EventoSair);
            new Thread(() => { sinalSair.WaitOne(); NaUI(() => Sair(perguntar: false)); }) { IsBackground = true }.Start();
            if (mostrarJanela || Config.Perfis.Count == 0) MostrarJanela();
        }

        public void NaUI(Action a)
        {
            try { if (_ui.InvokeRequired) _ui.BeginInvoke(a); else a(); } catch (ObjectDisposedException) { } catch (InvalidOperationException) { }
        }

        ContextMenuStrip CriarMenu()
        {
            var m = new ContextMenuStrip { Font = Visual.Fonte };
            var abrir = m.Items.Add("Abrir o Guardião", null, (s, e) => MostrarJanela());
            abrir.Font = Visual.FonteNegrito;
            m.Items.Add("Sincronizar agora", null, (s, e) => Orq.SincronizarAgora());
            var pausar = new ToolStripMenuItem("Pausar");
            pausar.DropDownItems.Add("Por 1 hora", null, (s, e) => Orq.Pausar(TimeSpan.FromHours(1)));
            pausar.DropDownItems.Add("Por 4 horas", null, (s, e) => Orq.Pausar(TimeSpan.FromHours(4)));
            pausar.DropDownItems.Add("Até eu retomar", null, (s, e) => Orq.Pausar(null));
            m.Items.Add(pausar);
            var retomar = m.Items.Add("Retomar", null, (s, e) => Orq.Retomar());
            m.Items.Add("Restaurar arquivos…", null, (s, e) => AbrirRestaurar());
            m.Items.Add(new ToolStripSeparator());
            m.Items.Add("Sair", null, (s, e) => Sair());
            m.Opening += (s, e) => { pausar.Visible = !Orq.Pausado; retomar.Visible = Orq.Pausado; };
            return m;
        }

        void Atualizar()
        {
            var estado = Orq.EstadoGeral;
            if (estado != _ultimoEstado) { _icone.Icon = Visual.IconeDe(estado); _ultimoEstado = estado; }
            var texto = "Guardião — " + TextoGeral(estado);
            _icone.Text = texto.Length > 63 ? texto.Substring(0, 63) : texto;
            if (_form != null && _form.Visible) _form.Atualizar();
        }

        public string TextoGeral(EstadoPerfil e)
        {
            switch (e)
            {
                case EstadoPerfil.EmDia: return "tudo em dia";
                case EstadoPerfil.Copiando: return "copiando alterações";
                case EstadoPerfil.DiscoAusente: return "disco de backup desconectado";
                case EstadoPerfil.Pausado: return Orq.PausadoAte.HasValue ? $"pausado até {Orq.PausadoAte:HH:mm}" : "pausado";
                case EstadoPerfil.Erro: return "precisa de atenção";
                default: return Config.Perfis.Count == 0 ? "nenhum backup configurado" : "desativado";
            }
        }

        public void MostrarJanela()
        {
            if (_form == null || _form.IsDisposed)
            {
                _form = new FormPrincipal(this);
                _form.FormClosing += (s, e) =>
                {
                    if (e.CloseReason != CloseReason.UserClosing) return;
                    e.Cancel = true; _form.Hide();
                    if (!_avisouBandeja)
                    {
                        _avisouBandeja = true;
                        _icone.ShowBalloonTip(5000, "O Guardião continua protegendo", "Ele segue funcionando aqui, perto do relógio. Clique no escudo para abrir.", ToolTipIcon.Info);
                    }
                };
            }
            _form.Show();
            if (_form.WindowState == FormWindowState.Minimized) _form.WindowState = FormWindowState.Normal;
            _form.Activate();
            _form.Atualizar();
        }

        public void AbrirRestaurar(string idPerfil = null)
        {
            if (Config.Perfis.Count == 0) { MessageBox.Show("Nenhum backup configurado ainda.", "Restaurar", MessageBoxButtons.OK, MessageBoxIcon.Information); return; }
            new FormRestaurar(this, idPerfil).Show();
        }

        public void Salvar()
        {
            try { Store.Salvar(Config); }
            catch (Exception ex) { Log.Erro(null, "Não foi possível salvar a configuração: " + ex.Message); }
        }

        /// <summary>Salva e reaplica (depois de criar/editar/remover backups).</summary>
        public void AplicarConfig()
        {
            Salvar();
            AplicarInicializacao(Config.IniciarComWindows);
            Orq.Aplicar(Config);
        }

        const string ChaveRun = @"Software\Microsoft\Windows\CurrentVersion\Run";
        public static void AplicarInicializacao(bool ligado)
        {
            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(ChaveRun, true))
                {
                    if (k == null) return;
                    if (ligado) k.SetValue("GuardiaoDeArquivos", $"\"{Application.ExecutablePath}\" --bandeja");
                    else if (k.GetValue("GuardiaoDeArquivos") != null) k.DeleteValue("GuardiaoDeArquivos");
                }
            }
            catch { }
        }

        /// <summary>Se houver "importar.json" ao lado do programa, adiciona esses backups (usado em migrações/instalação em lote).</summary>
        void ImportarSeHouver()
        {
            var arq = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "importar.json");
            if (!File.Exists(arq)) return;
            try
            {
                var novo = ConfigStore.Desserializar<Configuracao>(File.ReadAllText(arq));
                foreach (var p in novo.Perfis.Where(p => Config.Perfis.All(x => x.Id != p.Id))) Config.Perfis.Add(p);
                Salvar();
                File.Move(arq, arq + $".importado-{DateTime.Now:yyyyMMdd-HHmmss}");
                Log.Info(null, $"{novo.Perfis.Count} backup(s) importado(s) de importar.json");
            }
            catch (Exception ex) { Log.Erro(null, "Falha ao importar importar.json: " + ex.Message); }
        }

        public void Sair() => Sair(perguntar: true);

        public void Sair(bool perguntar)
        {
            if (perguntar && MessageBox.Show("Se sair, as alterações deixam de ser copiadas até o Guardião ser aberto de novo.\n\nSair mesmo assim?",
                "Sair do Guardião", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return;
            _timer.Stop();
            Orq.Dispose();
            _icone.Visible = false;
            _icone.Dispose();
            ExitThread();
        }
    }
}
