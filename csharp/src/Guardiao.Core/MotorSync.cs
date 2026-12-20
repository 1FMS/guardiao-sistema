using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;

namespace Guardiao.Core
{
    /// <summary>
    /// Executa as operações de backup de UM perfil: copiar (com versões), renomear, mandar para a lixeira,
    /// varredura completa e limpeza de prazos. Seguro para chamar de várias threads.
    /// </summary>
    public class MotorSync
    {
        public const string SufixoTemp = ".guardiao-tmp";
        const int AtributosSomenteNuvem = 0x400000 /*RECALL_ON_DATA_ACCESS*/ | 0x40000 /*RECALL_ON_OPEN*/ | 0x1000 /*OFFLINE*/;

        public Perfil Perfil { get; }
        public Mapeador Mapa { get; }
        public Filtro Filtro { get; }
        readonly Registro _log;
        readonly object _trava = new object();

        public Func<DateTime> Agora { get; set; } = () => DateTime.Now;
        /// <summary>Fração de órfãos acima da qual a limpeza é suspensa (trava de segurança).</summary>
        public double LimiteOrfaos { get; set; } = 0.2;
        public int MinimoOrfaosParaTrava { get; set; } = 50;
        public long MargemEspaco { get; set; } = 200L * 1024 * 1024;

        public MotorSync(Perfil perfil, string baseDestino, Registro log)
        {
            Perfil = perfil;
            Mapa = new Mapeador(perfil.Origem, baseDestino);
            Filtro = new Filtro(perfil);
            _log = log ?? Registro.Nulo();
        }

        public static bool SomenteNuvem(FileAttributes a) => ((int)a & AtributosSomenteNuvem) != 0;

        static bool EhBloqueio(IOException ex)
        {
            int c = ex.HResult & 0xFFFF;
            return c == 32 || c == 33;   // compartilhamento / bloqueio de região
        }

        static void TirarSomenteLeitura(string arq)
        {
            var a = File.GetAttributes(arq);
            if ((a & FileAttributes.ReadOnly) != 0) File.SetAttributes(arq, a & ~FileAttributes.ReadOnly);
        }

        bool TemEspaco(long tamanho)
        {
            try { return new DriveInfo(Path.GetPathRoot(Mapa.Base)).AvailableFreeSpace > tamanho + MargemEspaco; }
            catch { return true; }   // caminho de rede etc.: deixa a cópia tentar
        }

        // ------------------------------------------------------------------ copiar

        public ResultadoCopia Copiar(string rel)
        {
            if (rel == null || !Filtro.IncluirArquivo(rel)) return ResultadoCopia.Ignorado;
            lock (_trava)
            {
                var src = new FileInfo(Mapa.NaOrigem(rel));
                if (!src.Exists) return ResultadoCopia.Ignorado;
                if (Perfil.IgnorarSomenteNuvem && SomenteNuvem(src.Attributes)) return ResultadoCopia.Ignorado;

                var dstCaminho = Mapa.NoAtual(rel);
                var dst = new FileInfo(dstCaminho);
                if (dst.Exists && dst.Length == src.Length &&
                    Math.Abs((dst.LastWriteTimeUtc - src.LastWriteTimeUtc).TotalSeconds) < 2)
                    return ResultadoCopia.JaAtualizado;
                if (!TemEspaco(src.Length)) return ResultadoCopia.SemEspaco;

                var tmp = dstCaminho + SufixoTemp;
                try
                {
                    Directory.CreateDirectory(Path.GetDirectoryName(dstCaminho));
                    if (File.Exists(tmp)) { TirarSomenteLeitura(tmp); File.Delete(tmp); }
                    File.Copy(src.FullName, tmp, true);
                    TirarSomenteLeitura(tmp);
                    File.SetLastWriteTimeUtc(tmp, src.LastWriteTimeUtc);
                    if (dst.Exists) GuardarVersao(rel, dst);
                    File.Move(tmp, dstCaminho);
                    PodarVersoes(rel);
                    _log.Info(Perfil.Nome, (dst.Exists ? "Atualizado: " : "Copiado: ") + rel);
                    return ResultadoCopia.Copiado;
                }
                catch (IOException ex) when (EhBloqueio(ex))
                {
                    ApagarSilencioso(tmp);
                    return ResultadoCopia.Bloqueado;
                }
                catch (Exception ex)
                {
                    ApagarSilencioso(tmp);
                    if (!DestinoDisponivel) return ResultadoCopia.DestinoAusente;   // disco desconectado no meio
                    _log.Erro(Perfil.Nome, $"Falha ao copiar {rel}: {ex.Message}");
                    return ResultadoCopia.Erro;
                }
            }
        }

