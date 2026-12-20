using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;
using Guardiao.Core;

namespace Guardiao.App
{
    class FormPrincipal : Form
    {
        readonly ContextoApp _app;
        readonly ListView _lista;
        readonly ListBox _atividade;
        readonly Label _status, _detalhe;
        readonly PictureBox _escudo;
        readonly Button _btnEditar, _btnRemover, _btnSync, _btnPausar, _btnRestaurar;
        readonly CheckBox _chkIniciar;
        EstadoPerfil _estadoDesenhado = (EstadoPerfil)(-1);
        int _ultimoLog;

        public FormPrincipal(ContextoApp app)
        {
            _app = app;
            Text = $"Guardião de Arquivos {Instalacao.Versao}" + (Instalacao.RodandoInstalado ? "" : " (portátil)");
            Icon = Visual.IconeApp;
            Font = Visual.Fonte;
            BackColor = Visual.Fundo;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Font;
            ClientSize = new Size(1000, 640);
            MinimumSize = new Size(820, 520);

            // ---- cabeçalho
            var cab = new Panel { Dock = DockStyle.Top, Height = 92, BackColor = Visual.Cartao, Padding = new Padding(20, 16, 20, 12) };
            _escudo = new PictureBox { Size = new Size(56, 56), Location = new Point(20, 18), SizeMode = PictureBoxSizeMode.Zoom };
            _status = new Label { AutoSize = true, Font = Visual.Titulo, ForeColor = Visual.Texto, Location = new Point(88, 18) };
            _detalhe = new Label { AutoSize = true, ForeColor = Visual.TextoSuave, Location = new Point(90, 54) };
            cab.Controls.AddRange(new Control[] { _escudo, _status, _detalhe });

            // ---- barra de ações
            var barra = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 56, Padding = new Padding(20, 12, 20, 8), WrapContents = false, BackColor = Visual.Fundo };
            barra.Controls.Add(Visual.Botao("+  Novo backup", true, (s, e) => Novo()));
            barra.Controls.Add(_btnEditar = Visual.Botao("Editar", false, (s, e) => Editar()));
            barra.Controls.Add(_btnRemover = Visual.Botao("Remover", false, (s, e) => Remover()));
            barra.Controls.Add(_btnSync = Visual.Botao("Sincronizar agora", false, (s, e) => _app.Orq.SincronizarAgora(Selecionado?.Perfil.Id)));
            barra.Controls.Add(_btnRestaurar = Visual.Botao("Restaurar arquivos…", false, (s, e) => _app.AbrirRestaurar(Selecionado?.Perfil.Id)));
            barra.Controls.Add(_btnPausar = Visual.Botao("Pausar", false, (s, e) => PausarRetomar()));

            // ---- lista de backups
            _lista = Visual.Lista();
            _lista.Dock = DockStyle.Fill;
            _lista.Columns.Add("Backup", 150);
            _lista.Columns.Add("Origem (o que é protegido)", 230);
            _lista.Columns.Add("Destino", 190);
            _lista.Columns.Add("Tipos", 120);
            _lista.Columns.Add("Situação", 200);
            _lista.Columns.Add("Última conferência", 120);
            _lista.SelectedIndexChanged += (s, e) => AtualizarBotoes();
            _lista.DoubleClick += (s, e) => Editar();
            var areaLista = new Panel { Dock = DockStyle.Fill, Padding = new Padding(20, 0, 20, 8) };
            areaLista.Controls.Add(_lista);

            // ---- atividade
            var areaLog = new Panel { Dock = DockStyle.Bottom, Height = 190, Padding = new Padding(20, 4, 20, 8) };
            _atividade = new ListBox { Dock = DockStyle.Fill, BorderStyle = BorderStyle.FixedSingle, Font = new Font("Segoe UI", 9f), IntegralHeight = false, HorizontalScrollbar = true };
            var tituloLog = new Label { Text = "Atividade recente", Dock = DockStyle.Top, Height = 24, Font = Visual.FonteNegrito, ForeColor = Visual.Texto };
            areaLog.Controls.Add(_atividade);
            areaLog.Controls.Add(tituloLog);

            // ---- rodapé
            var rodape = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 36, Padding = new Padding(20, 6, 20, 4), BackColor = Visual.Fundo };
            _chkIniciar = new CheckBox { Text = "Iniciar com o Windows (recomendado)", AutoSize = true, Checked = _app.Config.IniciarComWindows, Margin = new Padding(0, 2, 24, 0) };
            _chkIniciar.CheckedChanged += (s, e) => { _app.Config.IniciarComWindows = _chkIniciar.Checked; _app.Salvar(); ContextoApp.AplicarInicializacao(_chkIniciar.Checked); };
            var linkLogs = new LinkLabel { Text = "Abrir pasta de registros", AutoSize = true, Margin = new Padding(0, 3, 0, 0) };
            linkLogs.LinkClicked += (s, e) => Process.Start("explorer.exe", Path.Combine(ConfigStore.PastaDados, "logs"));
            rodape.Controls.Add(_chkIniciar);
            rodape.Controls.Add(linkLogs);

            Controls.Add(areaLista);
            Controls.Add(areaLog);
            Controls.Add(rodape);
            Controls.Add(barra);
            Controls.Add(cab);

