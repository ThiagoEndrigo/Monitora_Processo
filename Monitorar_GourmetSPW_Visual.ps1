Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$nativeCode = @"
using System;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Globalization;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.ComponentModel;

public sealed class ProcItem { public string Name {get;set;} public int Id {get;set;} public DateTime Started {get;set;} public double Cpu {get;set;} public long Working {get;set;} public long Private {get;set;} public int Threads {get;set;} public int Handles {get;set;} public double ReadRate {get;set;} public double WriteRate {get;set;} }
public sealed class ProcSample { public DateTime At {get;set;} public string Pattern {get;set;} public string Error {get;set;} public bool Found {get;set;} public double SystemCpu {get;set;} public double Cpu {get;set;} public long Working {get;set;} public long Private {get;set;} public double WorkingPct {get;set;} public int Threads {get;set;} public int Handles {get;set;} public double ReadRate {get;set;} public double WriteRate {get;set;} public ProcItem[] Items {get;set;} }
public static class MonitorCore {
 [DllImport("shell32.dll", CharSet=CharSet.Unicode)] static extern int SetCurrentProcessExplicitAppUserModelID(string id);
 public static void SetTaskbarIdentity(){SetCurrentProcessExplicitAppUserModelID("ThiagoEndrigo.MonitoraProcesso.SPW");}
 [StructLayout(LayoutKind.Sequential)] struct FT { public uint Lo,Hi; public ulong Value {get{return ((ulong)Hi<<32)|Lo;}} }
 [StructLayout(LayoutKind.Sequential)] struct IOC { public ulong ReadOps,WriteOps,OtherOps,ReadBytes,WriteBytes,OtherBytes; }
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Auto)] class MEM { public uint Length=(uint)Marshal.SizeOf(typeof(MEM)); public uint Load; public ulong Total,Avail,Page,PageAvail,Virtual,VirtualAvail,Extended; }
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetSystemTimes(out FT idle,out FT kernel,out FT user);
 [DllImport("kernel32.dll",CharSet=CharSet.Auto,SetLastError=true)] static extern bool GlobalMemoryStatusEx([In,Out] MEM mem);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetProcessIoCounters(IntPtr handle,out IOC io);
 sealed class Prev { public long Cpu,Read,Write,Stamp; }
 static readonly object gate=new object(),fileGate=new object(); static Dictionary<int,Prev> previous=new Dictionary<int,Prev>(); static System.Threading.Timer timer; static ProcSample latest; static string pattern,path; static int busy; static ulong idlePrev,totalPrev; static bool cpuInit;
 static double SystemCpu(){FT i,k,u;if(!GetSystemTimes(out i,out k,out u))throw new Win32Exception(Marshal.GetLastWin32Error());ulong total=k.Value+u.Value;if(!cpuInit){idlePrev=i.Value;totalPrev=total;cpuInit=true;return 0;}ulong di=i.Value-idlePrev,dt=total-totalPrev;idlePrev=i.Value;totalPrev=total;return dt==0?0:Math.Max(0,Math.Min(100,100.0*(dt-di)/dt));}
 static bool Matches(string name,string pat){string re="^"+Regex.Escape(pat).Replace("\\*",".*").Replace("\\?",".")+"$";return Regex.IsMatch(name,re,RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);}
 public static void Start(string pat,string csv){Stop();lock(gate){pattern=pat;path=csv;latest=null;previous.Clear();cpuInit=false;}EnsureHeader(csv);timer=new System.Threading.Timer(Tick,null,0,500);}
 public static void Stop(){var old=timer;timer=null;if(old!=null)old.Dispose();}
 public static ProcSample Latest(){lock(gate)return latest;}
 public static void Kill(string pat){foreach(Process p in Process.GetProcesses()){try{if(Matches(p.ProcessName,pat))p.Kill();}catch{}finally{try{p.Dispose();}catch{}}}}
 static void Tick(object state){if(Interlocked.Exchange(ref busy,1)!=0)return;try{ProcSample s=Read(pattern);try{Save(s);}catch(Exception ex){s.Error="Erro ao persistir TXT: "+ex.Message;}lock(gate){latest=s;}}catch(Exception ex){ProcSample s=new ProcSample{At=DateTime.Now,Pattern=pattern,Error=ex.ToString(),Items=new ProcItem[0]};try{Save(s);}catch{}lock(gate){latest=s;}}finally{Interlocked.Exchange(ref busy,0);}}
 static ProcSample Read(string pat){DateTime at=DateTime.Now;long stamp=Stopwatch.GetTimestamp();double sys=SystemCpu();MEM mem=new MEM();if(!GlobalMemoryStatusEx(mem))throw new Win32Exception(Marshal.GetLastWin32Error());var matches=new List<Process>();foreach(Process p in Process.GetProcesses()){try{if(Matches(p.ProcessName,pat))matches.Add(p);else p.Dispose();}catch{p.Dispose();}}
  var items=new List<ProcItem>();var active=new HashSet<int>();double cpu=0,rr=0,wr=0;long working=0,priv=0;int threads=0,handles=0;
  try{foreach(Process p in matches){try{int id=p.Id;active.Add(id);long ws=p.WorkingSet64,pr=p.PrivateMemorySize64,ct=p.TotalProcessorTime.Ticks;int th=p.Threads.Count,ha=p.HandleCount;IOC io=new IOC();ulong rb=0,wb=0;try{if(GetProcessIoCounters(p.Handle,out io)){rb=io.ReadBytes;wb=io.WriteBytes;}}catch{}double pc=0,rps=0,wps=0;long ts=Stopwatch.GetTimestamp();lock(gate){Prev old;if(previous.TryGetValue(id,out old)){double sec=(ts-old.Stamp)/(double)Stopwatch.Frequency;if(sec>0){pc=Math.Max(0,Math.Min(100,100.0*((ct-old.Cpu)/(double)TimeSpan.TicksPerSecond)/sec/Environment.ProcessorCount));rps=Math.Max(0,((double)rb-old.Read)/sec);wps=Math.Max(0,((double)wb-old.Write)/sec);}}previous[id]=new Prev{Cpu=ct,Read=(long)rb,Write=(long)wb,Stamp=ts};}DateTime started;try{started=p.StartTime;}catch{started=at;}items.Add(new ProcItem{Name=p.ProcessName,Id=id,Started=started,Cpu=pc,Working=ws,Private=pr,Threads=th,Handles=ha,ReadRate=rps,WriteRate=wps});cpu=Math.Min(100,cpu+pc);working+=ws;priv+=pr;threads+=th;handles+=ha;rr+=rps;wr+=wps;}catch{}}}finally{foreach(Process p in matches){try{p.Dispose();}catch{}}}
  lock(gate){foreach(int id in new List<int>(previous.Keys)){if(!active.Contains(id))previous.Remove(id);}}return new ProcSample{At=at,Pattern=pat,Found=items.Count>0,SystemCpu=sys,Cpu=cpu,Working=working,Private=priv,WorkingPct=mem.Total>0?100.0*working/mem.Total:0,Threads=threads,Handles=handles,ReadRate=rr,WriteRate=wr,Items=items.ToArray()};}
 static string N(double v){return v.ToString("0.###",CultureInfo.InvariantCulture);}
 static string Clean(string v){return (v??"").Replace("\r"," ").Replace("\n"," ").Replace("|","/").Trim();}
 static void EnsureHeader(string f){lock(fileGate){if(!File.Exists(f)||new FileInfo(f).Length==0)File.WriteAllText(f,"Histórico do Monitor de Processos"+Environment.NewLine+"Amostragem: 500 ms | Formato: texto UTF-8"+Environment.NewLine+"Data/hora | Padrão | Processo | PID | CPU % | RAM (MB) | Memória privada (MB) | Threads | Handles | Leitura (MB/s) | Escrita (MB/s) | CPU do PC % | Erro"+Environment.NewLine,new UTF8Encoding(true));}}
 static void Save(ProcSample s){var b=new StringBuilder();string t=s.At.ToString("yyyy-MM-dd HH:mm:ss.fff",CultureInfo.InvariantCulture);string pat=Clean(s.Pattern);if(s.Items==null||s.Items.Length==0)b.Append(t+" | "+pat+" | (nenhum processo correspondente) | - | - | - | - | - | - | - | - | "+N(s.SystemCpu)+" | "+Clean(s.Error)+Environment.NewLine);else foreach(ProcItem p in s.Items)b.Append(t+" | "+pat+" | "+Clean(p.Name)+" | "+p.Id+" | "+N(p.Cpu)+" | "+N(p.Working/1048576.0)+" | "+N(p.Private/1048576.0)+" | "+p.Threads+" | "+p.Handles+" | "+N(p.ReadRate/1048576.0)+" | "+N(p.WriteRate/1048576.0)+" | "+N(s.SystemCpu)+" | "+Clean(s.Error)+Environment.NewLine);byte[] a=new UTF8Encoding(false).GetBytes(b.ToString());lock(fileGate){using(FileStream f=new FileStream(path,FileMode.Append,FileAccess.Write,FileShare.ReadWrite,4096,FileOptions.WriteThrough)){f.Write(a,0,a.Length);f.Flush(true);}}}
}
public sealed class SystemRankItem {
 public string Name {get;set;} public int Id {get;set;} public double Cpu {get;set;} public long Working {get;set;}
}
public sealed class SystemRankSnapshot {
 public DateTime At {get;set;} public bool HasSystemCpu {get;set;} public double SystemCpu {get;set;}
 public double MemoryPct {get;set;} public SystemRankItem[] CpuTop {get;set;} public SystemRankItem[] RamTop {get;set;}
}
public static class SystemRanker {
 [StructLayout(LayoutKind.Sequential)] struct FT { public uint Lo,Hi; public ulong Value {get{return ((ulong)Hi<<32)|Lo;}} }
 [StructLayout(LayoutKind.Sequential)] class MEM {
  public uint Length=(uint)Marshal.SizeOf(typeof(MEM)),Load;
  public ulong Total,Avail,Page,PageAvail,Virtual,VirtualAvail,Extended;
 }
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetSystemTimes(out FT idle,out FT kernel,out FT user);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GlobalMemoryStatusEx([In,Out] MEM mem);
 sealed class Previous { public long Cpu,Start,Stamp; }
 static readonly object gate=new object();
 static Dictionary<int,Previous> previous=new Dictionary<int,Previous>();
 static System.Threading.Timer timer; static SystemRankSnapshot latest; static int generation,busy;
 static ulong idlePrevious,totalPrevious; static bool systemReady;
 public static void Start() {
  lock(gate) {
   if(timer!=null)return;
   previous=new Dictionary<int,Previous>();latest=null;systemReady=false;
   int current=++generation;timer=new System.Threading.Timer(Tick,current,0,2000);
  }
 }
 public static void Stop() {
  System.Threading.Timer old;
  lock(gate){++generation;old=timer;timer=null;}
  if(old!=null)old.Dispose();
 }
 public static SystemRankSnapshot Latest() { lock(gate)return latest; }
 static SystemRankItem[] Top(List<SystemRankItem> items, bool cpu) {
  var sorted=new List<SystemRankItem>(items);
  sorted.Sort(delegate(SystemRankItem a,SystemRankItem b) {
   int cmp=cpu ? b.Cpu.CompareTo(a.Cpu) : b.Working.CompareTo(a.Working);
   return cmp!=0 ? cmp : a.Id.CompareTo(b.Id);
  });
  var result=new List<SystemRankItem>();
  foreach(var item in sorted) {
   if(cpu ? item.Cpu<=0 : item.Working<=0)continue;
   result.Add(item);if(result.Count==5)break;
  }
  return result.ToArray();
 }
 static void Tick(object state) {
  if(Interlocked.Exchange(ref busy,1)!=0)return;
  try {
   int current=(int)state;
   Dictionary<int,Previous> prior; ulong oldIdle,oldTotal;bool ready;
   lock(gate) {
    if(current!=generation)return;
    prior=previous;oldIdle=idlePrevious;oldTotal=totalPrevious;ready=systemReady;
   }
   DateTime at=DateTime.Now;FT idle,kernel,user;bool gotSystem=GetSystemTimes(out idle,out kernel,out user);
   ulong total=gotSystem ? kernel.Value+user.Value : 0;
   double systemCpu=0;bool cpuReady=false;
   if(gotSystem && ready && total>oldTotal && idle.Value>=oldIdle) {
    ulong delta=total-oldTotal, idleDelta=idle.Value-oldIdle;
    systemCpu=Math.Max(0,Math.Min(100,100.0*(1-(double)idleDelta/delta)));cpuReady=true;
   }
   MEM mem=new MEM();bool gotMemory=GlobalMemoryStatusEx(mem);
   var next=new Dictionary<int,Previous>();var items=new List<SystemRankItem>();
   foreach(Process process in Process.GetProcesses()) {
    try {
     int id=process.Id;string name=process.ProcessName;long working=0;double cpu=0;
     try{working=process.WorkingSet64;}catch{}
     try {
      long cpuTicks=process.TotalProcessorTime.Ticks;
      long start=0;try{start=process.StartTime.ToUniversalTime().Ticks;}catch{}
      long stamp=Stopwatch.GetTimestamp();Previous old;
      if(prior.TryGetValue(id,out old) && old.Start==start && cpuTicks>=old.Cpu && stamp>old.Stamp) {
       double seconds=(stamp-old.Stamp)/(double)Stopwatch.Frequency;
       cpu=Math.Max(0,Math.Min(100,100.0*(cpuTicks-old.Cpu)/TimeSpan.TicksPerSecond/seconds/Environment.ProcessorCount));
      }
      next[id]=new Previous{Cpu=cpuTicks,Start=start,Stamp=stamp};
     }catch{}
     if(working>0 || cpu>0)items.Add(new SystemRankItem{Name=name,Id=id,Cpu=cpu,Working=working});
    }catch{}finally{process.Dispose();}
   }
   var snapshot=new SystemRankSnapshot{At=at,HasSystemCpu=cpuReady,SystemCpu=systemCpu,
    MemoryPct=gotMemory ? (double)mem.Load : -1.0,CpuTop=Top(items,true),RamTop=Top(items,false)};
   lock(gate) {
    if(current!=generation)return;
    previous=next;idlePrevious=idle.Value;totalPrevious=total;systemReady=gotSystem;latest=snapshot;
   }
  }catch{}finally{Interlocked.Exchange(ref busy,0);}
 }
}
"@
Add-Type -TypeDefinition $nativeCode -Language CSharp -ErrorAction Stop
[MonitorCore]::SetTaskbarIdentity()