        /// <summary>O disco/pasta de destino está acessível?</summary>
        public bool DestinoDisponivel
        {
            get { try { return Directory.Exists(Path.GetPathRoot(Mapa.Base)); } catch { return false; } }
        }

        static void ApagarSilencioso(string arq)
        {
            try { if (File.Exists(arq)) { TirarSomenteLeitura(arq); File.Delete(arq); } } catch { }
        }

        void GuardarVersao(string rel, FileInfo atual)
        {
            if (Perfil.MaxVersoes <= 0) { TirarSomenteLeitura(atual.FullName); atual.Delete(); return; }
            // Nome = quando a versão foi substituída (prazo conta daí); o arquivo mantém a data em que foi salvo.
            var destino = Mapa.NovaVersao(rel, Agora());
            Directory.CreateDirectory(Path.GetDirectoryName(destino));
            TirarSomenteLeitura(atual.FullName);
            if (File.Exists(destino)) ApagarSilencioso(destino);   // duas trocas no mesmo segundo: fica a mais recente
            File.Move(atual.FullName, destino);
        }

        void PodarVersoes(string rel)
        {
            var pasta = Mapa.PastaDeVersoes(rel);
            if (!Directory.Exists(pasta)) return;
            var limite = Agora().AddDays(-Math.Max(1, Perfil.DiasVersoes));
            var versoes = ListarVersoesNaPasta(pasta).OrderByDescending(v => v.Quando).ToList();
            for (int i = 0; i < versoes.Count; i++)
                if (i >= Perfil.MaxVersoes || versoes[i].Quando < limite)
                    ApagarSilencioso(versoes[i].Caminho);
            ApagarPastaSeVazia(pasta);
        }

        public class Versao
        {
            public string Caminho { get; set; }
            /// <summary>Quando foi substituída (para a atual: data de modificação).</summary>
            public DateTime Quando { get; set; }
            /// <summary>Quando essa versão foi salva no PC.</summary>
            public DateTime SalvoEm => File.Exists(Caminho) ? File.GetLastWriteTime(Caminho) : Quando;
            public long Tamanho { get; set; }
            public bool EhAtual { get; set; }
        }

        static IEnumerable<Versao> ListarVersoesNaPasta(string pasta)
        {
            foreach (var f in Directory.GetFiles(pasta))
                if (Mapeador.TentarLerDataVersao(f, out var q))
                    yield return new Versao { Caminho = f, Quando = q, Tamanho = new FileInfo(f).Length };
        }

        /// <summary>Versão atual + versões anteriores de um arquivo, da mais nova para a mais antiga.</summary>
        public List<Versao> ListarVersoes(string rel)
        {
            var lista = new List<Versao>();
            var atual = new FileInfo(Mapa.NoAtual(rel));
            if (atual.Exists) lista.Add(new Versao { Caminho = atual.FullName, Quando = atual.LastWriteTime, Tamanho = atual.Length, EhAtual = true });
            var pasta = Mapa.PastaDeVersoes(rel);
            if (Directory.Exists(pasta)) lista.AddRange(ListarVersoesNaPasta(pasta).OrderByDescending(v => v.Quando));
            return lista;
        }

        // ------------------------------------------------------------------ renomear / mover

