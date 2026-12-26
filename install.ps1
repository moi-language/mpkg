[CmdletBinding()]
param([string]$Prefix = (Join-Path $HOME '.local'), [string]$Compiler = $env:MOIL)
$ErrorActionPreference = 'Stop'
if (!$Compiler) { $Compiler = 'moil.exe' }
$Compiler = (Get-Command $Compiler -CommandType Application).Source
if (![IO.Path]::IsPathRooted($Prefix)) { throw 'Prefix must be absolute' }
$bin = Join-Path $Prefix 'bin'
$dir = Join-Path $Prefix 'libexec\mpkg'
[IO.Directory]::CreateDirectory($bin) | Out-Null
[IO.Directory]::CreateDirectory($dir) | Out-Null
$stage = Join-Path $dir ('.install-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($stage) | Out-Null
Push-Location $PSScriptRoot
try {
    $image = Join-Path $stage 'mpkg.mlbc'
    & $Compiler build Main.moi -o $image
    if ($LASTEXITCODE -or !(Get-Item -LiteralPath $image).Length) { throw 'mpkg build failed' }
    Copy-Item -LiteralPath 'mpkg.ps1' -Destination $stage
    @"
@echo off
setlocal
if not defined MOIL set "MOIL=$Compiler"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File "%~dp0..\libexec\mpkg\mpkg.ps1" %*
exit /b %errorlevel%
"@ | Set-Content -LiteralPath (Join-Path $stage 'mpkg.cmd') -Encoding Default
    foreach ($file in 'mpkg.mlbc','mpkg.ps1','mpkg.cmd') {
        $destination = if ($file -eq 'mpkg.cmd') { $bin } else { $dir }
        Move-Item -LiteralPath (Join-Path $stage $file) -Destination (Join-Path $destination $file) -Force
    }
    Write-Host "Installed mpkg. Add $bin to PATH."
} finally {
    Pop-Location
    Remove-Item -LiteralPath $stage -Recurse -Force
}
