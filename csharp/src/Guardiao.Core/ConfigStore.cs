using System;
using System.IO;
using System.Runtime.Serialization.Json;
using System.Text;

namespace Guardiao.Core
{
    /// <summary>Lê e grava a configuração em JSON (sem dependências externas).</summary>
    public class ConfigStore
    {
        public string Arquivo { get; }
        public ConfigStore(string arquivo) { Arquivo = arquivo; }

        public static string PastaDados =>
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Guardiao");

        public Configuracao Carregar()
        {
            if (!File.Exists(Arquivo)) return new Configuracao();
            try { return Desserializar<Configuracao>(File.ReadAllText(Arquivo, Encoding.UTF8)) ?? new Configuracao(); }
            catch
            {
                // Arquivo corrompido: guarda uma cópia e começa do zero em vez de travar.
                try { File.Copy(Arquivo, Arquivo + ".corrompido", true); } catch { }
                return new Configuracao();
            }
        }

        public void Salvar(Configuracao c)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Arquivo));
            var tmp = Arquivo + ".tmp";
            File.WriteAllText(tmp, Serializar(c), Encoding.UTF8);
            if (File.Exists(Arquivo)) File.Replace(tmp, Arquivo, null);
            else File.Move(tmp, Arquivo);
        }

        public static string Serializar<T>(T obj)
        {
            using (var ms = new MemoryStream())
            {
                using (var w = JsonReaderWriterFactory.CreateJsonWriter(ms, Encoding.UTF8, false, true, "  "))
                    new DataContractJsonSerializer(typeof(T)).WriteObject(w, obj);
                return Encoding.UTF8.GetString(ms.ToArray());
            }
        }

        public static T Desserializar<T>(string json)
        {
            using (var ms = new MemoryStream(Encoding.UTF8.GetBytes(json)))
                return (T)new DataContractJsonSerializer(typeof(T)).ReadObject(ms);
        }
    }
}