        /// <summary>Renomeia/move no backup. Retorna false se não havia nada no backup para mover.</summary>
        public bool Renomear(string relVelho, string relNovo)
        {
            if (relVelho == null || relNovo == null) return false;
            lock (_trava)
            {
                var velho = Mapa.NoAtual(relVelho);
                var novo = Mapa.NoAtual(relNovo);
                try
                {
                    if (Directory.Exists(velho))
                    {
                        MoverPasta(velho, novo);
                        var vv = Mapa.PastaDeVersoes(relVelho);
                        if (Directory.Exists(vv)) MoverPasta(vv, Mapa.PastaDeVersoes(relNovo));
                    }
                    else if (File.Exists(velho))
                    {
                        if (File.Exists(novo)) GuardarVersao(relNovo, new FileInfo(novo));
                        Directory.CreateDirectory(Path.GetDirectoryName(novo));
                        File.Move(velho, novo);
                        var vv = Mapa.PastaDeVersoes(relVelho);
                        if (Directory.Exists(vv)) MoverPasta(vv, Mapa.PastaDeVersoes(relNovo));
                    }
                    else return false;
                    _log.Info(Perfil.Nome, $"Renomeado/movido: {relVelho} → {relNovo}");
                    ApagarPastasVaziasAcima(Path.GetDirectoryName(velho), Mapa.RaizAtual);
                    return true;
                }
                catch (Exception ex)
                {
                    _log.Erro(Perfil.Nome, $"Falha ao renomear {relVelho}: {ex.Message}");
                    return false;
                }
            }
        }

