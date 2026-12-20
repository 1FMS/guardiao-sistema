using System;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Guardiao.Core;

namespace Guardiao.App
{
    static class Program
    {
        [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

        [STAThread]
        static void Main(string[] args)
        {
            try { SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            bool Tem(string a) => args.Any(x => x.Equals(a, StringComparison.OrdinalIgnoreCase));

            if (Tem("--desinstalar")) { Instalacao.Desinstalar(); return; }

            // Aberto de fora da pasta de instalação (ex.: Downloads): oferece instalar/atualizar.
            if (!Instalacao.RodandoInstalado && !Tem("--portatil") && Instalacao.OferecerInstalacao()) return;

            using (var mutex = new Mutex(true, @"Local\GuardiaoDeArquivos", out bool primeiro))
            {
                var sinal = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\GuardiaoDeArquivos.Mostrar");
                if (!primeiro) { sinal.Set(); return; }   // já está aberto: só traz a janela
                Application.ThreadException += (s, e) => Falha(e.Exception);
                AppDomain.CurrentDomain.UnhandledException += (s, e) => Falha(e.ExceptionObject as Exception);

                Application.Run(new ContextoApp(sinal, !Tem("--bandeja")));
            }
        }

        static void Falha(Exception ex)
        {
            try
            {
                var pasta = Path.Combine(ConfigStore.PastaDados, "logs");
                Directory.CreateDirectory(pasta);
                File.AppendAllText(Path.Combine(pasta, "falhas.log"), $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} {ex}\r\n");
            }
            catch { }
        }
    }
}
