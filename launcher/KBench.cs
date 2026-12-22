// ============================================================
//  K-Bench.exe: lançador. Não tem lógica do K-Bench; só:
//   1. já abre como administrador (manifesto);
//   2. escolhe o kbench.ps1 mais novo entre o embutido no .exe e o
//      guardado em Arquivos de Programas (só administrador escreve lá);
//   3. pergunta ao GitHub se há versão nova. Resposta rápida: baixa e já
//      abre nela. Internet lenta: abre na hora com a que tem e termina
//      de baixar por trás, pra próxima vez;
//   4. roda o script no PowerShell (sem argumentos = interface gráfica),
//      com um aviso "Abrindo" até a janela aparecer.
//  Compilado pelo build.ps1 com o csc.exe que vem no Windows (C# 5).
// ============================================================
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("K-Bench")]
[assembly: AssemblyProduct("K-Bench")]
[assembly: AssemblyDescription("Bancada de técnico para Windows")]
[assembly: AssemblyCopyright("MIT - github.com/Kelven-Colombo/K-Bench")]

static class KBench
{
    const string Ultima = "https://github.com/Kelven-Colombo/K-Bench/releases/latest";
    const int EsperaVersao = 1500;     // quanto a abertura espera o GitHub dizer a versão
    const int EsperaDownload = 6000;   // e, havendo versão nova, quanto espera ela baixar

    static string guardado;            // cópia em Arquivos de Programas
    static byte[] novo;                // baixado agora
    static volatile bool haNova;
    static readonly ManualResetEvent soubeVersao = new ManualResetEvent(false);
    static readonly ManualResetEvent terminou = new ManualResetEvent(false);

    [STAThread]
    static int Main(string[] args)
    {
        Form aviso = null;
        try
        {
            bool offline = false;
            StringBuilder resto = new StringBuilder();
            foreach (string a in args)
            {
                if (a.Equals("-Offline", StringComparison.OrdinalIgnoreCase)) { offline = true; continue; }
                resto.Append(a.IndexOf(' ') >= 0 ? " \"" + a + "\"" : " " + a);
            }
            bool temArgs = resto.Length > 0;
            if (!temArgs) { aviso = CriarAviso(); aviso.Show(); Application.DoEvents(); }

            guardado = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "K-Bench", "kbench.ps1");
            byte[] dados = Embutido();
            Version versao = VersaoDe(dados);
            byte[] local = Ler(guardado);
            if (Valido(local) && VersaoDe(local) > versao) { dados = local; versao = VersaoDe(local); }

            if (!offline)
            {
                Version atual = versao;
                Thread t = new Thread(delegate() { Atualizar(atual); });
                t.IsBackground = true;
                t.Start();
                Esperar(soubeVersao, EsperaVersao);
                if (haNova) Esperar(terminou, EsperaDownload);
                if (novo != null) dados = novo;
            }
            else terminou.Set();

            string script = Gravar(dados);

            // Sem argumentos abre só a janela do K-Bench; com argumentos (linha de comando) abre um console
            // que fica aberto no fim, pra dar pra ler o resultado
            ProcessStartInfo psi = new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass" + (temArgs ? " -NoExit" : "") + " -File \"" + script + "\"" + resto);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = !temArgs;
            Process p = Process.Start(psi);

            if (aviso != null)
            {
                Stopwatch s = Stopwatch.StartNew();
                while (s.ElapsedMilliseconds < 20000 && !p.HasExited)
                {
                    p.Refresh();
                    if (p.MainWindowHandle != IntPtr.Zero) break;
                    Application.DoEvents();
                    Thread.Sleep(40);
                }
                aviso.Close();
            }

