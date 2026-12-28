# Checks the protocol code, then builds SpacePro.exe: one file that runs on any 64-bit Windows 10 or 11 PC.
# Needs the .NET 10 SDK: winget install Microsoft.DotNet.SDK.10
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