$script:Base=if($env:MONITOR_GOURMET_BASE){$env:MONITOR_GOURMET_BASE}else{$PSScriptRoot};$script:Pattern='GourmetSPW*';$script:Applied=$null;$script:LogPath=Join-Path $script:Base 'Monitor_GourmetSPW.log';$script:History=Join-Path $script:Base ('Monitor_History_{0}.txt' -f (Get-Date -Format yyyyMMdd))
$script:Monitoring=$false;$script:Stopped=$false;$script:Sessions=@{};$script:ConcurrentPeak=@{Count=0;At=$null;Cpu=0;Working=0;WorkingPct=0};$script:Alerts=@{};$script:Rows=New-Object System.Collections.ArrayList;$script:LastTicks=0;$script:LastError=$null
$script:Peaks=@{CPU=@{V=0;T=$null};Working=@{V=0;T=$null};Private=@{V=0;T=$null};Threads=@{V=0;T=$null};Handles=@{V=0;T=$null};Read=@{V=0;T=$null};Write=@{V=0;T=$null}};$script:PrivateSince=$null;$script:PrivateLongest=[TimeSpan]::Zero;$script:KillCpuSince=$null;$script:KillMemSince=$null
function Log([string]$m) {
    $m = $m -replace '[\r\n]+',' '
    $line = (Get-Date -Format 'dd/MM/yyyy HH:mm:ss.fff') + ' | ' + $m
    $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($line + [Environment]::NewLine)
    $f = [System.IO.File]::Open($script:LogPath,[System.IO.FileMode]::Append,[System.IO.FileAccess]::Write,[System.IO.FileShare]::ReadWrite)
    try { $f.Write($bytes,0,$bytes.Length); $f.Flush($true) } finally { $f.Dispose() }
    $script:LogBox.AppendText($line + [Environment]::NewLine); $script:LogBox.SelectionStart = $script:LogBox.TextLength; $script:LogBox.ScrollToCaret()
}
function Dur([TimeSpan]$d){'{0:00}:{1:00}:{2:00}' -f [Math]::Floor($d.TotalHours),$d.Minutes,$d.Seconds}
function Finish-Alerts([string]$reason,[datetime]$at){foreach($key in @($script:Alerts.Keys)){$peak=$script:Alerts[$key];Log ("PICO FINALIZADO ({0}): {1}; máximo {2:N1} {3} às {4}; começou às {5}; duração {6}" -f $reason,$key,$peak.Maximum,$peak.Unit,$peak.PeakAt.ToString('dd/MM/yyyy HH:mm:ss.fff'),$peak.Start.ToString('dd/MM/yyyy HH:mm:ss.fff'),(Dur ($at-$peak.Start)));$script:Alerts.Remove($key)}}
function Clear-Stats{$script:Sessions=@{};$script:ConcurrentPeak=@{Count=0;At=$null;Cpu=0;Working=0;WorkingPct=0};$script:SessionGrid.Rows.Clear();[void]$script:Graph.Clear();foreach($k in $script:Peaks.Keys){$script:Peaks[$k]=@{V=0;T=$null}};$script:PrivateSince=$null;$script:PrivateLongest=[TimeSpan]::Zero;$script:Alerts=@{}}
function Set-SessionRowVisibility($row){
    $mode=$script:SessionFilter.SelectedItem
    $state=[string]$row.Cells['State'].Value
    $show=($mode -eq 'Ambos' -or ($mode -eq 'Abertos' -and $state -eq 'ABERTO') -or ($mode -eq 'Fechados' -and $state -eq 'FECHADO'))
    if($row.Visible -eq $show){return}
    $grid=$script:SessionGrid
    if(-not $show -and $grid.CurrentCell -and $grid.CurrentCell.OwningRow -eq $row){$grid.CurrentCell=$null}
    $row.Visible=$show
}
function Apply-SessionFilter{
    $grid=$script:SessionGrid
    $grid.SuspendLayout()
    try{
        for($i=0;$i -lt $grid.Rows.Count;$i++){Set-SessionRowVisibility $grid.Rows[$i]}
    }finally{$grid.ResumeLayout()}
}
function Update-Sample($s) {
    $t = $s.At
    $openCount=[int]$s.Items.Count
    if($openCount -gt $script:ConcurrentPeak.Count){
        $script:ConcurrentPeak=@{Count=$openCount;At=$t;Cpu=[double]$s.Cpu;Working=[double]$s.Working;WorkingPct=[double]$s.WorkingPct}
        if($openCount -gt 0){Log ("RECORDE SIMULTÂNEO: {0} processo(s) abertos às {1}" -f $openCount,$t.ToString('dd/MM/yyyy HH:mm:ss.fff'))}
    }
    $simultaneousAt=if($script:ConcurrentPeak.At){$script:ConcurrentPeak.At.ToString('dd/MM/yyyy HH:mm:ss.fff')}else{'--'}
    $script:OpenValue.Text=[string]$openCount
    $script:OpenValue.ForeColor=if($openCount -gt 0){[System.Drawing.Color]::ForestGreen}else{[System.Drawing.Color]::DarkSlateBlue}
    $script:RecordValue.Text=if($script:ConcurrentPeak.At){[string]$script:ConcurrentPeak.Count}else{'—'}
    $script:RecordTime.Text=$simultaneousAt
    $culture=[Globalization.CultureInfo]::GetCultureInfo('pt-BR')
    $script:OpenCpu.Text=[string]::Format($culture,'{0:N1}%',$s.Cpu)
    $script:OpenRam.Text=[string]::Format($culture,'{0:N0} MB ({1:N1}%)',($s.Working/1MB),$s.WorkingPct)
    if($script:ConcurrentPeak.At){
        $script:RecordCpu.Text=[string]::Format($culture,'{0:N1}%',$script:ConcurrentPeak.Cpu)
        $script:RecordRam.Text=[string]::Format($culture,'{0:N0} MB ({1:N1}%)',($script:ConcurrentPeak.Working/1MB),$script:ConcurrentPeak.WorkingPct)
    }else{
        $script:RecordCpu.Text='—';$script:RecordRam.Text='—'
    }
    $script:NowLine.Text=[string]::Format($culture,'CPU geral do PC: {0:N1}%',$s.SystemCpu)
    $metrics = @{ CPU=[double]$s.Cpu; Working=[double]($s.Working/1MB); Private=[double]($s.Private/1MB); Threads=[double]$s.Threads; Handles=[double]$s.Handles; Read=[double]($s.ReadRate/1MB); Write=[double]($s.WriteRate/1MB) }
    foreach($key in $metrics.Keys){if($metrics[$key] -gt $script:Peaks[$key].V){$script:Peaks[$key].V=$metrics[$key];$script:Peaks[$key].T=$t}}
    $privateMb=$s.Private/1MB;if($privateMb -ge 2048){if($null -eq $script:PrivateSince){$script:PrivateSince=$t};$d=$t-$script:PrivateSince;if($d -gt $script:PrivateLongest){$script:PrivateLongest=$d}}else{$script:PrivateSince=$null}
    $cpuAt=if($script:Peaks.CPU.T){$script:Peaks.CPU.T.ToString('dd/MM/yyyy HH:mm:ss.fff')}else{'--'}
    $wsAt=if($script:Peaks.Working.T){$script:Peaks.Working.T.ToString('dd/MM/yyyy HH:mm:ss.fff')}else{'--'}
    $privateAt=if($script:Peaks.Private.T){$script:Peaks.Private.T.ToString('dd/MM/yyyy HH:mm:ss.fff')}else{'--'}
    $script:PeakLine1.Text=('PICO MÁXIMO DA SESSÃO | CPU do grupo: {0:N1}% às {1} | RAM em uso: {2:N0} MB às {3}' -f $script:Peaks.CPU.V,$cpuAt,$script:Peaks.Working.V,$wsAt)
    $script:PeakLine2.Text=('Pico de memória privada: {0:N0} MB às {1}' -f $script:Peaks.Private.V,$privateAt)
    $wsAt=if($script:Peaks.Working.T){$script:Peaks.Working.T.ToString('HH:mm:ss.fff')}else{'--'}
    $active=@{}
    foreach($p in $s.Items){
        $id=[string]$p.Id;$active[$id]=$true;$session=$script:Sessions[$id]
        if(-not $session -or $session.Closed){
            $ix=$script:SessionGrid.Rows.Add($p.Name,$p.Id,$p.Started.ToString('dd/MM/yyyy HH:mm:ss'),'-','00:00:00','0','0','ABERTO')
            $row=$script:SessionGrid.Rows[$ix];$row.Cells['State'].Style.ForeColor=[System.Drawing.Color]::ForestGreen;$session=@{Name=$p.Name;Id=$p.Id;Started=$p.Started;Closed=$false;Row=$row};$script:Sessions[$id]=$session;Set-SessionRowVisibility $row
            Log ("PROCESSO ABERTO: {0}; PID {1}; {2}" -f $p.Name,$p.Id,$p.Started.ToString('dd/MM/yyyy HH:mm:ss.fff'))
        }
        $r=$session.Row;$r.Cells['CPU'].Value=('{0:N1}' -f $p.Cpu);$r.Cells['WS'].Value=('{0:N0}' -f ($p.Working/1MB));$r.Cells['Dur'].Value=Dur ($t-$session.Started)
    }
    foreach($id in @($script:Sessions.Keys)){$x=$script:Sessions[$id];if(-not $x.Closed -and -not $active.ContainsKey([string]$id)){$x.Closed=$true;$x.Row.Cells['Closed'].Value=$t.ToString('dd/MM/yyyy HH:mm:ss');$x.Row.Cells['Dur'].Value=Dur ($t-$x.Started);$x.Row.Cells['State'].Value='FECHADO';$x.Row.Cells['State'].Style.ForeColor=[System.Drawing.Color]::DimGray;Set-SessionRowVisibility $x.Row;Log ("PROCESSO FECHADO: {0}; PID {1}; duração {2}" -f $x.Name,$x.Id,(Dur ($t-$x.Started)))}}
    $script:SessionGrid.Sort($script:SessionGrid.Columns['Opened'],[System.ComponentModel.ListSortDirection]::Descending)
    [void]$script:Graph.Add([pscustomobject]@{At=$t;Cpu=$s.Cpu;Private=($s.Private/1MB)});while($script:Graph.Count -gt 240){$script:Graph.RemoveAt(0)};$script:CpuChart.Invalidate();$script:MemChart.Invalidate()
    $checks=@(
      @{Name='CPU do grupo >=80%';Active=($s.Cpu -ge 80);Value=[double]$s.Cpu;Unit='%'},
      @{Name='Memória privada >=2048 MB';Active=($privateMb -ge 2048);Value=[double]$privateMb;Unit='MB'},
      @{Name='RAM do grupo >=80%';Active=($s.WorkingPct -ge 80);Value=[double]$s.WorkingPct;Unit='% da RAM'},
      @{Name='Threads >=1000';Active=($s.Threads -ge 1000);Value=[double]$s.Threads;Unit='threads'},
      @{Name='Leitura/escrita >=100 MB/s';Active=((($s.ReadRate+$s.WriteRate)/1MB) -ge 100);Value=[double](($s.ReadRate+$s.WriteRate)/1MB);Unit='MB/s'}
    )
    foreach($check in $checks){
      $key=[string]$check.Name;$value=[double]$check.Value
      if($check.Active -and -not $script:Alerts.ContainsKey($key)){
        $script:Alerts[$key]=@{Start=$t;Maximum=$value;PeakAt=$t;Unit=$check.Unit}
        Log ("PICO INICIADO: {0}; passou do limite às {1}; valor inicial {2:N1} {3}" -f $key,$t.ToString('dd/MM/yyyy HH:mm:ss.fff'),$value,$check.Unit)
        if($key -in @('CPU do grupo >=80%','RAM do grupo >=80%','Memória privada >=2048 MB')){
            Log ("CONSUMIDORES DA MÁQUINA: "+(Get-MachineConsumersText ([SystemRanker]::Latest())))
        }
      }elseif($check.Active){
        if($value -gt $script:Alerts[$key].Maximum){$script:Alerts[$key].Maximum=$value;$script:Alerts[$key].PeakAt=$t}
      }elseif($script:Alerts.ContainsKey($key)){
        $peak=$script:Alerts[$key]
        Log ("PICO REGISTRADO: {0}; máximo {1:N1} {2} às {3}; começou às {4}; duração {5}" -f $key,$peak.Maximum,$peak.Unit,$peak.PeakAt.ToString('dd/MM/yyyy HH:mm:ss.fff'),$peak.Start.ToString('dd/MM/yyyy HH:mm:ss.fff'),(Dur ($t-$peak.Start)))
        $script:Alerts.Remove($key)
      }
    }
    $script:StatusLabel.Text=if($s.Error){'ERRO: '+$s.Error}elseif($s.Found){'Monitorando '+$script:Pattern+' | '+$s.Items.Count+' processo(s) | TXT salvo a cada 500 ms'}else{'Aguardando processo: '+$script:Pattern}
    $script:StatusLabel.ForeColor=if($s.Error){[System.Drawing.Color]::Firebrick}elseif($s.Found){[System.Drawing.Color]::ForestGreen}else{[System.Drawing.Color]::DarkSlateBlue}
    if($script:Alerts.Count -gt 0){$script:StatusLabel.Text='ALERTA: '+(($script:Alerts.Keys|Sort-Object)-join ', ');$script:StatusLabel.ForeColor=[System.Drawing.Color]::DarkOrange}
    $cpuKill=$s.Found -and ($s.SystemCpu -ge 100);$memKill=$s.Found -and ($s.WorkingPct -ge 80)
    if($cpuKill){if($null -eq $script:KillCpuSince){$script:KillCpuSince=$t}}else{$script:KillCpuSince=$null};if($memKill){if($null -eq $script:KillMemSince){$script:KillMemSince=$t}}else{$script:KillMemSince=$null}
    $kill=($script:KillCpuSince -and (($t-$script:KillCpuSince).TotalSeconds -ge 30))-or($script:KillMemSince -and (($t-$script:KillMemSince).TotalSeconds -ge 30))
    if($kill -and $s.Found){Finish-Alerts 'encerramento automático' $t;Log ('ENCERRAMENTO AUTOMÁTICO por limite sustentado; '+$script:Pattern);[MonitorCore]::Stop();[MonitorCore]::Kill($script:Pattern);$script:Monitoring=$false;$script:UiTimer.Stop();$script:StartButton.Enabled=$true;$script:StopButton.Enabled=$false;$script:PatternBox.Enabled=$true;$script:StatusLabel.Text='Processos encerrados pelo limite';$script:StatusLabel.ForeColor=[System.Drawing.Color]::Firebrick}
}