            // Internet lenta: a versão nova que ficou baixando vale na próxima abertura
            if (novo == null && terminou.WaitOne(60000) && novo != null) Gravar(novo);
            return 0;
        }
        catch (Exception e)
        {
            if (aviso != null) aviso.Close();
            MessageBox.Show("Não foi possível abrir o K-Bench:\n\n" + e.Message, "K-Bench",
                            MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    // Em segundo plano: a página "latest" redireciona pra .../tag/vX.Y.Z (bem mais leve que baixar o script)
    static void Atualizar(Version atual)
    {
        try
        {
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
            HttpWebRequest r = (HttpWebRequest)WebRequest.Create(Ultima);
            r.Method = "HEAD"; r.AllowAutoRedirect = false; r.UserAgent = "K-Bench"; r.Timeout = 15000;
            string para;
            using (WebResponse w = r.GetResponse()) para = w.Headers["Location"] ?? "";
            Match m = Regex.Match(para, @"/tag/v(\d+(\.\d+){1,3})$");
            if (!m.Success || new Version(m.Groups[1].Value) <= atual) return;
            haNova = true;
            soubeVersao.Set();
            HttpWebRequest d = (HttpWebRequest)WebRequest.Create(Ultima + "/download/kbench.ps1");
            d.UserAgent = "K-Bench"; d.Timeout = 15000; d.ReadWriteTimeout = 15000;
            using (WebResponse w = d.GetResponse())
            using (Stream s = w.GetResponseStream())
            using (MemoryStream b = new MemoryStream())
            {
                s.CopyTo(b);
                byte[] baixado = b.ToArray();
                if (Valido(baixado) && VersaoDe(baixado) > atual) novo = baixado;
            }
        }
        catch { }
        finally { soubeVersao.Set(); terminou.Set(); }
    }

    // Espera sem congelar o aviso
    static void Esperar(WaitHandle h, int ms)
    {
        Stopwatch s = Stopwatch.StartNew();
        while (s.ElapsedMilliseconds < ms && !h.WaitOne(30)) Application.DoEvents();
    }

    // Grava em Arquivos de Programas trocando o arquivo de uma vez; se não der, numa pasta temporária
    static string Gravar(byte[] dados)
    {
        try
        {
            byte[] ja = Ler(guardado);
            if (ja != null && Iguais(ja, dados)) return guardado;
            Directory.CreateDirectory(Path.GetDirectoryName(guardado));
            string tmp = guardado + "." + Process.GetCurrentProcess().Id + ".novo";
            File.WriteAllBytes(tmp, dados);
            if (File.Exists(guardado)) File.Replace(tmp, guardado, null); else File.Move(tmp, guardado);
            return guardado;
        }
        catch
        {
            string pasta = Path.Combine(Path.GetTempPath(), "K-Bench");
            Directory.CreateDirectory(pasta);
            string script = Path.Combine(pasta, "kbench.ps1");
            File.WriteAllBytes(script, dados);
            return script;
        }
    }

    static bool Iguais(byte[] a, byte[] b)
    {
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }

    static byte[] Ler(string arquivo)
    {
        try { return File.Exists(arquivo) ? File.ReadAllBytes(arquivo) : null; } catch { return null; }
    }

    static byte[] Embutido()
    {
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("kbench.ps1"))
        using (MemoryStream m = new MemoryStream()) { s.CopyTo(m); return m.ToArray(); }
    }

    // $KB.Versao, no começo do Core
    static Version VersaoDe(byte[] b)
    {
        Match m = Regex.Match(Encoding.UTF8.GetString(b), @"\bVersao\s*=\s*'(\d+(\.\d+){1,3})'");
        return m.Success ? new Version(m.Groups[1].Value) : new Version(0, 0);
    }

    // Script do K-Bench: UTF-8 com BOM e com o marcador do projeto
    static bool Valido(byte[] b)
    {
        if (b == null || b.Length < 50000 || b[0] != 0xEF || b[1] != 0xBB || b[2] != 0xBF) return false;
        string ini = Encoding.UTF8.GetString(b, 3, Math.Min(400, b.Length - 3));
        return ini.Contains("K-Bench");
    }

    static Form CriarAviso()
    {
        Form f = new Form();
        f.FormBorderStyle = FormBorderStyle.None; f.StartPosition = FormStartPosition.CenterScreen;
        f.Size = new Size(300, 92); f.BackColor = Color.FromArgb(16, 24, 38); f.TopMost = true; f.ShowInTaskbar = false; f.Text = "K-Bench";
        Label l = new Label();
        l.Text = "Abrindo o K-Bench…"; l.Dock = DockStyle.Fill; l.TextAlign = ContentAlignment.MiddleCenter;
        l.ForeColor = Color.White; l.Font = new Font("Segoe UI", 12f);
        ProgressBar b = new ProgressBar();
        b.Style = ProgressBarStyle.Marquee; b.MarqueeAnimationSpeed = 25; b.Dock = DockStyle.Bottom; b.Height = 5;
        f.Controls.Add(l); f.Controls.Add(b);
        return f;
    }
}
