param([string]$OutputDirectory = (Join-Path $PSScriptRoot 'dist'))
$ErrorActionPreference = 'Stop'
$version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'VERSION') -Raw).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'VERSION deve usar major.minor.patch.' }
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) { throw 'Compilador .NET Framework 4 não encontrado.' }
$sma = (& powershell.exe -NoProfile -NonInteractive -Command '[System.Management.Automation.PSObject].Assembly.Location').Trim()
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $sma)) { throw 'Windows PowerShell 5.1 não encontrado.' }
$script = Join-Path $PSScriptRoot 'Monitorar_GourmetSPW_Visual.ps1'
$icon = Join-Path $PSScriptRoot 'Monitora Processo.ico'
$tokens = $null; $errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
[void][IO.Directory]::CreateDirectory($OutputDirectory)
$info = Join-Path ([IO.Path]::GetTempPath()) ('spw-version-' + [guid]::NewGuid().ToString('N') + '.cs')
try {
    [IO.File]::WriteAllText($info, ('using System.Reflection; [assembly: AssemblyVersion("{0}.0")] [assembly: AssemblyFileVersion("{0}.0")] [assembly: AssemblyProduct("Monitora Processo")]' -f $version))
    $exe = Join-Path $OutputDirectory 'Monitora_Processo.exe'
    $arguments = @('/nologo','/target:winexe','/optimize+','/codepage:65001',"/out:$exe","/win32icon:$icon",
        "/resource:$script,MonitorGourmetSPW.ps1","/resource:$icon,MonitorGourmetSPW.ico",
        '/reference:System.Windows.Forms.dll','/reference:System.Web.Extensions.dll',"/reference:$sma",
        (Join-Path $PSScriptRoot 'SpwHost.cs'),(Join-Path $PSScriptRoot 'Updater.cs'),$info)
    & $csc @arguments
    if ($LASTEXITCODE -ne 0) { throw 'Falha na compilação.' }
    $hash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText(($exe + '.sha256'), ($hash + '  Monitora_Processo.exe' + [Environment]::NewLine), [Text.Encoding]::ASCII)
    Write-Host "Versão $version criada em $OutputDirectory"
} finally {
    if (Test-Path -LiteralPath $info) { Remove-Item -LiteralPath $info }
}
