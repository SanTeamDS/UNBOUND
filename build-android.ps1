# Run with pwsh -File ./build-android.ps1. No deployment or device commands.
[CmdletBinding()]
param(
    [string]$Godot = 'D:\Tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe',
    [string]$Sdk = "$HOME\AppData\Local\Android\Sdk",
    [string]$Jdk = $env:JAVA_HOME,
    [string]$Templates = "$env:APPDATA\Godot\export_templates\4.7.2.stable",
    [string]$DebugKey = "$HOME\.android\debug.keystore"
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$timer = [Diagnostics.Stopwatch]::StartNew()
$tools = Get-ChildItem "$Sdk/build-tools" -Directory |
    Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1 -ExpandProperty FullName
foreach ($file in @($Godot, "$Jdk/bin/java.exe", "$Templates/android_debug.apk", $DebugKey,
                    "$tools/aapt2.exe", "$tools/lib/apksigner.jar", "$tools/zipalign.exe")) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $file" }
}

$source = "$PSScriptRoot/godot"
$qa = "$source/.godot/opt2"
$stage = "$qa/project-$([guid]::NewGuid().ToString('N'))"
$out = "$PSScriptRoot/build"
New-Item -ItemType Directory -Force -Path $stage,$out | Out-Null
Copy-Item "$source/project.godot","$source/export_presets.cfg" -Destination $stage
Copy-Item "$source/lab","$source/vehicles" -Destination $stage -Recurse -Exclude *.md,*.csv,*.bak,*.tmp
$apk = "$stage/.godot/UNBOUND-debug.apk"
New-Item -ItemType Directory -Force "$stage/.godot" | Out-Null

# Preserve the stock Android artwork until a project icon is supplied.
if (!(Select-String "$stage/project.godot" -Pattern '^config/icon=' -Quiet)) {
    $icons = @{
        main_192x192 = 'icon'
        adaptive_foreground_432x432 = 'icon_foreground'
        adaptive_background_432x432 = 'icon_background'
        adaptive_monochrome_432x432 = 'icon_monochrome'
    }
    $template = [IO.Compression.ZipFile]::OpenRead("$Templates/android_debug.apk")
    try {
        foreach ($key in $icons.Keys) {
            $name = $icons[$key] + '.webp'
            $entry = $template.GetEntry("res/mipmap-xxxhdpi-v4/$name")
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, "$stage/.godot/$name")
            Add-Content "$stage/export_presets.cfg" ('launcher_icons/{0}="res://.godot/{1}"' -f $key,$name)
        }
    } finally { $template.Dispose() }
}

