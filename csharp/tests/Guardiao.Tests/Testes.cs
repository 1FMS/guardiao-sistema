using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using Guardiao.Core;
using Xunit;

namespace Guardiao.Tests
{
    /// <summary>Cria uma origem e um destino temporários para cada teste.</summary>
    public sealed class Ambiente : IDisposable
    {
        public string Raiz { get; } = Path.Combine(Path.GetTempPath(), "guardiao-teste-" + Guid.NewGuid().ToString("N"));
        public string Origem => Path.Combine(Raiz, "origem");
        public string Destino => Path.Combine(Raiz, "destino");
        public Perfil Perfil { get; }
        public MotorSync Motor { get; private set; }

        public Ambiente(params string[] extensoes)
        {
            Directory.CreateDirectory(Origem);
            Directory.CreateDirectory(Destino);
            Perfil = new Perfil { Nome = "Teste", Origem = Origem, Extensoes = extensoes.ToList(), MaxVersoes = 3, DiasVersoes = 30, DiasLixeira = 30 };
            Recriar();
        }

        public void Recriar() => Motor = new MotorSync(Perfil, Destino, null) { MargemEspaco = 0 };

        public string Criar(string rel, string conteudo, DateTime? quando = null)
        {
            var c = Path.Combine(Origem, rel);
            Directory.CreateDirectory(Path.GetDirectoryName(c));
            File.WriteAllText(c, conteudo);
            File.SetLastWriteTime(c, quando ?? DateTime.Now.AddMinutes(-1));
            return c;
        }

        public string Atual(string rel) => Path.Combine(Destino, "Atual", rel);
        public string LerAtual(string rel) => File.ReadAllText(Atual(rel));
        public IEnumerable<string> Lixeira() =>
            Directory.Exists(Path.Combine(Destino, "Lixeira"))
                ? Directory.GetFiles(Path.Combine(Destino, "Lixeira"), "*", SearchOption.AllDirectories) : new string[0];

        public void Dispose()
        {
            try
            {
                var raiz = Mapeador.Longo(Raiz);
                foreach (var f in Directory.GetFiles(raiz, "*", SearchOption.AllDirectories)) File.SetAttributes(f, FileAttributes.Normal);
                Directory.Delete(raiz, true);
            }
            catch { }
        }
    }

    public class FiltroTestes
    {
        [Fact]
        public void Inclui_so_extensoes_escolhidas()
        {
            var f = new Filtro(new Perfil { Origem = @"C:\x", Extensoes = { "docx", ".PDF" } });
            Assert.True(f.IncluirArquivo(@"a\b\contrato.docx"));
            Assert.True(f.IncluirArquivo(@"nota.pdf"));
            Assert.False(f.IncluirArquivo(@"foto.jpg"));
        }

        [Fact]
        public void Lista_vazia_inclui_tudo_menos_temporarios()
        {
            var f = new Filtro(new Perfil { Origem = @"C:\x" });
            Assert.True(f.IncluirArquivo("foto.jpg"));
            Assert.False(f.IncluirArquivo("~$contrato.docx"));
            Assert.False(f.IncluirArquivo("~WRL0001.tmp"));
            Assert.False(f.IncluirArquivo("desktop.ini"));
            Assert.False(f.IncluirArquivo(@".dropbox.cache\x.jpg"));
            Assert.False(f.IncluirArquivo("a.docx" + MotorSync.SufixoTemp));
        }