$displayVersion=$env:MONITORA_VERSION
if($displayVersion -notmatch '^\d+\.\d+\.\d+$'){
    $versionFile=Join-Path $script:Base 'VERSION'
    $displayVersion=if(Test-Path -LiteralPath $versionFile){(Get-Content -LiteralPath $versionFile -Raw).Trim()}else{'local'}
}
$form=New-Object System.Windows.Forms.Form;$form.Text="Monitora Processo v$displayVersion";$area=[System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea;$form.Size=New-Object System.Drawing.Size([Math]::Min(1200,$area.Width),[Math]::Min(900,$area.Height));$form.MinimumSize=New-Object System.Drawing.Size(820,650);$form.StartPosition='CenterScreen';$form.Font=New-Object System.Drawing.Font('Segoe UI',9);$form.AutoScaleMode='None';$form.BackColor=[System.Drawing.Color]::FromArgb(246,248,251)
$icon=if($env:MONITOR_GOURMET_ICON -and (Test-Path $env:MONITOR_GOURMET_ICON)){$env:MONITOR_GOURMET_ICON}else{Join-Path $script:Base 'Monitora Processo.ico'};if(Test-Path $icon){$form.Icon=[System.Drawing.Icon]::new($icon);$form.ShowIcon=$true;$form.ShowInTaskbar=$true}
$title=New-Object System.Windows.Forms.Label;$title.Text="Monitora Processo v$displayVersion";$title.Font=New-Object System.Drawing.Font('Segoe UI',16,[System.Drawing.FontStyle]::Bold);$title.Location=New-Object System.Drawing.Point(24,12);$title.Size=New-Object System.Drawing.Size(340,38);$title.AutoSize=$false;$title.TextAlign='MiddleLeft';$title.ForeColor=[System.Drawing.Color]::FromArgb(32,43,58);$form.Controls.Add($title)
$label=New-Object System.Windows.Forms.Label;$label.Text='Processo / padrão:';$label.Location=New-Object System.Drawing.Point(610,22);$label.Size=New-Object System.Drawing.Size(125,28);$label.TextAlign='MiddleLeft';$form.Controls.Add($label)
$script:PatternBox=New-Object System.Windows.Forms.TextBox;$script:PatternBox.Text=$script:Pattern;$script:PatternBox.Location=New-Object System.Drawing.Point(735,22);$script:PatternBox.Size=New-Object System.Drawing.Size(405,28);$script:PatternBox.BorderStyle='FixedSingle';$tip=New-Object System.Windows.Forms.ToolTip;$tip.SetToolTip($script:PatternBox,'Use * para corresponder a vários processos, por exemplo GourmetSPW*.');$form.Controls.Add($script:PatternBox)
$card=New-Object System.Windows.Forms.Panel;$card.Location=New-Object System.Drawing.Point(24,62);$card.Size=New-Object System.Drawing.Size(1120,54);$card.BackColor=[System.Drawing.Color]::White;$card.BorderStyle='FixedSingle';$form.Controls.Add($card)
$script:StatusLabel=New-Object System.Windows.Forms.Label;$script:StatusLabel.Text='Informe o processo e inicie a coleta.';$script:StatusLabel.Location=New-Object System.Drawing.Point(16,11);$script:StatusLabel.Size=New-Object System.Drawing.Size(1088,30);$script:StatusLabel.TextAlign='MiddleLeft';$script:StatusLabel.Font=New-Object System.Drawing.Font('Segoe UI',11,[System.Drawing.FontStyle]::Bold);$card.Controls.Add($script:StatusLabel)
$summary=New-Object System.Windows.Forms.TableLayoutPanel
$summary.Location=New-Object System.Drawing.Point(24,120);$summary.Size=New-Object System.Drawing.Size(900,78)
$summary.ColumnCount=5;$summary.RowCount=3;$summary.CellBorderStyle='Single';$summary.BackColor=[System.Drawing.Color]::White
foreach($pct in @(24,12,14,24,26)){$style=New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent,$pct);[void]$summary.ColumnStyles.Add($style)}
foreach($pct in @(28,36,36)){$style=New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent,$pct);[void]$summary.RowStyles.Add($style)}
function Add-SummaryCell([string]$value,[int]$column,[int]$row){
    $cell=New-Object System.Windows.Forms.Label;$cell.Text=$value;$cell.Dock='Fill';$cell.TextAlign='MiddleLeft';$cell.Padding=New-Object System.Windows.Forms.Padding(8,0,0,0)
    $cell.BackColor=if($row -eq 0){[System.Drawing.Color]::FromArgb(232,238,245)}else{[System.Drawing.Color]::White}
    if($row -eq 0 -or $column -eq 1){$cell.Font=New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold)}
    $summary.Controls.Add($cell,$column,$row);return $cell
}
[void](Add-SummaryCell 'Indicador' 0 0);[void](Add-SummaryCell 'Processos' 1 0);[void](Add-SummaryCell 'CPU monitorada' 2 0);[void](Add-SummaryCell 'RAM monitorada' 3 0);[void](Add-SummaryCell 'Horário do recorde' 4 0)
[void](Add-SummaryCell 'Abertos agora' 0 1);$script:OpenValue=Add-SummaryCell '—' 1 1;$script:OpenCpu=Add-SummaryCell '—' 2 1;$script:OpenRam=Add-SummaryCell '—' 3 1;[void](Add-SummaryCell '—' 4 1)
[void](Add-SummaryCell 'Recorde simultâneo' 0 2);$script:RecordValue=Add-SummaryCell '—' 1 2;$script:RecordCpu=Add-SummaryCell '—' 2 2;$script:RecordRam=Add-SummaryCell '—' 3 2;$script:RecordTime=Add-SummaryCell '—' 4 2
$form.Controls.Add($summary)
$script:NowLine=New-Object System.Windows.Forms.Label;$script:NowLine.Text='CPU e RAM: aguardando amostras';$script:NowLine.Location=New-Object System.Drawing.Point(24,202);$script:NowLine.Size=New-Object System.Drawing.Size(1120,24);$form.Controls.Add($script:NowLine)
$script:PeakLine1=New-Object System.Windows.Forms.Label;$script:PeakLine1.Text='Picos: aguardando amostras';$script:PeakLine1.Location=New-Object System.Drawing.Point(24,226);$script:PeakLine1.Size=New-Object System.Drawing.Size(1120,22);$form.Controls.Add($script:PeakLine1)
$script:PeakLine2=New-Object System.Windows.Forms.Label;$script:PeakLine2.Text='Picos da sessão: aguardando amostras';$script:PeakLine2.Location=New-Object System.Drawing.Point(24,248);$script:PeakLine2.Size=New-Object System.Drawing.Size(1120,22);$script:PeakLine2.ForeColor=[System.Drawing.Color]::FromArgb(65,79,96);$form.Controls.Add($script:PeakLine2)
$cpuTitle=New-Object System.Windows.Forms.Label;$cpuTitle.Text='CPU do grupo (%) - últimos 120 segundos';$cpuTitle.Location=New-Object System.Drawing.Point(24,276);$cpuTitle.Size=New-Object System.Drawing.Size(540,20);$form.Controls.Add($cpuTitle)
$memTitle=New-Object System.Windows.Forms.Label;$memTitle.Text='Memória privada (MB) - últimos 120 segundos';$memTitle.Location=New-Object System.Drawing.Point(584,276);$memTitle.Size=New-Object System.Drawing.Size(560,20);$form.Controls.Add($memTitle)
$script:CpuChart=New-Object System.Windows.Forms.Panel;$script:CpuChart.Location=New-Object System.Drawing.Point(24,300);$script:CpuChart.Size=New-Object System.Drawing.Size(540,128);$script:CpuChart.BackColor=[System.Drawing.Color]::White;$script:CpuChart.BorderStyle='FixedSingle';$form.Controls.Add($script:CpuChart)
$script:MemChart=New-Object System.Windows.Forms.Panel;$script:MemChart.Location=New-Object System.Drawing.Point(584,300);$script:MemChart.Size=New-Object System.Drawing.Size(560,128);$script:MemChart.BackColor=[System.Drawing.Color]::White;$script:MemChart.BorderStyle='FixedSingle';$form.Controls.Add($script:MemChart)
$sessionTitle=New-Object System.Windows.Forms.Label;$sessionTitle.Text='Processos por abertura (mais recentes primeiro)';$sessionTitle.Location=New-Object System.Drawing.Point(24,436);$sessionTitle.Size=New-Object System.Drawing.Size(1120,20);$sessionTitle.Font=New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Bold);$form.Controls.Add($sessionTitle)
$script:SessionGrid=New-Object System.Windows.Forms.DataGridView;$script:SessionGrid.Location=New-Object System.Drawing.Point(24,462);$script:SessionGrid.Size=New-Object System.Drawing.Size(1120,330);$script:SessionGrid.ReadOnly=$true;$script:SessionGrid.AllowUserToAddRows=$false;$script:SessionGrid.AllowUserToDeleteRows=$false;$script:SessionGrid.RowHeadersVisible=$false;$script:SessionGrid.SelectionMode='FullRowSelect';$script:SessionGrid.AutoSizeColumnsMode='Fill';$script:SessionGrid.ScrollBars='Both';$script:SessionGrid.BackgroundColor=[System.Drawing.Color]::White;$script:SessionGrid.EnableHeadersVisualStyles=$false;$script:SessionGrid.ColumnHeadersDefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(232,238,245);$script:SessionGrid.ColumnHeadersDefaultCellStyle.ForeColor=[System.Drawing.Color]::FromArgb(32,43,58);$script:SessionGrid.ColumnHeadersDefaultCellStyle.Font=New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold);$script:SessionGrid.ColumnHeadersHeight=30;$script:SessionGrid.RowTemplate.Height=28;$script:SessionGrid.AlternatingRowsDefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(246,249,252);$script:SessionGrid.DefaultCellStyle.SelectionBackColor=[System.Drawing.Color]::FromArgb(215,231,250);$script:SessionGrid.DefaultCellStyle.SelectionForeColor=[System.Drawing.Color]::FromArgb(24,38,54);$script:SessionGrid.GridColor=[System.Drawing.Color]::FromArgb(225,230,237)
$cols=@(@('Processo','Processo',170),@('PID','PID',55),@('Opened','Aberto em',135),@('Closed','Fechado em',135),@('Dur','Duração',80),@('CPU','CPU %',65),@('WS','RAM MB',85),@('State','Estado',90));foreach($c in $cols){$col=New-Object System.Windows.Forms.DataGridViewTextBoxColumn;$col.Name=$c[0];$col.HeaderText=$c[1];$col.Width=$c[2];$col.FillWeight=$c[2];$col.MinimumWidth=45;$script:SessionGrid.Columns.Add($col)|Out-Null};$form.Controls.Add($script:SessionGrid);$script:SessionGrid.Columns['Opened'].SortMode='Programmatic'
$logTitle=New-Object System.Windows.Forms.Label;$logTitle.Text='Alertas e picos: horário, máximo e duração';$logTitle.Location=New-Object System.Drawing.Point(24,750);$logTitle.Size=New-Object System.Drawing.Size(500,20);$form.Controls.Add($logTitle)
$script:LogBox=New-Object System.Windows.Forms.TextBox;$script:LogBox.Location=New-Object System.Drawing.Point(24,772);$script:LogBox.Size=New-Object System.Drawing.Size(1120,70);$script:LogBox.Multiline=$true;$script:LogBox.ReadOnly=$true;$script:LogBox.ScrollBars='Vertical';$script:LogBox.BackColor=[System.Drawing.Color]::White;$form.Controls.Add($script:LogBox)
$script:StartButton=New-Object System.Windows.Forms.Button;$script:StartButton.Text='Iniciar monitoramento';$script:StartButton.Font=New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold);$script:StartButton.BackColor=[System.Drawing.Color]::FromArgb(232,245,236);$script:StartButton.Location=New-Object System.Drawing.Point(24,858);$script:StartButton.Size=New-Object System.Drawing.Size(220,36);$form.Controls.Add($script:StartButton)
$script:StopButton=New-Object System.Windows.Forms.Button;$script:StopButton.Text='Pausar monitoramento';$script:StopButton.Font=New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold);$script:StopButton.Location=New-Object System.Drawing.Point(254,858);$script:StopButton.Size=New-Object System.Drawing.Size(220,36);$script:StopButton.Enabled=$false;$form.Controls.Add($script:StopButton)
$open=New-Object System.Windows.Forms.Button;$open.Text='Abrir histórico TXT';$open.Font=New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold);$open.Location=New-Object System.Drawing.Point(484,858);$open.Size=New-Object System.Drawing.Size(220,36);$form.Controls.Add($open)
$footer=New-Object System.Windows.Forms.Label;$footer.Text='Coleta 500 ms | Alertas: CPU 80%, privada 2048 MB, threads 1000, I/O 100 MB/s | by Thiago Endrigo';$footer.ForeColor=[System.Drawing.Color]::FromArgb(125,134,148);$footer.Font=New-Object System.Drawing.Font('Segoe UI',8);$footer.TextAlign='MiddleRight';$form.Controls.Add($footer)