        /// <summary>Move uma pasta; se o destino já existe, junta o conteúdo sem perder nada.</summary>
        static void MoverPasta(string de, string para)
        {
            if (!Directory.Exists(para))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(para));
                Directory.Move(de, para);
                return;
            }
            foreach (var arq in Directory.GetFiles(de))
            {
                var alvo = Path.Combine(para, Path.GetFileName(arq));
                if (File.Exists(alvo))
                {
                    var conflito = Path.Combine(para, $"{Path.GetFileNameWithoutExtension(alvo)} (conflito {DateTime.Now:yyyyMMdd-HHmmss}){Path.GetExtension(alvo)}");
                    File.Move(alvo, conflito);
                }
                File.Move(arq, alvo);
            }
            foreach (var sub in Directory.GetDirectories(de))
                MoverPasta(sub, Path.Combine(para, Path.GetFileName(sub)));
            Directory.Delete(de, false);
        }

        // ------------------------------------------------------------------ apagar

        /// <summary>Manda arquivo ou pasta do backup para a lixeira (nunca apaga de vez).</summary>
        public bool Apagar(string rel)
        {
            if (rel == null || !DestinoDisponivel) return false;
            lock (_trava)
            {
                var atual = Mapa.NoAtual(rel);
                bool ehPasta = Directory.Exists(atual);
                if (!ehPasta && !File.Exists(atual)) return false;
                try
                {
                    var alvo = Mapa.NaLixeira(rel, Agora());
                    if (File.Exists(alvo) || Directory.Exists(alvo))
                        alvo = Path.Combine(Path.GetDirectoryName(alvo),
                            $"{Path.GetFileNameWithoutExtension(alvo)} ({Agora():HH-mm-ss}){Path.GetExtension(alvo)}");
                    Directory.CreateDirectory(Path.GetDirectoryName(alvo));
                    if (ehPasta) Directory.Move(atual, alvo); else File.Move(atual, alvo);
                    _log.Info(Perfil.Nome, "Para a lixeira: " + rel);
                    ApagarPastasVaziasAcima(Path.GetDirectoryName(atual), Mapa.RaizAtual);
                    return true;
                }
                catch (Exception ex)
                {
                    _log.Erro(Perfil.Nome, $"Falha ao mover {rel} para a lixeira: {ex.Message}");
                    return false;
                }
            }
        }

        /// <summary>Existe algo (arquivo ou pasta) no backup para este caminho?</summary>
        public bool ExisteNoBackup(string rel) =>
            rel != null && (File.Exists(Mapa.NoAtual(rel)) || Directory.Exists(Mapa.NoAtual(rel)));

        // ------------------------------------------------------------------ varredura completa

        public ResultadoVarredura Varrer(CancellationToken cancelar, Action<string> progresso = null, List<string> bloqueados = null)
        {
            var r = new ResultadoVarredura();
            if (!Directory.Exists(Mapa.Origem))
            {
                r.Aviso = "Pasta de origem não encontrada: " + Mapa.Origem;
                return r;
            }
            Directory.CreateDirectory(Mapa.RaizAtual);

            // 1) origem → backup
            foreach (var rel in EnumerarOrigem(cancelar))
            {
                if (cancelar.IsCancellationRequested) return r;
                r.Verificados++;
                if (r.Verificados % 200 == 0) progresso?.Invoke($"{r.Verificados} arquivos verificados, {r.Copiados} copiados");
                switch (Copiar(rel))
                {
                    case ResultadoCopia.Copiado: r.Copiados++; if (r.Copiados % 25 == 0) progresso?.Invoke($"{r.Verificados} verificados, {r.Copiados} copiados"); break;
                    case ResultadoCopia.Bloqueado: bloqueados?.Add(rel); break;
                    case ResultadoCopia.SemEspaco: r.Erros++; r.Aviso = "Disco de destino sem espaço"; return r;
                    case ResultadoCopia.DestinoAusente: r.DestinoAusente = true; r.Aviso = "Disco de destino desconectado durante a varredura"; return r;
                    case ResultadoCopia.Erro: r.Erros++; break;
                }
            }

            // 2) backup sem original → lixeira (com trava de segurança)
            var orfaos = new List<string>();
            int totalBackup = 0;
            foreach (var arq in EnumerarArquivos(Mapa.RaizAtual))
            {
                if (cancelar.IsCancellationRequested) return r;
                if (arq.EndsWith(SufixoTemp, StringComparison.OrdinalIgnoreCase)) { ApagarSilencioso(arq); continue; }
                totalBackup++;
                var rel = arq.Substring(Mapa.RaizAtual.Length + 1);
                if (!File.Exists(Mapa.NaOrigem(rel))) orfaos.Add(rel);
            }
            if (orfaos.Count >= MinimoOrfaosParaTrava && orfaos.Count > totalBackup * LimiteOrfaos)
            {
                r.LimpezaSuspensa = true;
                r.Aviso = $"{orfaos.Count} de {totalBackup} arquivos sumiram da origem de uma vez. Por segurança nada foi para a lixeira — verifique a pasta de origem.";
                _log.Aviso(Perfil.Nome, r.Aviso);
            }
            else
            {
                foreach (var rel in orfaos)
                {
                    if (!DestinoDisponivel) { r.DestinoAusente = true; r.Aviso = "Disco de destino desconectado durante a varredura"; return r; }
                    if (Apagar(rel)) r.ParaLixeira++;
                }
            }

            // 3) prazos de versões e lixeira
            LimparVencidos();
            progresso?.Invoke($"Concluído: {r.Verificados} verificados, {r.Copiados} copiados");
            return r;
        }

        /// <summary>Arquivos da origem que entram no backup (caminhos relativos).</summary>
        public IEnumerable<string> EnumerarOrigem(CancellationToken cancelar)
        {
            var pilha = new Stack<(DirectoryInfo dir, int nivel)>();
            pilha.Push((new DirectoryInfo(Mapeador.Longo(Mapa.Origem)), 0));
            while (pilha.Count > 0)
            {
                if (cancelar.IsCancellationRequested) yield break;
                var (dir, nivel) = pilha.Pop();
                FileSystemInfo[] itens;
                try { itens = dir.GetFileSystemInfos(); }
                catch { continue; }   // sem permissão, sumiu etc.
                foreach (var it in itens)
                {
                    var rel = Mapa.Relativo(it.FullName);
                    if (rel == null) continue;
                    if (it is DirectoryInfo sub)
                    {
                        // Junções do sistema ("Application Data" etc.) são ocultas+sistema: não seguir (evita laços).
                        var a = sub.Attributes;
                        if ((a & FileAttributes.ReparsePoint) != 0 && (a & (FileAttributes.Hidden | FileAttributes.System)) != 0) continue;
                        if (nivel < 64 && Filtro.IncluirPasta(sub.Name) && Filtro.IncluirCaminhoPasta(rel)) pilha.Push((sub, nivel + 1));
                    }
                    else if (Filtro.IncluirArquivo(rel))
                        yield return rel;
                }
            }
        }

        static IEnumerable<string> EnumerarArquivos(string raiz)
        {
            if (!Directory.Exists(raiz)) yield break;
            var pilha = new Stack<string>();
            pilha.Push(raiz);
            while (pilha.Count > 0)
            {
                var d = pilha.Pop();
                string[] arqs, subs;
                try { arqs = Directory.GetFiles(d); subs = Directory.GetDirectories(d); } catch { continue; }
                foreach (var a in arqs) yield return a;
                foreach (var s in subs) pilha.Push(s);
            }
        }

        // ------------------------------------------------------------------ limpeza

        public void LimparVencidos()
        {
            lock (_trava)
            {
                var hoje = Agora();
                // Lixeira: pastas por dia
                if (Directory.Exists(Mapa.RaizLixeira))
                    foreach (var dia in Directory.GetDirectories(Mapa.RaizLixeira))
                        if (DateTime.TryParseExact(Path.GetFileName(dia), "yyyy-MM-dd", null, System.Globalization.DateTimeStyles.None, out var d)
                            && d < hoje.Date.AddDays(-Math.Max(1, Perfil.DiasLixeira)))
                        {
                            try { ApagarPastaForcado(dia); _log.Info(Perfil.Nome, $"Lixeira de {d:dd/MM/yyyy} esvaziada (prazo de {Perfil.DiasLixeira} dias)"); }
                            catch (Exception ex) { _log.Erro(Perfil.Nome, "Falha ao esvaziar lixeira antiga: " + ex.Message); }
                        }
                // Versões vencidas
                var limite = hoje.AddDays(-Math.Max(1, Perfil.DiasVersoes));
                foreach (var arq in EnumerarArquivos(Mapa.RaizVersoes).ToList())
                    if (Mapeador.TentarLerDataVersao(arq, out var q) && q < limite) ApagarSilencioso(arq);
                ApagarPastasVazias(Mapa.RaizVersoes, false);
            }
        }

        static void ApagarPastaForcado(string pasta)
        {
            foreach (var f in Directory.GetFiles(pasta, "*", SearchOption.AllDirectories)) TirarSomenteLeitura(f);
            Directory.Delete(pasta, true);
        }

        static void ApagarPastaSeVazia(string pasta)
        {
            try { if (Directory.Exists(pasta) && !Directory.EnumerateFileSystemEntries(pasta).Any()) Directory.Delete(pasta); } catch { }
        }

        static void ApagarPastasVaziasAcima(string pasta, string parar)
        {
            while (pasta != null && pasta.Length > parar.Length && pasta.StartsWith(parar, StringComparison.OrdinalIgnoreCase))
            {
                if (!Directory.Exists(pasta) || Directory.EnumerateFileSystemEntries(pasta).Any()) return;
                try { Directory.Delete(pasta); } catch { return; }
                pasta = Path.GetDirectoryName(pasta);
            }
        }

        static void ApagarPastasVazias(string raiz, bool incluirRaiz)
        {
            if (!Directory.Exists(raiz)) return;
            foreach (var s in Directory.GetDirectories(raiz)) ApagarPastasVazias(s, true);
            if (incluirRaiz) ApagarPastaSeVazia(raiz);
        }
    }
}
