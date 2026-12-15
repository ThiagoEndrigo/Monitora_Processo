using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal static class Updater
{
    private const string Repo="ThiagoEndrigo/Monitora_Processo";
    private const string Asset="Monitora_Processo.exe";
    private const long MaxSize=64L*1024*1024;
    private sealed class Release { public string tag_name {get;set;} public AssetInfo[] assets {get;set;} }
    private sealed class AssetInfo { public string name {get;set;} public string browser_download_url {get;set;} public long size {get;set;} }

    private static HttpWebRequest Request(string url)
    {
        var request=(HttpWebRequest)WebRequest.Create(url);
        request.UserAgent="MonitoraProcesso-Updater";
        request.Timeout=8000;
        request.ReadWriteTimeout=15000;
        return request;
    }

    private static byte[] ReadSmall(string url,int limit)
    {
        using(var response=(HttpWebResponse)Request(url).GetResponse())
        using(Stream input=response.GetResponseStream())
        using(var output=new MemoryStream())
        {
            byte[] buffer=new byte[4096]; int n;
            while((n=input.Read(buffer,0,buffer.Length))>0)
            {
                if(output.Length+n>limit) throw new IOException("Resposta muito grande.");
                output.Write(buffer,0,n);
            }
            return output.ToArray();
        }
    }

    private static string Hash(string path)
    {
        using(var sha=SHA256.Create())
        using(var stream=File.OpenRead(path))
            return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","").ToLowerInvariant();
    }

    private static string AssetUrl(Release release,string name)
    {
        if(release.assets==null) throw new IOException("Release sem arquivos.");
        string expected="https://github.com/"+Repo+"/releases/download/"+release.tag_name+"/"+name;
        foreach(AssetInfo asset in release.assets)
            if(asset.name==name && String.Equals(asset.browser_download_url,expected,StringComparison.OrdinalIgnoreCase))
                return expected;
        throw new IOException("Arquivo da versão ausente.");
    }

    internal static bool TryUpdate()
    {
        if(Environment.GetEnvironmentVariable("MONITORA_DISABLE_UPDATES")=="1") return false;
        string stage=null;
        try
        {
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
            string json=Encoding.UTF8.GetString(ReadSmall("https://api.github.com/repos/"+Repo+"/releases/latest?t="+DateTime.UtcNow.Ticks,1024*1024));
            Release release=new JavaScriptSerializer().Deserialize<Release>(json);
            if(release==null || release.tag_name==null || !Regex.IsMatch(release.tag_name,@"^v\d+\.\d+\.\d+$")) return false;
            Version latest;
            if(!Version.TryParse(release.tag_name.Substring(1),out latest)) return false;
            Version current=Assembly.GetExecutingAssembly().GetName().Version;
            if(latest<=new Version(current.Major,current.Minor,current.Build)) return false;
            string url=AssetUrl(release,Asset);
            string checksumUrl=AssetUrl(release,Asset+".sha256");
            string checksum=Encoding.ASCII.GetString(ReadSmall(checksumUrl,256)).Trim().Split((char[])null,StringSplitOptions.RemoveEmptyEntries)[0].ToLowerInvariant();
            if(!Regex.IsMatch(checksum,@"^[0-9a-f]{64}$")) throw new IOException("SHA256 inválido.");
            string target=Assembly.GetExecutingAssembly().Location;
            stage=Path.Combine(Path.GetDirectoryName(target),".MonitoraSPW-"+Guid.NewGuid().ToString("N")+".tmp");
            var request=Request(url); request.Timeout=60000;
            using(var response=(HttpWebResponse)request.GetResponse())
            using(Stream input=response.GetResponseStream())
            using(var output=new FileStream(stage,FileMode.CreateNew,FileAccess.Write,FileShare.None))
            {
                byte[] buffer=new byte[81920]; int n; long total=0;
                while((n=input.Read(buffer,0,buffer.Length))>0)
                {
                    total+=n; if(total>MaxSize) throw new IOException("Arquivo muito grande.");
                    output.Write(buffer,0,n);
                }
            }
            if(Hash(stage)!=checksum) throw new IOException("SHA256 divergente.");
            MessageBox.Show(
                "A versão "+latest+" está pronta para instalar.\n\nO aplicativo será fechado, atualizado e aberto novamente automaticamente.",
                "Atualização do Monitora Processo",MessageBoxButtons.OK,MessageBoxIcon.Information);
            string folder=Path.Combine(Path.GetTempPath(),"MonitoraSPW-updater-"+Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(folder);
            string helper=Path.Combine(folder,"MonitoraUpdater.exe");
            File.Copy(target,helper);
            string signal="MonitoraSPW-"+Guid.NewGuid().ToString("N");
            using(var ready=new EventWaitHandle(false,EventResetMode.ManualReset,signal))
            {
                var start=new ProcessStartInfo(helper,
                    "--apply-update "+Process.GetCurrentProcess().Id+" "+Quote(stage)+" "+Quote(target)+" "+checksum+" "+signal);
                start.UseShellExecute=false;
                using(Process updater=Process.Start(start))
                {
                    if(!ready.WaitOne(15000))
                    {
                        try { updater.Kill(); } catch {}
                        throw new IOException("O atualizador não iniciou.");
                    }
                }
            }
            return true;
        }
        catch
        {
            if(stage!=null) try { File.Delete(stage); } catch {}
            // Network, permission and release errors leave the current version usable.
            return false;
        }
    }

    private static string Quote(string path)
    {
        if(path.IndexOf('"')>=0) throw new ArgumentException("Caminho inválido.");
        return "\""+path+"\"";
    }

    internal static bool HandleArguments(string[] args)
    {
        if(args.Length==0 || args[0]!="--apply-update") return false;
        try
        {
            if(args.Length!=6 || !Regex.IsMatch(args[4],@"^[0-9a-f]{64}$")
               || !Regex.IsMatch(args[5],@"^MonitoraSPW-[0-9a-f]{32}$")) return true;
            int pid=int.Parse(args[1]);
            string stage=Path.GetFullPath(args[2]), target=Path.GetFullPath(args[3]);
            if(!String.Equals(Path.GetDirectoryName(stage),Path.GetDirectoryName(target),StringComparison.OrdinalIgnoreCase)
               || !Regex.IsMatch(Path.GetFileName(stage),@"^\.MonitoraSPW-[0-9a-f]{32}\.tmp$")) return true;
            using(Process parent=Process.GetProcessById(pid))
            {
                if(!String.Equals(parent.MainModule.FileName,target,StringComparison.OrdinalIgnoreCase)) return true;
                using(var ready=EventWaitHandle.OpenExisting(args[5])) { ready.Set(); }
                if(!parent.WaitForExit(30000)) return true;
            }
            if(Hash(stage)!=args[4]) throw new IOException("SHA256 divergente.");
            string backup=target+".previous-"+Guid.NewGuid().ToString("N");
            File.Replace(stage,target,backup);
            try
            {
                Process.Start(new ProcessStartInfo(target) { UseShellExecute=true, WorkingDirectory=Path.GetDirectoryName(target) });
            }
            catch
            {
                File.Replace(backup,target,null);
                throw;
            }
        }
        catch(Exception error) { MessageBox.Show("Não foi possível aplicar a atualização. "+error.Message,"Monitora Processo"); }
        return true;
    }
}

public static class UpdateCleanup
{
    public static void Complete()
    {
        try { RemoveBackups(typeof(UpdateCleanup).Assembly.Location); } catch {}
    }

    internal static void RemoveBackups(string target)
    {
        string directory=Path.GetDirectoryName(Path.GetFullPath(target));
        string prefix=Path.GetFileName(target)+".previous-";
        foreach(string file in Directory.GetFiles(directory))
        {
            string name=Path.GetFileName(file);
            if(!name.StartsWith(prefix,StringComparison.OrdinalIgnoreCase)
               || !Regex.IsMatch(name.Substring(prefix.Length),@"\A[0-9a-fA-F]{32}\z")) continue;
            try
            {
                if((File.GetAttributes(file)&FileAttributes.ReparsePoint)==0) File.Delete(file);
            }
            catch(IOException) {}
            catch(UnauthorizedAccessException) {}
        }
    }
}
