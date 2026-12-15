using System;
using System.IO;
using System.Reflection;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Windows.Forms;

internal static class SpwHost
{
    [STAThread]
    private static void Main(string[] args)
    {
        if (Updater.HandleArguments(args)) return;
        if (Updater.TryUpdate()) return;
        string folder=Path.Combine(Path.GetTempPath(),"MonitoraSPW-"+Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(folder);
            Assembly assembly=Assembly.GetExecutingAssembly();
            string icon=Path.Combine(folder,"MonitorGourmetSPW.ico");
            using(Stream input=assembly.GetManifestResourceStream("MonitorGourmetSPW.ico"))
            using(FileStream output=File.Create(icon)) { input.CopyTo(output); }
            string script;
            using(Stream input=assembly.GetManifestResourceStream("MonitorGourmetSPW.ps1"))
            using(StreamReader reader=new StreamReader(input)) { script=reader.ReadToEnd(); }
            Environment.SetEnvironmentVariable("MONITOR_GOURMET_BASE",AppDomain.CurrentDomain.BaseDirectory);
            Environment.SetEnvironmentVariable("MONITOR_GOURMET_ICON",icon);
            Environment.SetEnvironmentVariable("MONITORA_VERSION",assembly.GetName().Version.ToString(3));
            using(Runspace runspace=RunspaceFactory.CreateRunspace())
            {
                runspace.ApartmentState=System.Threading.ApartmentState.STA;
                runspace.ThreadOptions=PSThreadOptions.ReuseThread;
                runspace.Open();
                using(PowerShell powershell=PowerShell.Create())
                {
                    powershell.Runspace=runspace;
                    powershell.AddScript(script);
                    powershell.Invoke();
                    if(powershell.HadErrors) throw new Exception(powershell.Streams.Error[0].ToString());
                }
            }
        }
        catch(Exception error) { MessageBox.Show(error.Message,"Monitora Processo"); }
        finally { try { if(Directory.Exists(folder)) Directory.Delete(folder,true); } catch {} }
    }
}
