$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$test = Join-Path ([IO.Path]::GetTempPath()) ('spw-tests-' + [guid]::NewGuid().ToString('N') + '.exe')
try {
    & $csc /nologo /codepage:65001 /target:exe /reference:System.Windows.Forms.dll /reference:System.Web.Extensions.dll "/out:$test" (Join-Path $PSScriptRoot 'Updater.cs') (Join-Path $PSScriptRoot 'tests\UpdaterTests.cs')
    if ($LASTEXITCODE -ne 0) { throw 'Falha na compilação dos testes.' }
    & $test
    if ($LASTEXITCODE -ne 0) { throw 'Falha nos testes.' }
} finally {
    if (Test-Path -LiteralPath $test) { Remove-Item -LiteralPath $test }
}
