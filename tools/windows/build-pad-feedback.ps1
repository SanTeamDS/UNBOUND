param(
    [string]$Destination = (Join-Path $PSScriptRoot '../../build/pad-feedback-native/UnboundPadFeedback.exe'),
    [string]$SdlDll
)
$ErrorActionPreference = 'Stop'
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$studio = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $studio) { throw 'Visual Studio C++ x64 build tools are required.' }
$destinationPath = [IO.Path]::GetFullPath($Destination)
New-Item -ItemType Directory -Force (Split-Path $destinationPath) | Out-Null
$buildDirectory = Join-Path $PSScriptRoot '../../build/pad-feedback-native'
New-Item -ItemType Directory -Force $buildDirectory | Out-Null
$vcvars = Join-Path $studio 'VC/Auxiliary/Build/vcvars64.bat'
$source = Join-Path $PSScriptRoot 'PadFeedback.cpp'
Push-Location $buildDirectory
try {
    cmd.exe /d /c ('call "{0}" && cl /nologo /std:c++17 /EHsc /O2 /MT "{1}" /link /OUT:"{2}"' -f $vcvars, $source, $destinationPath)
    if ($LASTEXITCODE -ne 0) { throw 'Could not build the Windows gamepad helper.' }
} finally {
    Pop-Location
}
if ($SdlDll) { Copy-Item -LiteralPath $SdlDll -Destination (Join-Path (Split-Path $destinationPath) 'SDL3.dll') -Force }