# Use a private editor profile. Reference the existing debug key outside the project.
$oldData = $env:APPDATA
$oldJava = $env:JAVA_HOME
$profileDir = Join-Path ([IO.Path]::GetTempPath()) "unbound-android-$([guid]::NewGuid().ToString('N'))"
try {
    $env:APPDATA = $profileDir
    $env:JAVA_HOME = $Jdk
    $editor = "$profileDir/editor_data"
    $templatesDir = "$editor/export_templates/4.7.2.stable"
    New-Item -ItemType Directory -Force -Path $templatesDir | Out-Null
    $engine = $Godot -replace '_console.exe$', '.exe'
    Copy-Item $engine -Destination $profileDir
    if ($Godot -ne $engine) { Copy-Item $Godot -Destination $profileDir }
    New-Item -ItemType File -Path "$profileDir/_sc_" | Out-Null
    $isolatedGodot = Join-Path $profileDir (Split-Path $Godot -Leaf)
    Copy-Item "$Templates/android_debug.apk" -Destination $templatesDir
    @"
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$($Sdk.Replace('\','/'))"
export/android/java_sdk_path = "$($Jdk.Replace('\','/'))"
export/android/debug_keystore = "$($DebugKey.Replace('\','/'))"
export/android/shutdown_adb_on_exit = false
"@ | Set-Content -Encoding utf8 "$editor/editor_settings-4.7.tres"
    & $isolatedGodot --headless --path $stage --log-file "$qa/export.log" --export-debug Android $apk *> "$qa/console.log"
    $errors = Select-String -Path "$qa/console.log" -Pattern 'ERROR:'
    if ($LASTEXITCODE -ne 0 -or $errors) {
        Get-Content "$qa/console.log" -Tail 30
        throw "Export failed. See $qa/console.log"
    }
} finally {
    $env:APPDATA = $oldData
    $env:JAVA_HOME = $oldJava
    if ((Test-Path -LiteralPath $profileDir) -and (Resolve-Path -LiteralPath $profileDir).Path -eq [IO.Path]::GetFullPath($profileDir) -and
        (Split-Path $profileDir -Leaf) -match '^unbound-android-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $profileDir -Recurse -Force
    }
}

& "$Jdk/bin/java.exe" -jar "$tools/lib/apksigner.jar" verify --verbose --print-certs $apk
if ($LASTEXITCODE) { throw 'Signature verification failed' }
& "$tools/zipalign.exe" -c -P 16 4 $apk
if ($LASTEXITCODE) { throw 'APK alignment failed' }
$badging = & "$tools/aapt2.exe" dump badging $apk
if ($LASTEXITCODE -or $badging[0] -notmatch "^package: name='org\.teamds\.unbound'") { throw 'Wrong package' }
$badging | Select-String '^(package:|native-code:|sdkVersion:|targetSdkVersion:)'
$zip = [IO.Compression.ZipFile]::OpenRead($apk)
try {
    $entries = $zip.Entries.FullName
    $entries | Set-Content "$qa/files.txt"
    $abis = $entries -match '^lib/' | ForEach-Object { $_.Split('/')[1] } | Sort-Object -Unique
    if (($abis -join ',') -ne 'arm64-v8a,x86_64') { throw "Unexpected ABI: $abis" }
    if ($entries -match '^assets/tests/|\.(csv|md|keystore|bak|ps1)$') { throw 'Unexpected files in APK' }
    foreach ($item in @('assets/project.binary','assets/lab/DrivingLab.tscn*','assets/lab/course/TestCourse.tscn*',
        'assets/lab/grid.gdshader','assets/lab/contact.gdshader','assets/lab/daylight.gdshader',
        'assets/vehicles/unbound/view/paint.gdshader','assets/vehicles/unbound/view/rubber.gdshader',
        'assets/vehicles/unbound/view/effects/TireEffects.gdc',
        'assets/vehicles/unbound/view/effects/rubber_trail.gdshader',
        'assets/vehicles/unbound/view/effects/plume.gdshader',
        'assets/vehicles/unbound/audio/VehicleAudio.gdc',
        'assets/lab/camera/DriveCamera.gdc',
        'assets/lab/camera/Mirrors.gdc','assets/lab/lights/RoadLights.gdc',
        'assets/lab/AdaptiveQuality.gdc','assets/lab/weather/Night.gdc',
        'assets/lab/weather/night/StreetLights.gdc','assets/lab/weather/WetRoad.gdc',
        'assets/lab/weather/Rain.gdc','assets/lab/weather/rain/rain.res',
        'assets/lab/weather/rain/wipers.gdshader','assets/vehicles/unbound/view/Cockpit.gdc',
        'assets/.godot/imported/sport97_cabin.glb-*.scn','assets/.godot/imported/sport97_steering.glb-*.scn',
        'assets/vehicles/unbound/core/VehicleController.gdc','assets/vehicles/unbound/core/Wheel.gdc',
        'assets/.godot/exported/*/*-Sport.scn','assets/.godot/exported/*/*-DrivingLab.scn',
        'assets/vehicles/unbound/core/Sport.tscn*','assets/vehicles/unbound/core/DriverInput.tscn*',
        'assets/vehicles/unbound/view/geometry.json*','assets/.godot/imported/sport97.glb-*.scn',
        'assets/.godot/imported/hatch.glb-*.scn','assets/vehicles/unbound/core/Hatch.tres*',
        'assets/.godot/imported/offroad.glb-*.scn','assets/vehicles/unbound/core/Offroad.tres*',
        'lib/arm64-v8a/libgodot_android.so','lib/x86_64/libgodot_android.so')) {
        if (!($entries -like $item)) { throw "Missing APK resource: $item" }
    }
    foreach ($clip in Get-ChildItem "$stage/vehicles/unbound/audio" -Filter *.res) {
        if ($entries -notcontains "assets/vehicles/unbound/audio/$($clip.Name)") {
            throw "Missing vehicle sound: $($clip.Name)"
        }
    }
} finally { $zip.Dispose() }
Copy-Item $apk -Destination $out -Force
$built = Get-Item "$out/UNBOUND-debug.apk"
Write-Output ("{0} | {1:N2} MiB | {2:N1} s" -f $built.FullName, ($built.Length / 1MB), $timer.Elapsed.TotalSeconds)
Get-FileHash $built.FullName | Select-Object -ExpandProperty Hash