            Shown += (s, e) => { if (_app.Config.Perfis.Count == 0) BeginInvoke((Action)Novo); };
            ReconstruirLista();
        }

        ControlePerfil Selecionado => _lista.SelectedItems.Count == 0 ? null : _lista.SelectedItems[0].Tag as ControlePerfil;

        void ReconstruirLista()
        {
            var selId = Selecionado?.Perfil.Id;
            _lista.BeginUpdate();
            _lista.Items.Clear();
            foreach (var c in _app.Orq.Perfis)
            {
                var it = new ListViewItem(new string[6]) { Tag = c, UseItemStyleForSubItems = false };
                _lista.Items.Add(it);
                if (c.Perfil.Id == selId) it.Selected = true;
            }
            if (_lista.SelectedItems.Count == 0 && _lista.Items.Count > 0) _lista.Items[0].Selected = true;
            _lista.EndUpdate();
            Atualizar();
        }

        public void Atualizar()
        {
            var perfis = _app.Orq.Perfis;
            if (perfis.Count != _lista.Items.Count || perfis.Where((c, i) => _lista.Items[i].Tag != c).Any()) { ReconstruirLista(); return; }

            foreach (ListViewItem it in _lista.Items)
            {
                var c = (ControlePerfil)it.Tag; var p = c.Perfil;
                var letra = string.IsNullOrEmpty(p.DestinoUltimaLetra) ? "" : p.DestinoUltimaLetra.TrimEnd('\\');
                Definir(it, 0, p.Nome + (p.Ativo ? "" : " (desativado)"));
                Definir(it, 1, p.Origem);
                Definir(it, 2, $"{(string.IsNullOrEmpty(p.DestinoRotulo) ? "Disco" : p.DestinoRotulo)} ({letra})  {p.DestinoPasta}");
                Definir(it, 3, p.Extensoes.Count == 0 ? "Todos os arquivos" : string.Join(" ", p.Extensoes.Take(5)) + (p.Extensoes.Count > 5 ? $" +{p.Extensoes.Count - 5}" : ""));
                var sit = c.EstadoTexto;
                var extra = !string.IsNullOrEmpty(c.Progresso) && c.Estado == EstadoPerfil.Copiando ? c.Progresso : c.Detalhe;
                if (!string.IsNullOrEmpty(extra)) sit += " — " + extra;
                Definir(it, 4, sit);
                it.SubItems[4].ForeColor = Visual.CorDe(c.Estado);
                Definir(it, 5, Visual.QuandoTexto(c.UltimaVarredura));
            }

            var estado = _app.Orq.EstadoGeral;
            if (estado != _estadoDesenhado)
            {
                _escudo.Image?.Dispose();
                _escudo.Image = Visual.DesenharEscudo(112, Visual.CorDe(estado), estado);
                _estadoDesenhado = estado;
            }
            var txt = _app.TextoGeral(estado);
            _status.Text = char.ToUpper(txt[0]) + txt.Substring(1);
            int ativos = perfis.Count(c => c.Perfil.Ativo);
            _detalhe.Text = perfis.Count == 0 ? "Clique em \"Novo backup\" para escolher uma pasta e um disco."
                : $"{ativos} backup(s) ativo(s) · cópia automática a cada alteração · versões e lixeira no disco de destino";
            _btnPausar.Text = _app.Orq.Pausado ? "Retomar" : "Pausar 1 hora";
            AtualizarBotoes();
            AtualizarAtividade();
        }

        static void Definir(ListViewItem it, int col, string texto)
        {
            if (it.SubItems[col].Text != texto) it.SubItems[col].Text = texto;
        }

        void AtualizarBotoes()
        {
            bool sel = Selecionado != null;
            _btnEditar.Enabled = _btnRemover.Enabled = sel;
            _btnSync.Enabled = _btnRestaurar.Enabled = _app.Orq.Perfis.Count > 0;
        }

        void AtualizarAtividade()
        {
            var rec = _app.Log.Recentes();
            if (rec.Count == _ultimoLog && rec.Count < Registro.MaxRecentes) return;
            _ultimoLog = rec.Count;
            _atividade.BeginUpdate();
            _atividade.Items.Clear();
            foreach (var e in Enumerable.Reverse(rec).Take(300)) _atividade.Items.Add(e.ToString());
            _atividade.EndUpdate();
        }

        void Novo()
        {
            using (var f = new FormAssistente(null))
                if (f.ShowDialog(this) == DialogResult.OK)
                {
                    _app.Config.Perfis.Add(f.Resultado);
                    _app.AplicarConfig();
                    ReconstruirLista();
                }
        }

        void Editar()
        {
            var c = Selecionado; if (c == null) return;
            using (var f = new FormAssistente(c.Perfil))
                if (f.ShowDialog(this) == DialogResult.OK)
                {
                    var i = _app.Config.Perfis.FindIndex(p => p.Id == c.Perfil.Id);
                    if (i >= 0) _app.Config.Perfis[i] = f.Resultado;
                    _app.AplicarConfig();
                    ReconstruirLista();
                }
        }

        void Remover()
        {
            var c = Selecionado; if (c == null) return;
            if (MessageBox.Show(this, $"Parar e remover o backup \"{c.Perfil.Nome}\"?\n\nOs arquivos já copiados para o disco de destino NÃO serão apagados.",
                    "Remover backup", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
            _app.Config.Perfis.RemoveAll(p => p.Id == c.Perfil.Id);
            _app.AplicarConfig();
            ReconstruirLista();
        }

        void PausarRetomar()
        {
            if (_app.Orq.Pausado) _app.Orq.Retomar(); else _app.Orq.Pausar(TimeSpan.FromHours(1));
            Atualizar();
        }
    }
}