        [Fact]
        public void Disco_inteiro_ignora_pastas_de_sistema()
        {
            var f = new Filtro(new Perfil { Origem = @"C:\", Extensoes = { ".pdf" } });
            Assert.False(f.IncluirArquivo(@"Windows\manual.pdf"));
            Assert.False(f.IncluirArquivo(@"Program Files\App\leia.pdf"));
            Assert.False(f.IncluirArquivo(@"Users\ana\AppData\Local\x.pdf"));
            Assert.True(f.IncluirArquivo(@"Users\ana\Documents\x.pdf"));
        }

        [Fact]
        public void Exclusao_por_caminho_completo_so_afeta_aquela_pasta()
        {
            var f = new Filtro(new Perfil { Origem = @"C:\", Extensoes = { ".docx" }, Exclusoes = { @"C:\Users\ana\Dropbox\" } });
            Assert.False(f.IncluirArquivo(@"Users\ana\Dropbox\contrato.docx"));
            Assert.False(f.IncluirCaminhoPasta(@"Users\ana\Dropbox\sub"));
            Assert.True(f.IncluirArquivo(@"Users\ana\Documents\Dropbox\contrato.docx"));   // outra pasta com o mesmo nome
            Assert.True(f.IncluirArquivo(@"Users\ana\DropboxVelho\contrato.docx"));
        }

        [Fact]
        public void Importa_json_gerado_pelo_script_de_migracao()
        {
            var json = "{\"IniciarComWindows\": true, \"IntervaloVarreduraMinutos\": 30, \"Perfis\": [ { \"Ativo\": true, \"DestinoPasta\": \"Guardião\\\\Documentos do PC\"," +
                       " \"DestinoRotulo\": \"Seagate\", \"DestinoUltimaLetra\": \"D:\\\\\", \"DestinoVolumeId\": \"\\\\\\\\?\\\\Volume{b4ed}\\\\\", \"DiasLixeira\": 90, \"DiasVersoes\": 90," +
                       " \"Exclusoes\": [ \"C:\\\\Users\\\\ana\\\\Dropbox\" ], \"Extensoes\": [ \".doc\", \".pdf\" ], \"Id\": \"abc\", \"IgnorarSomenteNuvem\": false, \"MaxVersoes\": 10," +
                       " \"Nome\": \"Documentos do PC\", \"Origem\": \"C:\\\\\" } ] }";
            var cfg = ConfigStore.Desserializar<Configuracao>(json);
            var p = cfg.Perfis.Single();
            Assert.Equal("Documentos do PC", p.Nome);
            Assert.Equal(@"C:\", p.Origem);
            Assert.Equal(@"\\?\Volume{b4ed}\", p.DestinoVolumeId);
            Assert.Equal(@"C:\Users\ana\Dropbox", p.Exclusoes.Single());
            Assert.Equal(2, p.Extensoes.Count);
        }

        [Fact]
        public void Exclusoes_personalizadas_com_curinga()
        {
            var f = new Filtro(new Perfil { Origem = @"C:\x", Exclusoes = { "node_modules", "*.bak" } });
            Assert.False(f.IncluirArquivo(@"proj\node_modules\a.js"));
            Assert.False(f.IncluirArquivo(@"velho.bak"));
            Assert.True(f.IncluirArquivo(@"proj\a.js"));
        }
    }

    public class MapeadorTestes
    {
        [Fact]
        public void Relativo_funciona_com_pasta_e_com_raiz_de_disco()
        {
            Assert.Equal(@"a\b.txt", new Mapeador(@"C:\Users\ana\Dropbox", @"E:\G\D").Relativo(@"C:\Users\ana\Dropbox\a\b.txt"));
            Assert.Equal(@"Users\b.txt", new Mapeador(@"C:\", @"E:\G\D").Relativo(@"C:\Users\b.txt"));
            Assert.Null(new Mapeador(@"C:\Users\ana\Dropbox", @"E:\G").Relativo(@"C:\Users\ana\DropboxOutro\x.txt"));
        }
    }

    public class MotorTestes
    {
        [Fact]
        public void Copia_arquivo_novo_preservando_data()
        {
            using (var a = new Ambiente())
            {
                var quando = new DateTime(2025, 3, 4, 10, 20, 30);
                a.Criar(@"pasta\doc.docx", "v1", quando);
                Assert.Equal(ResultadoCopia.Copiado, a.Motor.Copiar(@"pasta\doc.docx"));
                Assert.Equal("v1", a.LerAtual(@"pasta\doc.docx"));
                Assert.Equal(quando, File.GetLastWriteTime(a.Atual(@"pasta\doc.docx")));
                Assert.Equal(ResultadoCopia.JaAtualizado, a.Motor.Copiar(@"pasta\doc.docx"));
            }
        }

        [Fact]
        public void Alteracao_guarda_versao_anterior_e_respeita_limite()
        {
            using (var a = new Ambiente())
            {
                var t0 = DateTime.Now.AddHours(-5);
                for (int i = 1; i <= 5; i++)
                {
                    var t = t0.AddMinutes(i);
                    a.Motor.Agora = () => t;
                    a.Criar("doc.docx", "v" + i, t);
                    Assert.Equal(ResultadoCopia.Copiado, a.Motor.Copiar("doc.docx"));
                }
                var versoes = a.Motor.ListarVersoes("doc.docx");
                Assert.True(versoes[0].EhAtual);
                Assert.Equal("v5", File.ReadAllText(versoes[0].Caminho));
                // MaxVersoes = 3 → v4, v3, v2 guardadas; v1 descartada
                Assert.Equal(new[] { "v4", "v3", "v2" }, versoes.Skip(1).Select(v => File.ReadAllText(v.Caminho)).ToArray());
            }
        }

        [Fact]
        public void Caminhos_com_mais_de_260_caracteres_funcionam()
        {
            using (var a = new Ambiente())
            {
                var fundo = string.Join(@"\", Enumerable.Range(1, 12).Select(i => $"Pasta muito comprida numero {i:00}"));
                var rel = fundo + @"\Documento com nome bem longo para testar.docx";
                var origem = Mapeador.Longo(Path.Combine(a.Origem, rel));
                Assert.True(origem.Length > 300);
                Directory.CreateDirectory(Path.GetDirectoryName(origem));
                File.WriteAllText(origem, "v1"); File.SetLastWriteTime(origem, DateTime.Now.AddHours(-1));

                Assert.Equal(ResultadoCopia.Copiado, a.Motor.Copiar(rel));
                File.WriteAllText(origem, "v2");
                Assert.Equal(ResultadoCopia.Copiado, a.Motor.Copiar(rel));
                Assert.Equal(2, a.Motor.ListarVersoes(rel).Count);

                var r = a.Motor.Varrer(CancellationToken.None);
                Assert.Equal(0, r.Erros);
                Assert.True(a.Motor.Renomear(rel, rel.Replace(".docx", " (renomeado).docx")));
                Assert.True(a.Motor.Apagar(rel.Replace(".docx", " (renomeado).docx")));
            }
        }

        [Fact]
        public void Documento_antigo_editado_hoje_mantem_versao_anterior()
        {
            using (var a = new Ambiente())
            {
                a.Criar("antigo.docx", "de 2020", new DateTime(2020, 1, 1)); a.Motor.Copiar("antigo.docx");
                a.Criar("antigo.docx", "editado hoje"); a.Motor.Copiar("antigo.docx");
                var v = a.Motor.ListarVersoes("antigo.docx");
                Assert.Equal(2, v.Count);
                Assert.Equal("de 2020", File.ReadAllText(v[1].Caminho));
                Assert.Equal(new DateTime(2020, 1, 1), v[1].SalvoEm);
            }
        }

        [Fact]
        public void Arquivo_somente_leitura_pode_ser_atualizado()
        {
            using (var a = new Ambiente())
            {
                var c = a.Criar("ro.txt", "v1", DateTime.Now.AddHours(-2));
                File.SetAttributes(c, FileAttributes.ReadOnly);
                Assert.Equal(ResultadoCopia.Copiado, a.Motor.Copiar("ro.txt"));
                File.SetAttributes(c, FileAttributes.Normal);
                a.Criar("ro.txt", "v2");
                Assert.Equal(ResultadoCopia.Copiado, a.Motor.Copiar("ro.txt"));
                Assert.Equal("v2", a.LerAtual("ro.txt"));
            }
        }

        [Fact]
        public void Arquivo_aberto_com_bloqueio_retorna_bloqueado_sem_lixo()
        {
            using (var a = new Ambiente())
            {
                var c = a.Criar("aberto.docx", "x");
                using (new FileStream(c, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
                    Assert.Equal(ResultadoCopia.Bloqueado, a.Motor.Copiar("aberto.docx"));
                Assert.False(File.Exists(a.Atual("aberto.docx") + MotorSync.SufixoTemp));
                Assert.Equal(ResultadoCopia.Copiado, a.Motor.Copiar("aberto.docx"));
            }
        }

        [Fact]
        public void Renomear_arquivo_leva_junto_as_versoes()
        {
            using (var a = new Ambiente())
            {
                a.Criar("a.docx", "v1", DateTime.Now.AddHours(-2)); a.Motor.Copiar("a.docx");
                a.Criar("a.docx", "v2"); a.Motor.Copiar("a.docx");
                File.Move(Path.Combine(a.Origem, "a.docx"), Path.Combine(a.Origem, "b.docx"));
                Assert.True(a.Motor.Renomear("a.docx", "b.docx"));
                Assert.False(File.Exists(a.Atual("a.docx")));
                Assert.Equal("v2", a.LerAtual("b.docx"));
                Assert.Equal(2, a.Motor.ListarVersoes("b.docx").Count);
            }
        }

        [Fact]
        public void Renomear_pasta_no_backup()
        {
            using (var a = new Ambiente())
            {
                a.Criar(@"Velha\x.txt", "x"); a.Motor.Copiar(@"Velha\x.txt");
                Assert.True(a.Motor.Renomear("Velha", "Nova"));
                Assert.Equal("x", a.LerAtual(@"Nova\x.txt"));
                Assert.False(Directory.Exists(a.Atual("Velha")));
            }
        }

        [Fact]
        public void Apagar_manda_para_lixeira_do_dia()
        {
            using (var a = new Ambiente())
            {
                a.Criar(@"p\x.txt", "x"); a.Motor.Copiar(@"p\x.txt");
                Assert.True(a.Motor.Apagar(@"p\x.txt"));
                Assert.False(File.Exists(a.Atual(@"p\x.txt")));
                var lix = a.Lixeira().Single();
                Assert.Contains(DateTime.Now.ToString("yyyy-MM-dd"), lix);
                Assert.EndsWith(@"p\x.txt", lix);
            }
        }

        [Fact]
        public void Varredura_copia_tudo_e_manda_orfaos_para_lixeira()
        {
            using (var a = new Ambiente(".docx"))
            {
                a.Criar(@"a.docx", "a"); a.Criar(@"s\b.docx", "b"); a.Criar(@"s\foto.jpg", "j");
                var r = a.Motor.Varrer(CancellationToken.None);
                Assert.Equal(2, r.Copiados);
                Assert.False(File.Exists(a.Atual(@"s\foto.jpg")));

                File.Delete(Path.Combine(a.Origem, "a.docx"));   // apagado com o app fechado
                r = a.Motor.Varrer(CancellationToken.None);
                Assert.Equal(1, r.ParaLixeira);
                Assert.False(File.Exists(a.Atual("a.docx")));
                Assert.Single(a.Lixeira());
            }
        }

        [Fact]
        public void Trava_de_seguranca_quando_muitos_arquivos_somem()
        {
            using (var a = new Ambiente())
            {
                for (int i = 0; i < 60; i++) a.Criar($"f{i}.txt", "x");
                a.Motor.Varrer(CancellationToken.None);
                foreach (var f in Directory.GetFiles(a.Origem)) File.Delete(f);   // ex.: Dropbox desconectado
                var r = a.Motor.Varrer(CancellationToken.None);
                Assert.True(r.LimpezaSuspensa);
                Assert.Equal(0, r.ParaLixeira);
                Assert.Equal(60, Directory.GetFiles(Path.Combine(a.Destino, "Atual")).Length);
            }
        }

        [Fact]
        public void Origem_inexistente_nao_mexe_no_backup()
        {
            using (var a = new Ambiente())
            {
                a.Criar("x.txt", "x"); a.Motor.Varrer(CancellationToken.None);
                Directory.Delete(a.Origem, true);
                var r = a.Motor.Varrer(CancellationToken.None);
                Assert.NotNull(r.Aviso);
                Assert.True(File.Exists(a.Atual("x.txt")));
            }
        }

        [Fact]
        public void Limpeza_remove_lixeira_e_versoes_vencidas()
        {
            using (var a = new Ambiente())
            {
                a.Motor.Agora = () => DateTime.Now.AddDays(-40);
                a.Criar("x.txt", "v1", DateTime.Now.AddDays(-41)); a.Motor.Copiar("x.txt");
                a.Criar("x.txt", "v2", DateTime.Now.AddDays(-40).AddMinutes(1)); a.Motor.Copiar("x.txt");  // v1 substituída há 40 dias
                a.Criar("y.txt", "y"); a.Motor.Copiar("y.txt");
                a.Motor.Apagar("y.txt");                                  // lixeira de 40 dias atrás
                a.Motor.Agora = () => DateTime.Now;
                Assert.Equal(2, a.Motor.ListarVersoes("x.txt").Count);   // ainda dentro do prazo "naquele dia"
                a.Motor.LimparVencidos();
                Assert.Empty(a.Lixeira());
                Assert.Single(a.Motor.ListarVersoes("x.txt"));            // só a atual
            }
        }

        [Fact]
        public void Config_ida_e_volta_em_json()
        {
            using (var a = new Ambiente())
            {
                var store = new ConfigStore(Path.Combine(a.Raiz, "cfg", "config.json"));
                var cfg = new Configuracao { IntervaloVarreduraMinutos = 15 };
                cfg.Perfis.Add(new Perfil { Nome = "Dropbox", Origem = @"C:\Users\ana\Dropbox", Extensoes = { ".docx" }, DestinoRotulo = "Seagate" });
                store.Salvar(cfg); store.Salvar(cfg);
                var lido = store.Carregar();
                Assert.Equal(15, lido.IntervaloVarreduraMinutos);
                Assert.Equal("Dropbox", lido.Perfis[0].Nome);
                Assert.Equal(".docx", lido.Perfis[0].Extensoes[0]);
            }
        }
    }

    public class OrquestradorTestes
    {
        [Fact]
        public void Disco_desconectado_pausa_e_ao_voltar_copia_o_que_mudou()
        {
            using (var a = new Ambiente(".docx"))
            {
                var raiz = Path.GetPathRoot(a.Destino);
                var volumeReal = Discos.VolumeIdDe(raiz);
                Assert.False(string.IsNullOrEmpty(volumeReal));
                var p = a.Perfil;
                p.DestinoVolumeId = volumeReal; p.DestinoUltimaLetra = raiz;
                p.DestinoPasta = a.Destino.Substring(raiz.Length);
                var cfg = new Configuracao(); cfg.Perfis.Add(p);
                var avisos = new List<string>();

                using (var orq = new Orquestrador(null) { IntervaloVerificacao = TimeSpan.FromMilliseconds(300) })
                {
                    orq.Notificar += (t, m, e) => { lock (avisos) avisos.Add(t); };
                    a.Criar("antes.docx", "1");
                    orq.Aplicar(cfg); orq.Iniciar();
                    var c = orq.Perfis[0];
                    Assert.True(Esperar(() => c.Estado == EstadoPerfil.EmDia && File.Exists(a.Atual("antes.docx"))), "primeira cópia: " + c.Estado);

                    p.DestinoVolumeId = @"\\?\Volume{00000000-0000-0000-0000-000000000000}\";   // "tirou o HD"
                    Assert.True(Esperar(() => c.Estado == EstadoPerfil.DiscoAusente), "percebeu a desconexão");
                    a.Criar("durante.docx", "2");                                                // mudou com o HD fora
                    Thread.Sleep(1500);
                    Assert.False(File.Exists(a.Atual("durante.docx")));

                    p.DestinoVolumeId = volumeReal;                                              // "conectou de novo"
                    Assert.True(Esperar(() => c.Estado == EstadoPerfil.EmDia && File.Exists(a.Atual("durante.docx"))), "recuperou: " + c.Estado);
                    lock (avisos)
                    {
                        Assert.Contains("Disco de backup desconectado", avisos);
                        Assert.Contains("Disco de backup reconectado", avisos);
                    }
                }
            }
        }

        static bool Esperar(Func<bool> cond, int ms = 10000)
        {
            var fim = DateTime.Now.AddMilliseconds(ms);
            while (DateTime.Now < fim) { if (cond()) return true; Thread.Sleep(100); }
            return cond();
        }
    }

    public class VigiaTestes
    {
        static bool Esperar(Func<bool> cond, int ms = 8000)
        {
            var fim = DateTime.Now.AddMilliseconds(ms);
            while (DateTime.Now < fim) { if (cond()) return true; Thread.Sleep(100); }
            return cond();
        }

        static Vigia NovoVigia(Ambiente a)
        {
            var v = new Vigia(a.Motor, null, null)
            {
                EsperaCopia = TimeSpan.FromMilliseconds(300),
                EsperaApagar = TimeSpan.FromMilliseconds(1500),
                EsperaNovaTentativa = TimeSpan.FromMilliseconds(500)
            };
            v.Iniciar();
            return v;
        }

        [Fact]
        public void Criar_renomear_mover_e_apagar_em_tempo_real()
        {
            using (var a = new Ambiente(".docx", ".pdf"))
            using (NovoVigia(a))
            {
                var o = a.Origem;
                a.Criar("a.docx", "v1");
                Assert.True(Esperar(() => File.Exists(a.Atual("a.docx"))), "criar");

                File.Move(Path.Combine(o, "a.docx"), Path.Combine(o, "b.docx"));
                Assert.True(Esperar(() => File.Exists(a.Atual("b.docx")) && !File.Exists(a.Atual("a.docx"))), "renomear");

                Directory.CreateDirectory(Path.Combine(o, "Pasta"));
                Thread.Sleep(300);
                File.Move(Path.Combine(o, "b.docx"), Path.Combine(o, "Pasta", "b.docx"));
                Assert.True(Esperar(() => File.Exists(a.Atual(@"Pasta\b.docx"))), "mover");

                Directory.Move(Path.Combine(o, "Pasta"), Path.Combine(o, "Pasta Nova"));
                Assert.True(Esperar(() => File.Exists(a.Atual(@"Pasta Nova\b.docx")) && !Directory.Exists(a.Atual("Pasta"))), "renomear pasta");

                File.Delete(Path.Combine(o, "Pasta Nova", "b.docx"));
                Assert.True(Esperar(() => !File.Exists(a.Atual(@"Pasta Nova\b.docx")) && a.Lixeira().Any()), "apagar");
            }
        }

        [Fact]
        public void Salvamento_estilo_Word_vira_versao_sem_ir_para_lixeira()
        {
            using (var a = new Ambiente(".docx"))
            {
                a.Criar("doc.docx", "v1", DateTime.Now.AddHours(-1));
                a.Motor.Copiar("doc.docx");
                using (NovoVigia(a))
                {
                    var o = a.Origem;
                    File.Move(Path.Combine(o, "doc.docx"), Path.Combine(o, "~WRL0001.tmp"));
                    File.WriteAllText(Path.Combine(o, "~WRD0000.tmp"), "v2");
                    File.Move(Path.Combine(o, "~WRD0000.tmp"), Path.Combine(o, "doc.docx"));
                    File.Delete(Path.Combine(o, "~WRL0001.tmp"));
                    Assert.True(Esperar(() => File.Exists(a.Atual("doc.docx")) && a.LerAtual("doc.docx") == "v2"), "atualizou");
                    Thread.Sleep(2500);   // passou da espera de lixeira
                    Assert.Empty(a.Lixeira());
                    Assert.Equal(2, a.Motor.ListarVersoes("doc.docx").Count);
                }
            }
        }
    }
}
