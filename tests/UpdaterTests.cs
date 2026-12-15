using System;
using System.Reflection;
using System.Web.Script.Serialization;

internal static class UpdaterTests
{
    private static int Main()
    {
        try
        {
            if(Updater.HandleArguments(new string[0])) throw new Exception("Argumentos normais.");
            if(!Updater.HandleArguments(new[]{"--apply-update"})) throw new Exception("Argumentos inválidos.");
            Type release=typeof(Updater).GetNestedType("Release",BindingFlags.NonPublic);
            object data=new JavaScriptSerializer().Deserialize(
                "{\"tag_name\":\"v1.0.1\",\"assets\":[{\"name\":\"Monitora_Processo.exe\",\"browser_download_url\":\"https://github.com/ThiagoEndrigo/Monitora_Processo/releases/download/v1.0.1/Monitora_Processo.exe\"}]}",release);
            MethodInfo url=typeof(Updater).GetMethod("AssetUrl",BindingFlags.Static|BindingFlags.NonPublic);
            string result=(string)url.Invoke(null,new object[]{data,"Monitora_Processo.exe"});
            if(!result.EndsWith("/v1.0.1/Monitora_Processo.exe")) throw new Exception("URL inválida.");
            try
            {
                url.Invoke(null,new object[]{data,"outro.exe"});
                throw new Exception("Arquivo desconhecido aceito.");
            }
            catch(TargetInvocationException) {}
            Console.WriteLine("Testes do atualizador passaram.");
            return 0;
        }
        catch(Exception error) { Console.Error.WriteLine(error); return 1; }
    }
}
