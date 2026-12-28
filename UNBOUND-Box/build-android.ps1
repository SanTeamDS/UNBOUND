[CmdletBinding()]
param(
    [string]$Godot = 'D:\Tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe',
    [string]$Sdk = "$HOME\AppData\Local\Android\Sdk",
    [string]$Jdk = $env:JAVA_HOME,
    [string]$Templates = "$env:APPDATA\Godot\export_templates\4.7.2.stable",
    [string]$DebugKey = "$HOME\.android\debug.keystore"
)
$ErrorActionPreference = 'Stop'
$tools = Get-ChildItem "$Sdk/build-tools" -Directory |
    Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1 -ExpandProperty FullName
foreach ($file in @($Godot, ($Godot -replace '_console.exe$', '.exe'), "$Jdk/bin/java.exe",
    "$Templates/android_debug.apk", $DebugKey, "$tools/lib/apksigner.jar", "$tools/zipalign.exe", "$tools/aapt2.exe")) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $file" }
}
$cache = Join-Path $PSScriptRoot '.godot/box-build'
$profile = Join-Path $cache 'profile'
$editor = Join-Path $profile 'editor_data'
$templateDir = Join-Path $editor 'export_templates/4.7.2.stable'
$out = Join-Path (Split-Path $PSScriptRoot -Parent) 'build/UNBOUND-Box.apk'
New-Item -ItemType Directory -Force -Path $profile,$templateDir,(Split-Path $out -Parent) | Out-Null
$engine = $Godot -replace '_console.exe$', '.exe'
Copy-Item $engine,$Godot -Destination $profile -Force
New-Item -ItemType File -Force -Path "$profile/_sc_" | Out-Null
Copy-Item "$Templates/android_debug.apk" -Destination $templateDir -Force
@"
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$($Sdk.Replace('\','/'))"
export/android/java_sdk_path = "$($Jdk.Replace('\','/'))"
export/android/debug_keystore = "$($DebugKey.Replace('\','/'))"
export/android/shutdown_adb_on_exit = false
"@ | Set-Content -Encoding utf8 "$editor/editor_settings-4.7.tres"
$oldApp = $env:APPDATA
$oldLocal = $env:LOCALAPPDATA
try {
    $env:APPDATA = "$cache/appdata"
    $env:LOCALAPPDATA = "$cache/localappdata"
    New-Item -ItemType Directory -Force -Path $env:APPDATA,$env:LOCALAPPDATA | Out-Null
    $isolated = Join-Path $profile (Split-Path $Godot -Leaf)
    & $isolated --headless --path $PSScriptRoot --editor --import --quit *> "$cache/import.log"
    if ($LASTEXITCODE -ne 0) { throw "Import failed. See $cache/import.log" }
    & $isolated --headless --path $PSScriptRoot --export-debug Android $out *> "$cache/export.log"
    if ($LASTEXITCODE -ne 0 -or (Select-String "$cache/export.log" -Pattern 'ERROR:' -Quiet)) {
        Get-Content "$cache/export.log" -Tail 35
        throw 'Android export failed'
    }
} finally {
    $env:APPDATA = $oldApp
    $env:LOCALAPPDATA = $oldLocal
}
& "$Jdk/bin/java.exe" -jar "$tools/lib/apksigner.jar" verify --verbose $out
if ($LASTEXITCODE -ne 0) { throw 'Signature verification failed' }
& "$tools/zipalign.exe" -c -P 16 4 $out
if ($LASTEXITCODE -ne 0) { throw 'Alignment verification failed' }
$badging = & "$tools/aapt2.exe" dump badging $out
if ($LASTEXITCODE -ne 0 -or $badging[0] -notmatch "^package: name='org\.teamds\.unbound\.box'") {
    throw 'Unexpected Android package'
}
$badging | Select-String '^(package:|native-code:|sdkVersion:|targetSdkVersion:)'
Get-Item $out | Select-Object FullName,Length
Get-FileHash $out -Algorithm SHA256
