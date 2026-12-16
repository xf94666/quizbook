using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Threading;
using System.Windows.Forms;

namespace QuizBook
{
    static class Program
    {
        const int Port = 18733;
        const string Url = "http://127.0.0.1:18733/";

        [STAThread]
        static void Main()
        {
            try
            {
                string baseDir = AppDomain.CurrentDomain.BaseDirectory;
                string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                string dataDir = Path.Combine(local, "QuizBook\\data");
                string profileDir = Path.Combine(local, "QuizBook\\browser-profile");
                Directory.CreateDirectory(dataDir);
                Directory.CreateDirectory(profileDir);
                string version = "";
                try
                {
                    string versionFile = Path.Combine(baseDir, "version.txt");
                    if (File.Exists(versionFile)) version = File.ReadAllText(versionFile).Trim();
                }
                catch (Exception) { }

                if (!ServerReady())
                {
                    string nodeExe = Path.Combine(baseDir, "node.exe");
                    string serverJs = Path.Combine(baseDir, "server\\server.js");
                    if (!File.Exists(nodeExe) || !File.Exists(serverJs))
                    {
                        MessageBox.Show("安装目录缺少 node.exe 或 server\\server.js，请重新安装。", "QuizBook", MessageBoxButtons.OK, MessageBoxIcon.Error);
                        return;
                    }
                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = nodeExe;
                    psi.Arguments = "\"" + serverJs + "\"";
                    psi.WorkingDirectory = baseDir;
                    psi.UseShellExecute = false;
                    psi.CreateNoWindow = true;
                    psi.EnvironmentVariables["QUIZBOOK_DATA"] = dataDir;
                    psi.EnvironmentVariables["QUIZBOOK_PORT"] = Port.ToString();
                    psi.EnvironmentVariables["QUIZBOOK_HOST"] = "127.0.0.1";
                    psi.EnvironmentVariables["QUIZBOOK_NO_TLS"] = "1";
                    psi.EnvironmentVariables["QUIZBOOK_INVITE"] = "AUTO";
                    psi.EnvironmentVariables["QUIZBOOK_DESKTOP"] = "1";
                    psi.EnvironmentVariables["QUIZBOOK_PROFILE_DIR"] = profileDir;
                    if (version.Length > 0) psi.EnvironmentVariables["QUIZBOOK_VERSION"] = version;
                    Process.Start(psi);

                    bool ok = false;
                    for (int i = 0; i < 100; i++)
                    {
                        Thread.Sleep(200);
                        if (ServerReady()) { ok = true; break; }
                    }
                    if (!ok)
                    {
                        MessageBox.Show("本地服务启动超时，请检查是否还有其他 QuizBook 实例占用端口。", "QuizBook", MessageBoxButtons.OK, MessageBoxIcon.Error);
                        return;
                    }
                }

                string browser = FindBrowser();
                if (browser != null)
                {
                    ProcessStartInfo bp = new ProcessStartInfo();
                    bp.FileName = browser;
                    bp.Arguments = "--app=" + Url + " --user-data-dir=\"" + profileDir + "\" --no-first-run --no-default-browser-check --window-size=1180,820";
                    bp.UseShellExecute = false;
                    Process.Start(bp);
                }
                else
                {
                    Process.Start(Url);
                }
            }
            catch (Exception ex)
            {
                MessageBox.Show("启动失败：" + ex.Message, "QuizBook", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        static bool ServerReady()
        {
            try
            {
                HttpWebRequest req = (HttpWebRequest)WebRequest.Create(Url + "api/v1/auth/status");
                req.Timeout = 1500;
                req.ReadWriteTimeout = 1500;
                HttpWebResponse res = (HttpWebResponse)req.GetResponse();
                bool ok = ((int)res.StatusCode == 200);
                res.Close();
                return ok;
            }
            catch (Exception)
            {
                return false;
            }
        }

        static string FindBrowser()
        {
            string[] candidates = new string[]
            {
                @"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
                @"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
                @"C:\Program Files\Google\Chrome\Application\chrome.exe",
                @"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe"
            };
            for (int i = 0; i < candidates.Length; i++)
            {
                if (File.Exists(candidates[i])) return candidates[i];
            }
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string edge = Path.Combine(local, "Microsoft\\Edge\\Application\\msedge.exe");
            if (File.Exists(edge)) return edge;
            string chrome = Path.Combine(local, "Google\\Chrome\\Application\\chrome.exe");
            if (File.Exists(chrome)) return chrome;
            return null;
        }
    }
}