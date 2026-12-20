using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;
using Guardiao.Core;

namespace Guardiao.App
{
    /// <summary>Procurar um arquivo no backup (ou na lixeira) e restaurar a versão desejada.</summary>
    class FormRestaurar : Form
    {
        class Achado
        {
            public string Rel;          // relativo à origem
            public string Caminho;      // arquivo no backup
            public DateTime? DiaLixeira;
        }

        readonly ContextoApp _app;
        readonly ComboBox _perfil;
        readonly TextBox _busca;
        readonly CheckBox _lixeira;
        readonly ListView _arquivos, _versoes;
        readonly Label _info;
        readonly Button _restaurar, _salvarComo, _abrirPasta;
        MotorSync _motor;

        public FormRestaurar(ContextoApp app, string idPerfil)
        {
            _app = app;
            Text = "Restaurar arquivos — Guardião";
            Icon = Visual.IconeApp;
            Font = Visual.Fonte;
            BackColor = Visual.Fundo;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Font;
            ClientSize = new Size(960, 640);
            MinimumSize = new Size(760, 500);

            var topo = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 54, Padding = new Padding(16, 14, 16, 6), WrapContents = false };
            topo.Controls.Add(new Label { Text = "Backup:", AutoSize = true, Margin = new Padding(0, 6, 4, 0) });
            _perfil = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 180, Margin = new Padding(0, 2, 16, 0) };
            foreach (var p in app.Config.Perfis) _perfil.Items.Add(p);
            _perfil.SelectedItem = app.Config.Perfis.FirstOrDefault(p => p.Id == idPerfil) ?? app.Config.Perfis.FirstOrDefault();
            topo.Controls.Add(_perfil);
            topo.Controls.Add(new Label { Text = "Nome do arquivo:", AutoSize = true, Margin = new Padding(0, 6, 4, 0) });
            _busca = new TextBox { Width = 260, Margin = new Padding(0, 2, 8, 0) };
            _busca.KeyDown += (s, e) => { if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; Buscar(); } };
            topo.Controls.Add(_busca);
            _lixeira = new CheckBox { Text = "Incluir apagados (lixeira)", AutoSize = true, Checked = true, Margin = new Padding(0, 5, 12, 0) };
            topo.Controls.Add(_lixeira);
            var b = Visual.Botao("Procurar", true, (s, e) => Buscar()); b.Margin = new Padding(0);
            topo.Controls.Add(b);

            _info = new Label { Dock = DockStyle.Top, Height = 24, Padding = new Padding(18, 2, 0, 0), ForeColor = Visual.TextoSuave,
                                Text = "Digite parte do nome (ou deixe vazio para ver tudo) e clique em Procurar." };

            _arquivos = Visual.Lista();
            _arquivos.Dock = DockStyle.Fill;
            _arquivos.Columns.Add("Arquivo", 260);
            _arquivos.Columns.Add("Pasta", 330);
            _arquivos.Columns.Add("Situação", 150);
            _arquivos.Columns.Add("Tamanho", 90);
            _arquivos.Columns.Add("Modificado", 120);
            _arquivos.SelectedIndexChanged += (s, e) => MostrarVersoes();
            var areaArq = new Panel { Dock = DockStyle.Fill, Padding = new Padding(16, 0, 16, 6) };
            areaArq.Controls.Add(_arquivos);

            var baixo = new Panel { Dock = DockStyle.Bottom, Height = 230, Padding = new Padding(16, 0, 16, 12) };
            _versoes = Visual.Lista();
            _versoes.Dock = DockStyle.Fill;
            _versoes.Columns.Add("Versão", 200);
            _versoes.Columns.Add("Salva no PC em", 160);
            _versoes.Columns.Add("Guardada até", 160);
            _versoes.Columns.Add("Tamanho", 100);
            _versoes.SelectedIndexChanged += (s, e) => AtualizarBotoes();
            _versoes.DoubleClick += (s, e) => Abrir();
            var acoes = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 46, Padding = new Padding(0, 10, 0, 0) };
            acoes.Controls.Add(_restaurar = Visual.Botao("Restaurar no local original", true, (s, e) => RestaurarOriginal()));
            acoes.Controls.Add(_salvarComo = Visual.Botao("Salvar uma cópia em…", false, (s, e) => SalvarComo()));
            acoes.Controls.Add(Visual.Botao("Abrir esta versão", false, (s, e) => Abrir()));
            acoes.Controls.Add(_abrirPasta = Visual.Botao("Mostrar no backup", false, (s, e) => MostrarNoBackup()));
            baixo.Controls.Add(_versoes);
            baixo.Controls.Add(acoes);
            baixo.Controls.Add(new Label { Text = "Versões do arquivo selecionado", Dock = DockStyle.Top, Height = 24, Font = Visual.FonteNegrito });

            Controls.Add(areaArq);
            Controls.Add(baixo);
            Controls.Add(_info);
            Controls.Add(topo);
            _perfil.SelectedIndexChanged += (s, e) => { _arquivos.Items.Clear(); _versoes.Items.Clear(); _motor = null; };
            AtualizarBotoes();
        }

        Perfil PerfilEscolhido => _perfil.SelectedItem as Perfil;

        bool PrepararMotor()
        {
            var p = PerfilEscolhido; if (p == null) return false;
            var baseDest = Discos.ResolverBase(p);
            if (baseDest == null)
            {
                MessageBox.Show(this, $"O disco de backup \"{p.DestinoRotulo}\" não está conectado. Conecte-o e tente de novo.", Text, MessageBoxButtons.OK, MessageBoxIcon.Information);
                return false;
            }
            _motor = new MotorSync(p, baseDest, null);
            return true;
        }

        async void Buscar()
        {
            if (!PrepararMotor()) return;
            var termo = _busca.Text.Trim();
            var lixeira = _lixeira.Checked;
            var mapa = _motor.Mapa;
            _info.Text = "Procurando…";
            _arquivos.Items.Clear(); _versoes.Items.Clear();
            var achados = await Task.Run(() => Procurar(mapa, termo, lixeira, 3000));
            _arquivos.BeginUpdate();
            foreach (var a in achados)
            {
                var fi = new FileInfo(a.Caminho);
                var it = new ListViewItem(new[]
                {
                    Path.GetFileName(a.Rel), Path.GetDirectoryName(a.Rel),
                    a.DiaLixeira.HasValue ? $"Apagado em {a.DiaLixeira:dd/MM/yyyy}" : "No backup",
                    Discos.FormatarTamanho(fi.Length), fi.LastWriteTime.ToString("dd/MM/yyyy HH:mm")
                }) { Tag = a };
                if (a.DiaLixeira.HasValue) it.ForeColor = Visual.Amarelo;
                _arquivos.Items.Add(it);
            }
            _arquivos.EndUpdate();
            _info.Text = achados.Count == 0 ? "Nada encontrado." : achados.Count >= 3000 ? "Mostrando os primeiros 3000 resultados — refine a busca." : $"{achados.Count} arquivo(s) encontrado(s).";
        }

        static List<Achado> Procurar(Mapeador mapa, string termo, bool lixeira, int limite)
        {
            var res = new List<Achado>();
            bool Combina(string nome) => termo.Length == 0 || nome.IndexOf(termo, StringComparison.OrdinalIgnoreCase) >= 0;

            if (Directory.Exists(mapa.RaizAtual))
                foreach (var f in Arquivos(mapa.RaizAtual))
                {
                    if (f.EndsWith(MotorSync.SufixoTemp)) continue;
                    if (Combina(Path.GetFileName(f))) res.Add(new Achado { Rel = f.Substring(mapa.RaizAtual.Length + 1), Caminho = f });
                    if (res.Count >= limite) return res;
                }
            if (lixeira && Directory.Exists(mapa.RaizLixeira))
                foreach (var dia in Directory.GetDirectories(mapa.RaizLixeira).OrderByDescending(d => d))
                {
                    if (!DateTime.TryParseExact(Path.GetFileName(dia), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var d)) continue;
                    foreach (var f in Arquivos(dia))
                    {
                        if (Combina(Path.GetFileName(f))) res.Add(new Achado { Rel = f.Substring(dia.Length + 1), Caminho = f, DiaLixeira = d });
                        if (res.Count >= limite) return res;
                    }
                }
            return res;
        }

        static IEnumerable<string> Arquivos(string raiz)
        {
            var pilha = new Stack<string>(); pilha.Push(raiz);
            while (pilha.Count > 0)
            {
                var d = pilha.Pop(); string[] fs, ds;
                try { fs = Directory.GetFiles(d); ds = Directory.GetDirectories(d); } catch { continue; }
                foreach (var f in fs.OrderBy(x => x)) yield return f;
                foreach (var s in ds.OrderByDescending(x => x)) pilha.Push(s);
            }
        }

        Achado ArquivoEscolhido => _arquivos.SelectedItems.Count == 0 ? null : _arquivos.SelectedItems[0].Tag as Achado;
        MotorSync.Versao VersaoEscolhida => _versoes.SelectedItems.Count == 0 ? null : _versoes.SelectedItems[0].Tag as MotorSync.Versao;

        void MostrarVersoes()
        {
            _versoes.Items.Clear();
            var a = ArquivoEscolhido;
            if (a == null || _motor == null) { AtualizarBotoes(); return; }
            var lista = a.DiaLixeira.HasValue
                ? new List<MotorSync.Versao> { new MotorSync.Versao { Caminho = a.Caminho, Quando = a.DiaLixeira.Value, Tamanho = new FileInfo(a.Caminho).Length, EhAtual = true } }
                : _motor.ListarVersoes(a.Rel);
            if (a.DiaLixeira.HasValue)   // versões anteriores de um apagado continuam em Versões\
                lista.AddRange(_motor.ListarVersoes(a.Rel).Where(v => !v.EhAtual));
            foreach (var v in lista)
            {
                var it = new ListViewItem(new[]
                {
                    v.EhAtual ? (a.DiaLixeira.HasValue ? "Última (apagada)" : "Atual") : "Anterior",
                    v.SalvoEm.ToString("dd/MM/yyyy HH:mm:ss"),
                    v.EhAtual ? "—" : v.Quando.ToString("dd/MM/yyyy HH:mm"),
                    Discos.FormatarTamanho(v.Tamanho)
                }) { Tag = v };
                if (v.EhAtual) it.Font = Visual.FonteNegrito;
                _versoes.Items.Add(it);
            }
            if (_versoes.Items.Count > 0) _versoes.Items[0].Selected = true;
            AtualizarBotoes();
        }

        void AtualizarBotoes()
        {
            bool v = VersaoEscolhida != null;
            _restaurar.Enabled = _salvarComo.Enabled = _abrirPasta.Enabled = v;
        }

        void RestaurarOriginal()
        {
            var a = ArquivoEscolhido; var v = VersaoEscolhida;
            if (a == null || v == null) return;
            var destino = _motor.Mapa.NaOrigem(a.Rel);
            if (File.Exists(destino) &&
                MessageBox.Show(this, $"Substituir o arquivo atual no computador por esta versão de {v.SalvoEm:dd/MM/yyyy HH:mm}?\n\n{Mapeador.Curto(destino)}\n\nA versão que está hoje no computador continua guardada no histórico do backup.",
                    "Restaurar", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(destino));
                File.Copy(v.Caminho, destino, true);
                File.SetAttributes(destino, File.GetAttributes(destino) & ~FileAttributes.ReadOnly);
                File.SetLastWriteTime(destino, DateTime.Now);
                _app.Log.Info(PerfilEscolhido.Nome, $"Restaurado: {a.Rel} (versão de {v.SalvoEm:dd/MM/yyyy HH:mm})");
                MessageBox.Show(this, "Arquivo restaurado em:\n" + Mapeador.Curto(destino), "Restaurar", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "Não foi possível restaurar: " + ex.Message + "\n\nSe o arquivo estiver aberto (ex.: no Word), feche-o e tente de novo.", "Restaurar", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }

        void SalvarComo()
        {
            var a = ArquivoEscolhido; var v = VersaoEscolhida;
            if (a == null || v == null) return;
            var nome = Path.GetFileNameWithoutExtension(a.Rel) + (v.EhAtual ? "" : $" (versão {v.SalvoEm:yyyy-MM-dd HH-mm})") + Path.GetExtension(a.Rel);
            using (var d = new SaveFileDialog { FileName = nome, Filter = "Todos os arquivos|*.*" })
            {
                if (d.ShowDialog(this) != DialogResult.OK) return;
                try { File.Copy(v.Caminho, d.FileName, true); File.SetAttributes(d.FileName, FileAttributes.Normal); }
                catch (Exception ex) { MessageBox.Show(this, "Não foi possível salvar: " + ex.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning); }
            }
        }

        void Abrir()
        {
            var v = VersaoEscolhida; if (v == null) return;
            // Abre uma cópia temporária para não arriscar alterar o arquivo do backup.
            var tmp = Path.Combine(Path.GetTempPath(), "Guardiao", Guid.NewGuid().ToString("N").Substring(0, 8), Path.GetFileName(ArquivoEscolhido.Rel));
            Directory.CreateDirectory(Path.GetDirectoryName(tmp));
            File.Copy(v.Caminho, tmp, true);
            File.SetAttributes(tmp, FileAttributes.ReadOnly);
            try { Process.Start(tmp); } catch (Exception ex) { MessageBox.Show(this, ex.Message, Text); }
        }

        void MostrarNoBackup()
        {
            var v = VersaoEscolhida; if (v == null) return;
            Process.Start("explorer.exe", $"/select,\"{Mapeador.Curto(v.Caminho)}\"");
        }
    }
}
