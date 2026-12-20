using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;
using Guardiao.Core;

namespace Guardiao.App
{
    /// <summary>Assistente de 4 passos para criar ou editar um backup.</summary>
    class FormAssistente : Form
    {
        public Perfil Resultado { get; private set; }

        readonly Perfil _p;
        readonly bool _editando;
        readonly Panel[] _passos;
        readonly Label _tituloPasso, _subtituloPasso;
        readonly Button _voltar, _avancar;
        int _atual;

        // passo 1
        TextBox _nome, _origem;
        // passo 2
        RadioButton _todos, _alguns;
        CheckedListBox _grupos;
        TextBox _extras, _exclusoes;
        // passo 3
        ListView _discos;
        TextBox _pastaDestino;
        Label _avisoDisco;
        // passo 4
        NumericUpDown _maxVersoes, _diasVersoes, _diasLixeira;
        CheckBox _ignorarNuvem;
        Label _resumo;

        static readonly string[] Titulos =
        {
            "O que você quer proteger?",
            "Quais tipos de arquivo?",
            "Para qual disco?",
            "Versões e lixeira"
        };
        static readonly string[] Subtitulos =
        {
            "Escolha a pasta (ou o disco inteiro) que será copiada automaticamente.",
            "Copie tudo ou só os tipos que importam para você.",
            "Pode ser um HD externo, pendrive ou outro disco interno.",
            "Quanto histórico guardar no disco de backup."
        };

        public FormAssistente(Perfil existente)
        {
            _editando = existente != null;
            _p = existente?.Clonar() ?? new Perfil();

            Text = _editando ? "Editar backup" : "Novo backup";
            Icon = Visual.IconeApp;
            Font = Visual.Fonte;
            BackColor = Visual.Cartao;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = MinimizeBox = false;
            StartPosition = FormStartPosition.CenterParent;
            AutoScaleMode = AutoScaleMode.Font;
            ClientSize = new Size(720, 560);

            var cab = new Panel { Dock = DockStyle.Top, Height = 84, BackColor = Visual.Fundo, Padding = new Padding(24, 14, 24, 8) };
            _tituloPasso = new Label { AutoSize = true, Font = Visual.Subtitulo, Location = new Point(24, 16) };
            _subtituloPasso = new Label { AutoSize = true, ForeColor = Visual.TextoSuave, Location = new Point(25, 48) };
            cab.Controls.AddRange(new Control[] { _tituloPasso, _subtituloPasso });

            var rodape = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 58, FlowDirection = FlowDirection.RightToLeft, Padding = new Padding(16, 12, 16, 12), BackColor = Visual.Fundo };
            _avancar = Visual.Botao("Avançar  →", true, (s, e) => Avancar());
            _voltar = Visual.Botao("←  Voltar", false, (s, e) => Ir(_atual - 1));
            var cancelar = Visual.Botao("Cancelar", false, (s, e) => { DialogResult = DialogResult.Cancel; Close(); });
            rodape.Controls.AddRange(new Control[] { _avancar, _voltar, cancelar });

            _passos = new[] { Passo1(), Passo2(), Passo3(), Passo4() };
            var corpo = new Panel { Dock = DockStyle.Fill, Padding = new Padding(24, 12, 24, 8) };
            foreach (var p in _passos) { p.Dock = DockStyle.Fill; p.Visible = false; corpo.Controls.Add(p); }

            Controls.Add(corpo);
            Controls.Add(rodape);
            Controls.Add(cab);
            AcceptButton = null;
            Ir(0);
        }

        static TableLayoutPanel NovaGrade()
        {
            var t = new TableLayoutPanel { ColumnCount = 1, AutoScroll = true };
            t.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            return t;
        }

