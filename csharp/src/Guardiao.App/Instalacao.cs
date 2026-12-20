using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace Guardiao.App
{
    /// <summary>
    /// Instalação por usuário (sem administrador): copia o .exe para %LOCALAPPDATA%\Programs\Guardiao,
    /// cria atalho no Menu Iniciar e registra em "Aplicativos instalados" com opção de desinstalar.
    /// </summary>
    static class Instalacao
    {
        public const string NomeApp = "Guardião de Arquivos";
        const string ChaveDesinstalar = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\GuardiaoDeArquivos";
        public const string EventoSair = @"Local\GuardiaoDeArquivos.Sair";

        public static string Pasta =>
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "Guardiao");
        public static string ExeInstalado => Path.Combine(Pasta, "Guardiao.exe");
        static string Atalho =>
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), NomeApp + ".lnk");
        public static string Versao => Assembly.GetExecutingAssembly().GetName().Version.ToString(3);

        public static bool RodandoInstalado =>
            string.Equals(Path.GetFullPath(Application.ExecutablePath), Path.GetFullPath(ExeInstalado), StringComparison.OrdinalIgnoreCase);

        /// <summary>Pergunta e instala. Retorna true se instalou e já iniciou a cópia instalada (este processo deve sair).</summary>
        public static bool OferecerInstalacao()
        {
            bool jaInstalado = File.Exists(ExeInstalado);
            var msg = jaInstalado
                ? $"Já existe um {NomeApp} instalado neste computador.\n\nAtualizar para a versão {Versao}?"
                : $"Instalar o {NomeApp} neste computador?\n\n• Fica no Menu Iniciar\n• Abre sozinho junto com o Windows\n• Pode ser removido em Configurações > Aplicativos\n\nNão precisa de administrador.";
            var r = MessageBox.Show(msg, NomeApp, MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question,
                                    MessageBoxDefaultButton.Button1);
            if (r == DialogResult.Cancel) return true;          // não faz nada e sai
            if (r == DialogResult.No) return false;             // roda daqui mesmo (modo portátil)
            try
            {
                Instalar();
                Process.Start(ExeInstalado);
                return true;
            }
            catch (Exception ex)
            {
                MessageBox.Show("Não foi possível instalar: " + ex.Message + "\n\nO Guardião vai rodar a partir desta pasta.", NomeApp,
                                MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return false;
            }
        }

        public static void Instalar()
        {
            PedirParaSair();   // atualização: fecha a versão que está rodando
            Directory.CreateDirectory(Pasta);
            for (int i = 0; ; i++)
            {
                try { File.Copy(Application.ExecutablePath, ExeInstalado, true); break; }
                catch (IOException) when (i < 20) { Thread.Sleep(250); }
            }
            CriarAtalho();
            using (var k = Registry.CurrentUser.CreateSubKey(ChaveDesinstalar))
            {
                k.SetValue("DisplayName", NomeApp);
                k.SetValue("DisplayVersion", Versao);
                k.SetValue("Publisher", NomeApp);
                k.SetValue("DisplayIcon", ExeInstalado);
                k.SetValue("InstallLocation", Pasta);
                k.SetValue("UninstallString", $"\"{ExeInstalado}\" --desinstalar");
                k.SetValue("NoModify", 1, RegistryValueKind.DWord);
                k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                k.SetValue("EstimatedSize", (int)(new FileInfo(ExeInstalado).Length / 1024), RegistryValueKind.DWord);
            }
        }

        static void CriarAtalho()
        {
            var tipo = Type.GetTypeFromProgID("WScript.Shell");
            if (tipo == null) return;
            var shell = Activator.CreateInstance(tipo);
            var lnk = tipo.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { Atalho });
            var t = lnk.GetType();
            t.InvokeMember("TargetPath", BindingFlags.SetProperty, null, lnk, new object[] { ExeInstalado });
            t.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, lnk, new object[] { Pasta });
            t.InvokeMember("Description", BindingFlags.SetProperty, null, lnk, new object[] { "Backup sincronizado em tempo real" });
            t.InvokeMember("IconLocation", BindingFlags.SetProperty, null, lnk, new object[] { ExeInstalado + ",0" });
            t.InvokeMember("Save", BindingFlags.InvokeMethod, null, lnk, null);
        }

        /// <summary>Avisa uma instância em execução para fechar (sem perguntar) e espera um pouco.</summary>
        static void PedirParaSair()
        {
            try
            {
                if (EventWaitHandle.TryOpenExisting(EventoSair, out var ev)) { ev.Set(); Thread.Sleep(1500); }
            }
            catch { }
        }

        public static void Desinstalar()
        {
            if (MessageBox.Show($"Remover o {NomeApp} deste computador?\n\nOs backups já feitos no disco de destino NÃO serão apagados — continuam lá e podem ser abertos normalmente.",
                    NomeApp, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
            PedirParaSair();
            ContextoApp.AplicarInicializacao(false);
            try { if (File.Exists(Atalho)) File.Delete(Atalho); } catch { }
            try { Registry.CurrentUser.DeleteSubKeyTree(ChaveDesinstalar, false); } catch { }
            // O .exe não consegue apagar a si mesmo enquanto roda: um cmd apaga a pasta logo depois.
            if (Directory.Exists(Pasta))
                Process.Start(new ProcessStartInfo("cmd.exe", $"/c ping 127.0.0.1 -n 3 > nul & rmdir /s /q \"{Pasta}\"")
                { CreateNoWindow = true, UseShellExecute = false });
            MessageBox.Show($"{NomeApp} removido.\n\nSuas configurações ficaram em:\n{Core.ConfigStore.PastaDados}\n(apague essa pasta se não for reinstalar).",
                NomeApp, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
    }
}
