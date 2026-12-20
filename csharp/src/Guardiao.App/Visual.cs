using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
using Guardiao.Core;

namespace Guardiao.App
{
    /// <summary>Cores, fontes, ícones e botões padronizados.</summary>
    static class Visual
    {
        public static readonly Color Fundo = Color.FromArgb(247, 248, 250);
        public static readonly Color Cartao = Color.White;
        public static readonly Color Texto = Color.FromArgb(32, 33, 36);
        public static readonly Color TextoSuave = Color.FromArgb(95, 99, 104);
        public static readonly Color Destaque = Color.FromArgb(26, 115, 232);
        public static readonly Color Verde = Color.FromArgb(30, 142, 62);
        public static readonly Color Azul = Color.FromArgb(26, 115, 232);
        public static readonly Color Amarelo = Color.FromArgb(227, 116, 0);
        public static readonly Color Vermelho = Color.FromArgb(217, 48, 37);
        public static readonly Color Cinza = Color.FromArgb(128, 134, 139);

        public static readonly Font Fonte = new Font("Segoe UI", 9.75f);
        public static readonly Font FonteNegrito = new Font("Segoe UI Semibold", 9.75f);
        public static readonly Font Titulo = new Font("Segoe UI Semibold", 16f);
        public static readonly Font Subtitulo = new Font("Segoe UI Semibold", 12f);

        public static Color CorDe(EstadoPerfil e)
        {
            switch (e)
            {
                case EstadoPerfil.EmDia: return Verde;
                case EstadoPerfil.Copiando: return Azul;
                case EstadoPerfil.DiscoAusente:
                case EstadoPerfil.Pausado: return Amarelo;
                case EstadoPerfil.Erro:
                case EstadoPerfil.OrigemAusente: return Vermelho;
                default: return Cinza;
            }
        }

        static readonly Dictionary<EstadoPerfil, Icon> _icones = new Dictionary<EstadoPerfil, Icon>();
        public static Icon IconeDe(EstadoPerfil e)
        {
            if (!_icones.TryGetValue(e, out var ic))
            {
                using (var bmp = DesenharEscudo(32, CorDe(e), e))
                    ic = Icon.FromHandle(bmp.GetHicon());
                _icones[e] = ic;
            }
            return ic;
        }

        public static Icon IconeApp => IconeDe(EstadoPerfil.EmDia);

        public static Bitmap DesenharEscudo(int t, Color cor, EstadoPerfil e)
        {
            var bmp = new Bitmap(t, t);
            using (var g = Graphics.FromImage(bmp))
            using (var p = new GraphicsPath())
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                float s = t / 32f;
                p.AddLine(16 * s, 1 * s, 29 * s, 5.5f * s);
                p.AddLine(29 * s, 5.5f * s, 29 * s, 14 * s);
                p.AddBezier(29 * s, 14 * s, 29 * s, 22 * s, 23 * s, 27.5f * s, 16 * s, 31 * s);
                p.AddBezier(16 * s, 31 * s, 9 * s, 27.5f * s, 3 * s, 22 * s, 3 * s, 14 * s);
                p.AddLine(3 * s, 14 * s, 3 * s, 5.5f * s);
                p.CloseFigure();
                using (var b = new SolidBrush(cor)) g.FillPath(b, p);
                using (var caneta = new Pen(Color.White, 3.2f * s) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
                {
                    switch (e)
                    {
                        case EstadoPerfil.EmDia:
                        case EstadoPerfil.Parado:
                            g.DrawLines(caneta, new[] { new PointF(9.5f * s, 16 * s), new PointF(14 * s, 20.5f * s), new PointF(22.5f * s, 11 * s) });
                            break;
                        case EstadoPerfil.Copiando:
                            g.DrawArc(caneta, 9 * s, 8.5f * s, 14 * s, 14 * s, 200, 250);
                            g.DrawLines(caneta, new[] { new PointF(9 * s, 9.5f * s), new PointF(9.5f * s, 14 * s), new PointF(14 * s, 13 * s) });
                            break;
                        case EstadoPerfil.Pausado:
                            g.DrawLine(caneta, 12.5f * s, 10 * s, 12.5f * s, 21 * s);
                            g.DrawLine(caneta, 19.5f * s, 10 * s, 19.5f * s, 21 * s);
                            break;
                        default:
                            g.DrawLine(caneta, 16 * s, 8.5f * s, 16 * s, 17.5f * s);
                            using (var b = new SolidBrush(Color.White)) g.FillEllipse(b, 14.2f * s, 20.5f * s, 3.6f * s, 3.6f * s);
                            break;
                    }
                }
            }
            return bmp;
        }

        public static Button Botao(string texto, bool principal = false, EventHandler clique = null)
        {
            var b = new Button
            {
                Text = texto, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Font = principal ? FonteNegrito : Fonte,
                Padding = new Padding(10, 4, 10, 4), Margin = new Padding(0, 0, 8, 0), FlatStyle = FlatStyle.Flat,
                BackColor = principal ? Destaque : Color.White, ForeColor = principal ? Color.White : Texto, Cursor = Cursors.Hand,
                UseVisualStyleBackColor = false
            };
            b.FlatAppearance.BorderColor = principal ? Destaque : Color.FromArgb(218, 220, 224);
            b.FlatAppearance.MouseOverBackColor = principal ? Color.FromArgb(23, 78, 166) : Color.FromArgb(241, 243, 244);
            if (clique != null) b.Click += clique;
            return b;
        }

        public static Label Rotulo(string texto, Font fonte = null, Color? cor = null) =>
            new Label { Text = texto, AutoSize = true, Font = fonte ?? Fonte, ForeColor = cor ?? Texto, Margin = new Padding(0, 8, 0, 4) };

        public static ListView Lista()
        {
            var lv = new ListView
            {
                View = View.Details, FullRowSelect = true, HideSelection = false, MultiSelect = false,
                BorderStyle = BorderStyle.FixedSingle, Font = Fonte, HeaderStyle = ColumnHeaderStyle.Nonclickable
            };
            typeof(Control).GetProperty("DoubleBuffered", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance)?.SetValue(lv, true);
            return lv;
        }

        public static string QuandoTexto(DateTime? d)
        {
            if (d == null) return "—";
            var dif = DateTime.Now - d.Value;
            if (dif.TotalMinutes < 1) return "agora";
            if (dif.TotalMinutes < 60) return $"há {(int)dif.TotalMinutes} min";
            if (d.Value.Date == DateTime.Today) return $"hoje {d:HH:mm}";
            return d.Value.ToString("dd/MM HH:mm");
        }
    }
}