        // ------------------------------------------------------------------ passo 1: origem
        Panel Passo1()
        {
            var t = NovaGrade();
            t.Controls.Add(Visual.Rotulo("Nome do backup", Visual.FonteNegrito));
            _nome = new TextBox { Text = _p.Nome, Width = 360 };
            t.Controls.Add(_nome);

            t.Controls.Add(Visual.Rotulo("Pasta de origem", Visual.FonteNegrito));
            var linha = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0) };
            _origem = new TextBox { Text = _p.Origem, Width = 480, Margin = new Padding(0, 4, 8, 0) };
            linha.Controls.Add(_origem);
            linha.Controls.Add(Visual.Botao("Escolher pasta…", false, (s, e) =>
            {
                using (var d = new FolderBrowserDialog { Description = "Escolha a pasta que será protegida", SelectedPath = _origem.Text })
                    if (d.ShowDialog(this) == DialogResult.OK) DefinirOrigem(d.SelectedPath, null);
            }));
            t.Controls.Add(linha);

            t.Controls.Add(Visual.Rotulo("Atalhos encontrados neste computador:", null, Visual.TextoSuave));
            var atalhos = new FlowLayoutPanel { AutoSize = true, MaximumSize = new Size(660, 0), Margin = new Padding(0) };
            foreach (var (nome, caminho) in PastasConhecidas())
            {
                var b = Visual.Botao(nome); b.Margin = new Padding(0, 0, 8, 8);
                b.Click += (s, e) => DefinirOrigem(caminho, nome);
                atalhos.Controls.Add(b);
            }
            t.Controls.Add(atalhos);
            t.Controls.Add(Visual.Rotulo("Dica: escolher um disco inteiro (ex.: C:) ignora automaticamente as pastas do Windows e dos programas.", null, Visual.TextoSuave));
            return t;
        }

        static IEnumerable<(string, string)> PastasConhecidas()
        {
            var perfil = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            var candidatos = new List<(string, string)>
            {
                ("Dropbox", Path.Combine(perfil, "Dropbox")),
                ("OneDrive", Environment.GetEnvironmentVariable("OneDrive") ?? Path.Combine(perfil, "OneDrive")),
                ("Google Drive", Path.Combine(perfil, "Google Drive")),
                ("Documentos", Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments)),
                ("Área de Trabalho", Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory)),
                ("Imagens", Environment.GetFolderPath(Environment.SpecialFolder.MyPictures)),
                ("Downloads", Path.Combine(perfil, "Downloads")),
                ("Minha pasta de usuário", perfil),
            };
            foreach (var (n, c) in candidatos)
                if (!string.IsNullOrEmpty(c) && Directory.Exists(c)) yield return (n, c);
            foreach (var d in DriveInfo.GetDrives().Where(d => d.DriveType == DriveType.Fixed))
                yield return ($"Disco inteiro {d.Name.TrimEnd('\\')}", d.Name);
        }

        void DefinirOrigem(string caminho, string nomeSugerido)
        {
            _origem.Text = caminho;
            if (string.IsNullOrWhiteSpace(_nome.Text))
                _nome.Text = nomeSugerido ?? (Path.GetFileName(caminho.TrimEnd('\\')) is string n && n.Length > 0 ? n : "Disco " + caminho.TrimEnd('\\'));
        }

        // ------------------------------------------------------------------ passo 2: tipos
        Panel Passo2()
        {
            var t = NovaGrade();
            _todos = new RadioButton { Text = "Todos os arquivos", AutoSize = true, Font = Visual.FonteNegrito, Checked = _p.Extensoes.Count == 0 };
            _alguns = new RadioButton { Text = "Somente estes tipos:", AutoSize = true, Font = Visual.FonteNegrito, Checked = _p.Extensoes.Count > 0, Margin = new Padding(0, 6, 0, 0) };
            t.Controls.Add(_todos);
            t.Controls.Add(_alguns);

            _grupos = new CheckedListBox { Width = 650, Height = 190, CheckOnClick = true, BorderStyle = BorderStyle.FixedSingle, Margin = new Padding(20, 4, 0, 0) };
            var marcadas = new HashSet<string>(_p.Extensoes, StringComparer.OrdinalIgnoreCase);
            foreach (var g in GruposArquivo.Todos)
            {
                int i = _grupos.Items.Add($"{g.Nome}   —   {string.Join(" ", g.Extensoes)}");
                if (g.Extensoes.Any(marcadas.Contains)) _grupos.SetItemChecked(i, true);
            }
            if (!_editando) _grupos.SetItemChecked(0, true);
            t.Controls.Add(_grupos);

            var conhecidas = new HashSet<string>(GruposArquivo.Todos.SelectMany(g => g.Extensoes), StringComparer.OrdinalIgnoreCase);
            t.Controls.Add(Visual.Rotulo("Outras extensões (separadas por vírgula), ex.: dwg, xml, sql"));
            _extras = new TextBox { Width = 650, Margin = new Padding(20, 0, 0, 0), Text = string.Join(", ", _p.Extensoes.Where(e => !conhecidas.Contains(e)).Select(e => e.TrimStart('.'))) };
            t.Controls.Add(_extras);

            t.Controls.Add(Visual.Rotulo(@"Ignorar (separados por vírgula; aceita *), ex.: node_modules, *.bak, C:\Users\ana\Dropbox"));
            _exclusoes = new TextBox { Width = 670, Text = string.Join(", ", _p.Exclusoes) };
            t.Controls.Add(_exclusoes);

            EventHandler alternar = (s, e) => _grupos.Enabled = _extras.Enabled = _alguns.Checked;
            _todos.CheckedChanged += alternar; _alguns.CheckedChanged += alternar; alternar(null, null);
            _grupos.ItemCheck += (s, e) => { if (!_alguns.Checked) _alguns.Checked = true; };
            return t;
        }

        List<string> ExtensoesEscolhidas()
        {
            if (_todos.Checked) return new List<string>();
            var lista = new List<string>();
            for (int i = 0; i < _grupos.Items.Count; i++)
                if (_grupos.GetItemChecked(i)) lista.AddRange(GruposArquivo.Todos[i].Extensoes);
            lista.AddRange(Separar(_extras.Text).Select(Filtro.NormalizarExtensao).Where(e => e != null));
            return lista.Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        }

        static IEnumerable<string> Separar(string s) =>
            (s ?? "").Split(new[] { ',', ';' }, StringSplitOptions.RemoveEmptyEntries).Select(x => x.Trim()).Where(x => x.Length > 0);

        // ------------------------------------------------------------------ passo 3: destino
        Panel Passo3()
        {
            var t = NovaGrade();
            _discos = Visual.Lista();
            _discos.Size = new Size(670, 210);
            _discos.Columns.Add("Disco", 70);
            _discos.Columns.Add("Nome", 200);
            _discos.Columns.Add("Tipo", 160);
            _discos.Columns.Add("Livre", 100);
            _discos.Columns.Add("Tamanho", 100);
            _discos.SelectedIndexChanged += (s, e) => AvaliarDisco();
            t.Controls.Add(_discos);

            var linha = new FlowLayoutPanel { AutoSize = true, Margin = new Padding(0, 8, 0, 0) };
            linha.Controls.Add(Visual.Botao("Atualizar lista", false, (s, e) => CarregarDiscos()));
            linha.Controls.Add(Visual.Rotulo("Conectou um HD agora? Clique em atualizar.", null, Visual.TextoSuave));
            t.Controls.Add(linha);

            _avisoDisco = Visual.Rotulo("", Visual.FonteNegrito, Visual.Amarelo);
            _avisoDisco.MaximumSize = new Size(660, 0);
            t.Controls.Add(_avisoDisco);

            t.Controls.Add(Visual.Rotulo("Pasta dentro do disco de destino", Visual.FonteNegrito));
            _pastaDestino = new TextBox { Width = 420, Text = _p.DestinoPasta };
            t.Controls.Add(_pastaDestino);
            t.Controls.Add(Visual.Rotulo("O disco é reconhecido pela identidade dele: se a letra mudar (E:, F:…), o backup continua funcionando.", null, Visual.TextoSuave));
            return t;
        }

        async void CarregarDiscos()
        {
            _discos.Items.Clear();
            _discos.Items.Add(new ListViewItem(new[] { "", "Procurando discos…" }));
            var lista = await Task.Run(() => Discos.Listar());
            _discos.Items.Clear();
            foreach (var d in lista)
            {
                var it = new ListViewItem(new[] { d.Letra.TrimEnd('\\'), string.IsNullOrEmpty(d.Rotulo) ? "(sem nome)" : d.Rotulo, d.TipoTexto,
                                                  Discos.FormatarTamanho(d.Livre), Discos.FormatarTamanho(d.Total) }) { Tag = d };
                _discos.Items.Add(it);
                if ((!string.IsNullOrEmpty(_p.DestinoVolumeId) && d.VolumeId == _p.DestinoVolumeId) ||
                    (string.IsNullOrEmpty(_p.DestinoVolumeId) && _discos.SelectedItems.Count == 0 && !MesmoDiscoDaOrigem(d) && d.Tipo != DriveType.Network))
                    it.Selected = true;
            }
            if (lista.Count == 0) _discos.Items.Add(new ListViewItem(new[] { "", "Nenhum disco encontrado" }));
            AvaliarDisco();
        }

        InfoDisco DiscoEscolhido => _discos.SelectedItems.Count == 0 ? null : _discos.SelectedItems[0].Tag as InfoDisco;

        bool MesmoDiscoDaOrigem(InfoDisco d) =>
            string.Equals(Path.GetPathRoot(_origem.Text ?? ""), d.Letra, StringComparison.OrdinalIgnoreCase);

        void AvaliarDisco()
        {
            var d = DiscoEscolhido;
            _avisoDisco.Text = d == null ? "" :
                MesmoDiscoDaOrigem(d) ? "⚠ Este é o mesmo disco da origem. Protege contra arquivos apagados por engano, mas NÃO contra defeito ou perda do disco. Prefira outro disco." :
                d.Tipo == DriveType.Network ? "Destino de rede: funciona, mas a identidade do disco não é verificada — mantenha a mesma letra." : "";
        }

        // ------------------------------------------------------------------ passo 4: versões
        Panel Passo4()
        {
            var t = NovaGrade();
            t.Controls.Add(Linha("Guardar até", _maxVersoes = Numero(_p.MaxVersoes, 0, 1000), "versões anteriores de cada arquivo (0 = só a mais recente)"));
            t.Controls.Add(Linha("Por até", _diasVersoes = Numero(_p.DiasVersoes, 1, 3650), "dias"));
            t.Controls.Add(Linha("Manter apagados na lixeira por", _diasLixeira = Numero(_p.DiasLixeira, 1, 3650), "dias"));
            _ignorarNuvem = new CheckBox
            {
                Text = "Ignorar arquivos que estão só na nuvem (Dropbox/OneDrive \"somente online\") — não baixa nada",
                AutoSize = true, Checked = _p.IgnorarSomenteNuvem, Margin = new Padding(0, 14, 0, 0)
            };
            t.Controls.Add(_ignorarNuvem);
            t.Controls.Add(Visual.Rotulo("Desmarcado (padrão): esses arquivos são baixados para que o backup fique completo.", null, Visual.TextoSuave));
            t.Controls.Add(Visual.Rotulo("Resumo", Visual.Subtitulo));
            _resumo = new Label { AutoSize = true, MaximumSize = new Size(660, 0), ForeColor = Visual.Texto };
            t.Controls.Add(_resumo);
            return t;
        }

        static NumericUpDown Numero(int v, int min, int max) =>
            new NumericUpDown { Minimum = min, Maximum = max, Value = Math.Max(min, Math.Min(max, v)), Width = 80, Margin = new Padding(6, 0, 6, 0) };

        static Control Linha(string antes, Control meio, string depois)
        {
            var f = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0, 10, 0, 0) };
            f.Controls.Add(new Label { Text = antes, AutoSize = true, Margin = new Padding(0, 4, 0, 0) });
            f.Controls.Add(meio);
            f.Controls.Add(new Label { Text = depois, AutoSize = true, Margin = new Padding(0, 4, 0, 0) });
            return f;
        }

        // ------------------------------------------------------------------ navegação
        void Ir(int passo)
        {
            if (passo < 0 || passo >= _passos.Length) return;
            _atual = passo;
            for (int i = 0; i < _passos.Length; i++) _passos[i].Visible = i == passo;
            _tituloPasso.Text = $"Passo {passo + 1} de {_passos.Length} — {Titulos[passo]}";
            _subtituloPasso.Text = Subtitulos[passo];
            _voltar.Visible = passo > 0;
            _avancar.Text = passo == _passos.Length - 1 ? (_editando ? "Salvar" : "Concluir e começar") : "Avançar  →";
            if (passo == 2)
            {
                if (string.IsNullOrWhiteSpace(_pastaDestino.Text)) _pastaDestino.Text = Path.Combine("Guardião", NomeSeguro(_nome.Text));
                if (_discos.Items.Count == 0 || _discos.Items[0].Tag == null) CarregarDiscos(); else AvaliarDisco();
            }
            if (passo == 3) MontarResumo();
        }

        static string NomeSeguro(string s)
        {
            foreach (var c in Path.GetInvalidFileNameChars()) s = s.Replace(c, '_');
            return s.Trim().Length == 0 ? "Backup" : s.Trim();
        }

        void Avancar()
        {
            if (!Validar(_atual)) return;
            if (_atual < _passos.Length - 1) { Ir(_atual + 1); return; }
            Concluir();
        }

        bool Validar(int passo)
        {
            string erro = null;
            if (passo == 0)
            {
                if (string.IsNullOrWhiteSpace(_nome.Text)) erro = "Dê um nome ao backup (ex.: \"Documentos\").";
                else if (!Directory.Exists(_origem.Text)) erro = "Escolha uma pasta de origem que exista.";
            }
            else if (passo == 1 && _alguns.Checked && ExtensoesEscolhidas().Count == 0)
                erro = "Marque pelo menos um tipo de arquivo, ou escolha \"Todos os arquivos\".";
            else if (passo == 2)
            {
                var d = DiscoEscolhido;
                if (d == null) erro = "Escolha o disco de destino.";
                else if (string.IsNullOrWhiteSpace(_pastaDestino.Text)) erro = "Informe a pasta dentro do disco de destino.";
                else
                {
                    var baseDest = Path.GetFullPath(Path.Combine(d.Letra, _pastaDestino.Text.Trim().TrimStart('\\')));
                    var orig = Path.GetFullPath(_origem.Text).TrimEnd('\\') + "\\";
                    if ((baseDest.TrimEnd('\\') + "\\").StartsWith(orig, StringComparison.OrdinalIgnoreCase))
                        erro = "O destino não pode ficar dentro da pasta de origem (o backup copiaria a si mesmo).";
                }
            }
            if (erro != null) { MessageBox.Show(this, erro, Text, MessageBoxButtons.OK, MessageBoxIcon.Information); return false; }
            return true;
        }

        void Preencher()
        {
            _p.Nome = _nome.Text.Trim();
            _p.Origem = _origem.Text.Trim();
            _p.Extensoes = ExtensoesEscolhidas();
            _p.Exclusoes = Separar(_exclusoes.Text).ToList();
            var d = DiscoEscolhido;
            if (d != null)
            {
                _p.DestinoVolumeId = d.Tipo == DriveType.Network ? "" : d.VolumeId;
                _p.DestinoRotulo = d.Rotulo;
                _p.DestinoUltimaLetra = d.Letra;
            }
            _p.DestinoPasta = (_pastaDestino.Text ?? "").Trim().TrimStart('\\');
            _p.MaxVersoes = (int)_maxVersoes.Value;
            _p.DiasVersoes = (int)_diasVersoes.Value;
            _p.DiasLixeira = (int)_diasLixeira.Value;
            _p.IgnorarSomenteNuvem = _ignorarNuvem.Checked;
        }

        void MontarResumo()
        {
            Preencher();
            var tipos = _p.Extensoes.Count == 0 ? "todos os arquivos" : $"{_p.Extensoes.Count} tipos ({string.Join(" ", _p.Extensoes.Take(8))}{(_p.Extensoes.Count > 8 ? " …" : "")})";
            _resumo.Text =
                $"• Protege: {_p.Origem}\n" +
                $"• Tipos: {tipos}\n" +
                $"• Destino: {(_p.DestinoUltimaLetra ?? "").TrimEnd('\\')} {_p.DestinoRotulo}  →  {_p.DestinoPasta}\n" +
                "• Cópia na hora a cada alteração; renomear, mover e apagar são acompanhados.\n" +
                "• Apagados vão para a lixeira do backup; versões anteriores ficam guardadas.";
        }

        void Concluir()
        {
            Preencher();
            Resultado = _p;
            DialogResult = DialogResult.OK;
            Close();
        }
    }
}