$script:MachineForm=$null;$script:MachineWindowTicks=0;$script:MachineLastTicks=0
$script:MachineHighSince=@{};$script:MachineAlerts=@{}
$filterLabel=New-Object System.Windows.Forms.Label
$filterLabel.Text='Exibir';$filterLabel.Size=New-Object System.Drawing.Size(45,24);$filterLabel.TextAlign='MiddleLeft';$form.Controls.Add($filterLabel)
$script:SessionFilter=New-Object System.Windows.Forms.ComboBox
$script:SessionFilter.DropDownStyle='DropDownList';$script:SessionFilter.Size=New-Object System.Drawing.Size(132,25)
$script:SessionFilter.AccessibleName='Filtrar processos por estado'
[void]$script:SessionFilter.Items.AddRange(@('Ambos','Abertos','Fechados'))
$script:SessionFilter.SelectedIndex=0;$form.Controls.Add($script:SessionFilter)
$script:SessionFilter.Add_SelectedIndexChanged({Apply-SessionFilter})
$machineButton=New-Object System.Windows.Forms.Button
$machineButton.Size=New-Object System.Drawing.Size(165,25)
$machineButton.Text='Consumo da máquina';$machineButton.FlatStyle='Flat'
$form.Controls.Add($machineButton)

function Get-MachineConsumersText($snapshot){
    if($null -eq $snapshot){return 'consumo da máquina indisponível'}
    $culture=[Globalization.CultureInfo]::GetCultureInfo('pt-BR')
    $cpu=@(foreach($item in $snapshot.CpuTop){[string]::Format($culture,'{0} (PID {1}, {2:N1}%)',$item.Name,$item.Id,$item.Cpu)}) -join ', '
    $ram=@(foreach($item in $snapshot.RamTop){[string]::Format($culture,'{0} (PID {1}, {2:N0} MB)',$item.Name,$item.Id,($item.Working/1MB))}) -join ', '
    if(-not $cpu){$cpu='indisponível'};if(-not $ram){$ram='indisponível'}
    return "CPU [ $cpu ] | RAM [ $ram ]"
}
function Set-MachineRankList($list,$items,[bool]$cpu){
    $culture=[Globalization.CultureInfo]::GetCultureInfo('pt-BR')
    $list.BeginUpdate()
    try{
        $list.Items.Clear()
        foreach($item in $items){
            $row=New-Object System.Windows.Forms.ListViewItem($item.Name)
            [void]$row.SubItems.Add([string]$item.Id)
            $value=if($cpu){[string]::Format($culture,'{0:N1}%',$item.Cpu)}else{[string]::Format($culture,'{0:N0} MB',($item.Working/1MB))}
            [void]$row.SubItems.Add($value);[void]$list.Items.Add($row)
        }
    }finally{$list.EndUpdate()}
}
function Update-MachineWindow($snapshot){
    if($null -eq $script:MachineForm -or $script:MachineForm.IsDisposed -or
       $script:MachineForm.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized -or
       $snapshot.At.Ticks -eq $script:MachineWindowTicks){return}
    $script:MachineWindowTicks=$snapshot.At.Ticks
    Set-MachineRankList $script:MachineCpuList $snapshot.CpuTop $true
    Set-MachineRankList $script:MachineRamList $snapshot.RamTop $false
    $culture=[Globalization.CultureInfo]::GetCultureInfo('pt-BR')
    $cpu=if($snapshot.HasSystemCpu){[string]::Format($culture,'{0:N1}%',$snapshot.SystemCpu)}else{'aguardando amostra'}
    $ram=if($snapshot.MemoryPct -ge 0){[string]::Format($culture,'{0:N0}%',$snapshot.MemoryPct)}else{'indisponível'}
    $script:MachineStatus.Text="CPU geral do PC: $cpu   |   RAM física em uso: $ram   |   Atualizado às $($snapshot.At.ToString('HH:mm:ss'))"
}
function Open-MachineWindow{
    if($null -ne $script:MachineForm -and -not $script:MachineForm.IsDisposed){
        if($script:MachineForm.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized){$script:MachineForm.WindowState=[System.Windows.Forms.FormWindowState]::Normal}
        $script:MachineForm.Activate();return
    }
    $window=New-Object System.Windows.Forms.Form
    $window.Text='Consumo da máquina';$window.Size=New-Object System.Drawing.Size(930,365)
    $window.MinimumSize=New-Object System.Drawing.Size(760,320);$window.StartPosition='CenterParent'
    $window.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $window.BackColor=[System.Drawing.Color]::FromArgb(246,248,251)
    $script:MachineStatus=New-Object System.Windows.Forms.Label
    $script:MachineStatus.Dock='Top';$script:MachineStatus.Height=34;$script:MachineStatus.Padding=New-Object System.Windows.Forms.Padding(10,0,0,0)
    $script:MachineStatus.TextAlign='MiddleLeft';$script:MachineStatus.Text='Aguardando coleta da máquina'
    $window.Controls.Add($script:MachineStatus)
    $note=New-Object System.Windows.Forms.Label;$note.Dock='Bottom';$note.Height=28;$note.Padding=New-Object System.Windows.Forms.Padding(10,0,0,0)
    $note.Text='Atualização a cada 2 segundos. RAM é o conjunto de trabalho de cada processo.';$note.TextAlign='MiddleLeft';$window.Controls.Add($note)
    $panels=New-Object System.Windows.Forms.TableLayoutPanel
    $panels.Dock='Fill';$panels.Padding=New-Object System.Windows.Forms.Padding(8)
    $panels.ColumnCount=2;$panels.RowCount=1
    foreach($pct in @(50,50)){$style=New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent,$pct);[void]$panels.ColumnStyles.Add($style)}
    foreach($kind in @('CPU','RAM')){
        $group=New-Object System.Windows.Forms.GroupBox;$group.Dock='Fill';$group.Text=if($kind -eq 'CPU'){'Top 5 por CPU'}else{'Top 5 por RAM'}
        $list=New-Object System.Windows.Forms.ListView;$list.Dock='Fill';$list.View='Details';$list.FullRowSelect=$true;$list.HideSelection=$false
        [void]$list.Columns.Add('Processo',180);[void]$list.Columns.Add('PID',65)
        if($kind -eq 'CPU'){[void]$list.Columns.Add('CPU %',85);$script:MachineCpuList=$list}
        else{[void]$list.Columns.Add('RAM MB',95);$script:MachineRamList=$list}
        $group.Controls.Add($list);$column=if($kind -eq 'CPU'){0}else{1}
        $panels.Controls.Add($group,$column,0)
    }
    $window.Controls.Add($panels);$panels.BringToFront()
    $script:MachineForm=$window;$script:MachineWindowTicks=0
    $window.Add_FormClosed({$script:MachineForm=$null;$script:MachineWindowTicks=0})
    $window.Show($form)
    $snapshot=[SystemRanker]::Latest()
    if($null -ne $snapshot){Update-MachineWindow $snapshot}
}
function Update-MachineMonitor{
    $snapshot=[SystemRanker]::Latest()
    if($null -eq $snapshot){return}
    Update-MachineWindow $snapshot
    if($snapshot.At.Ticks -eq $script:MachineLastTicks){return}
    $script:MachineLastTicks=$snapshot.At.Ticks
    $checks=@(
        @{Name='CPU geral do PC >=90%';High=($snapshot.HasSystemCpu -and $snapshot.SystemCpu -ge 90)},
        @{Name='RAM física do PC >=85%';High=($snapshot.MemoryPct -ge 85)}
    )
    foreach($check in $checks){
        $key=$check.Name
        if($check.High){
            if(-not $script:MachineHighSince.ContainsKey($key)){$script:MachineHighSince[$key]=$snapshot.At}
            if(-not $script:MachineAlerts.ContainsKey($key) -and ($snapshot.At-$script:MachineHighSince[$key]).TotalSeconds -ge 10){
                $script:MachineAlerts[$key]=$true
                Log ("ALERTA DA MÁQUINA: {0} por 10 s; {1}" -f $key,(Get-MachineConsumersText $snapshot))
            }
        }else{
            $script:MachineHighSince.Remove($key)
            if($script:MachineAlerts.ContainsKey($key)){
                $script:MachineAlerts.Remove($key)
                Log ("ALERTA DA MÁQUINA FINALIZADO: {0}" -f $key)
            }
        }
    }
}
$machineButton.Add_Click({Open-MachineWindow})
$script:MachineTimer=New-Object System.Windows.Forms.Timer
$script:MachineTimer.Interval=1000
$script:MachineTimer.Add_Tick({Update-MachineMonitor})

