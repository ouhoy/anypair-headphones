# Checks the protocol code, then builds SpacePro.exe: one file that runs on any 64-bit Windows 10 or 11 PC.
# Needs the .NET 10 SDK: winget install Microsoft.DotNet.SDK.10
# ".\build.ps1 setup" also makes the installer, Anypair-Headphones-Setup.exe, and a copy of the app with the name people download. That needs Inno Setup: winget install JRSoftware.InnoSetup
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$dotnet = if (Get-Command dotnet -ErrorAction SilentlyContinue) { 'dotnet' } else { "$env:LOCALAPPDATA\Microsoft\dotnet\dotnet.exe" }
# From a WSL folder, the app is built onto the Windows drive, where it can run.
$dist = if ($PSScriptRoot.StartsWith('\\')) { "$env:LOCALAPPDATA\SpaceProBuild\dist" } else { "$PSScriptRoot\dist" }

& $dotnet run --project check
if ($LASTEXITCODE) { exit 1 }
& $dotnet publish SpacePro.csproj -c Release -o $dist --nologo -v quiet
if ($LASTEXITCODE) { exit 1 }
"Built $dist\SpacePro.exe"

if ($args[0] -eq 'setup') {
    $inno = "$env:LOCALAPPDATA\Programs", ${env:ProgramFiles(x86)}, $env:ProgramFiles | ForEach-Object { "$_\Inno Setup 6\ISCC.exe" } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (!$inno) { throw 'Inno Setup 6 is missing: winget install JRSoftware.InnoSetup' }
    & $inno /Qp "/DDist=$dist" setup\setup.iss
    if ($LASTEXITCODE) { exit 1 }
    Copy-Item $dist\SpacePro.exe $dist\Anypair-Headphones.exe
    "Built $dist\Anypair-Headphones-Setup.exe"
}