$script:Graph=New-Object System.Collections.ArrayList
$script:GraphsVisible=$area.Height -ge 780
$toggle=New-Object System.Windows.Forms.Button
$toggle.Size=New-Object System.Drawing.Size(140,25)
$toggle.FlatStyle='Flat';$toggle.TabStop=$true;$form.Controls.Add($toggle)
function Layout {
    $w=$form.ClientSize.Width;$h=$form.ClientSize.Height;$inner=$w-48
    $px=[Math]::Max(360,$w-380);$label.Left=$px;$script:PatternBox.Left=$px+125
    $script:PatternBox.Width=[Math]::Max(100,$w-$script:PatternBox.Left-24)
    $title.Width=[Math]::Min(330,$px-42);$card.Width=$inner;$script:StatusLabel.Width=$inner-28
    $summary.Width=[Math]::Min(900,$inner);$script:NowLine.Width=$inner
    $script:PeakLine1.Width=$inner;$script:PeakLine2.Width=$inner
    $half=[Math]::Floor(($inner-20)/2)
    $cpuTitle.Visible=$script:GraphsVisible;$memTitle.Visible=$script:GraphsVisible
    $script:CpuChart.Visible=$script:GraphsVisible;$script:MemChart.Visible=$script:GraphsVisible
    $cpuTitle.Left=24;$cpuTitle.Top=276;$cpuTitle.Width=$half
    $memTitle.Left=24+$half+20;$memTitle.Top=276;$memTitle.Width=$half
    $script:CpuChart.Left=24;$script:CpuChart.Top=298;$script:CpuChart.Width=$half;$script:CpuChart.Height=92
    $script:MemChart.Left=$memTitle.Left;$script:MemChart.Top=298;$script:MemChart.Width=$half;$script:MemChart.Height=92
    $sectionTop=if($script:GraphsVisible){400}else{276}
    $sessionTitle.Top=$sectionTop;$sessionTitle.Width=[Math]::Max(100,$w-560)
    $sessionTitle.Text=if($sessionTitle.Width -ge 330){'Processos por abertura (mais recentes primeiro)'}else{'Processos por abertura'}
    $filterLabel.Left=$w-530;$filterLabel.Top=$sectionTop
    $script:SessionFilter.Left=$w-482;$script:SessionFilter.Top=$sectionTop-2
    $machineButton.Left=$w-337;$machineButton.Top=$sectionTop-3
    $toggle.Left=$w-164;$toggle.Top=$sectionTop-3
    $toggle.Text=if($script:GraphsVisible){'Ocultar gráficos'}else{'Mostrar gráficos'}
    $script:SessionGrid.Top=$sectionTop+29;$script:SessionGrid.Width=$inner
    $y=$h-72;$logTitle.Top=$h-145;$script:LogBox.Top=$h-123
    $script:LogBox.Width=$inner;$script:LogBox.Height=43
    $script:SessionGrid.Height=[Math]::Max(30,$logTitle.Top-$script:SessionGrid.Top-8)
    $bw=[Math]::Floor(($inner-20)/3)
    $script:StartButton.Top=$y;$script:StartButton.Left=24;$script:StartButton.Width=$bw
    $script:StopButton.Top=$y;$script:StopButton.Left=24+$bw+10;$script:StopButton.Width=$bw
    $open.Top=$y;$open.Left=24+2*($bw+10);$open.Width=$bw
    $footer.Left=24;$footer.Top=$h-25;$footer.Width=$inner;$footer.Height=18
}
$toggle.Add_Click({$script:GraphsVisible= -not $script:GraphsVisible;Layout})
$script:CompactLayout=$form.ClientSize.Height -lt 720
$form.Add_Resize({
    if($form.WindowState -ne [System.Windows.Forms.FormWindowState]::Minimized){
        $compact=$form.ClientSize.Height -lt 720
        if($compact -ne $script:CompactLayout){
            $script:CompactLayout=$compact
            $script:GraphsVisible= -not $compact
        }
        Layout
    }
});Layout
$script:CpuChart.Add_Paint({param($sender,$e)$g=$e.Graphics;$g.SmoothingMode=[System.Drawing.Drawing2D.SmoothingMode]::AntiAlias;$g.Clear([System.Drawing.Color]::White);$w=$sender.Width;$h=$sender.Height;$l=36;$top=12;$pw=$w-46;$ph=$h-30;$p=New-Object System.Drawing.Pen([System.Drawing.Color]::LightGray);$line=New-Object System.Drawing.Pen([System.Drawing.Color]::RoyalBlue,2);for($i=0;$i -le 4;$i++){$yy=$top+$ph*$i/4;$g.DrawLine($p,[single]$l,[single]$yy,[single]($l+$pw),[single]$yy);$g.DrawString([string](100-25*$i),[System.Drawing.Font]::new('Segoe UI',8),[System.Drawing.Brushes]::Gray,1,[single]($yy-7))};$n=$script:Graph.Count;if($n -gt 1){for($i=1;$i -lt $n;$i++){$x0=$l+$pw*($i-1)/($n-1);$x1=$l+$pw*$i/($n-1);$y0=$top+$ph*(1-[Math]::Min(100,$script:Graph[$i-1].Cpu)/100);$y1=$top+$ph*(1-[Math]::Min(100,$script:Graph[$i].Cpu)/100);$g.DrawLine($line,[single]$x0,[single]$y0,[single]$x1,[single]$y1)}};$p.Dispose();$line.Dispose()})
$script:MemChart.Add_Paint({param($sender,$e)$g=$e.Graphics;$g.SmoothingMode=[System.Drawing.Drawing2D.SmoothingMode]::AntiAlias;$g.Clear([System.Drawing.Color]::White);$w=$sender.Width;$h=$sender.Height;$l=44;$top=12;$pw=$w-54;$ph=$h-30;$max=100.0;foreach($v in $script:Graph){if($v.Private -gt $max){$max=$v.Private}};$max=[Math]::Ceiling($max*1.15/100)*100;$p=New-Object System.Drawing.Pen([System.Drawing.Color]::LightGray);$line=New-Object System.Drawing.Pen([System.Drawing.Color]::SeaGreen,2);for($i=0;$i -le 4;$i++){$yy=$top+$ph*$i/4;$g.DrawLine($p,[single]$l,[single]$yy,[single]($l+$pw),[single]$yy);$g.DrawString(('{0:N0}' -f ($max*(1-$i/4))),[System.Drawing.Font]::new('Segoe UI',8),[System.Drawing.Brushes]::Gray,1,[single]($yy-7))};$n=$script:Graph.Count;if($n -gt 1){for($i=1;$i -lt $n;$i++){$x0=$l+$pw*($i-1)/($n-1);$x1=$l+$pw*$i/($n-1);$y0=$top+$ph*(1-[Math]::Min($max,$script:Graph[$i-1].Private)/$max);$y1=$top+$ph*(1-[Math]::Min($max,$script:Graph[$i].Private)/$max);$g.DrawLine($line,[single]$x0,[single]$y0,[single]$x1,[single]$y1)}};$p.Dispose();$line.Dispose()})

$script:UiTimer=New-Object System.Windows.Forms.Timer;$script:UiTimer.Interval=100
$script:UiTimer.Add_Tick({if(-not $script:Monitoring){return};$s=[MonitorCore]::Latest();if($null -eq $s -or $s.At.Ticks -le $script:LastTicks){return};$script:LastTicks=$s.At.Ticks;if($s.Error){if($s.Error -ne $script:LastError){Log ('ERRO: '+$s.Error);$script:LastError=$s.Error};$script:StatusLabel.Text='Erro na coleta/gravacao; veja o log';return};$script:LastError=$null;Update-Sample $s})
$script:StartButton.Add_Click({$p=$script:PatternBox.Text.Trim();if([string]::IsNullOrWhiteSpace($p) -or $p -match '^\*+$'){[System.Windows.Forms.MessageBox]::Show('Informe um padrao especifico, como GourmetSPW*','Monitora Processo')|Out-Null;return};if($p -ne $script:Applied){$script:Sessions=@{};$script:ConcurrentPeak=@{Count=0;At=$null;Cpu=0;Working=0;WorkingPct=0};$script:SessionGrid.Rows.Clear();[void]$script:Graph.Clear();foreach($k in $script:Peaks.Keys){$script:Peaks[$k]=@{V=0;T=$null}};$script:PrivateSince=$null;$script:PrivateLongest=[TimeSpan]::Zero;$script:Alerts=@{};$script:Applied=$p;Log ('PADRAO '+$p+'; painel reiniciado; histórico anterior mantido.')};$script:Pattern=$p;$script:History=Join-Path $script:Base ('Monitor_History_{0}.txt' -f (Get-Date -Format yyyyMMdd));$script:PatternBox.Enabled=$false;$script:Monitoring=$true;$script:Stopped=$false;$script:PrivateSince=$null;$script:KillCpuSince=$null;$script:KillMemSince=$null;$script:LastTicks=0;$script:LastError=$null;[MonitorCore]::Start($p,$script:History);$script:UiTimer.Start();$script:StartButton.Enabled=$false;$script:StopButton.Enabled=$true;Log ('INICIO coleta 500 ms: '+$p)})
$script:StopButton.Add_Click({Finish-Alerts 'pausa solicitada' (Get-Date);$script:Monitoring=$false;$script:UiTimer.Stop();[MonitorCore]::Stop();$script:PatternBox.Enabled=$true;$script:StartButton.Enabled=$true;$script:StopButton.Enabled=$false;$script:PrivateSince=$null;$script:KillCpuSince=$null;$script:KillMemSince=$null;Log 'PAUSA; edite o padrao e inicie para continuar.'})
$open.Add_Click({if(Test-Path $script:History){Start-Process notepad.exe -ArgumentList ('"'+$script:History+'"')}else{[System.Windows.Forms.MessageBox]::Show('Inicie a coleta para criar o histórico TXT.','Monitora Processo')|Out-Null}})
$form.Add_Shown({
    [SystemRanker]::Start();$script:MachineTimer.Start()
    if('UpdateCleanup' -as [type]){[UpdateCleanup]::Complete()}
    Log 'Pronto. O histórico TXT é atualizado e descarregado em disco a cada amostra de 500 ms.'
})
$form.Add_FormClosed({$script:MachineTimer.Stop();[SystemRanker]::Stop();$script:UiTimer.Stop();[MonitorCore]::Stop()})
[void]$form.ShowDialog()





