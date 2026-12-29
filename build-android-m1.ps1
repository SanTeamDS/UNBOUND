#requires -Version 7.0
# Local Riverside preview only. No installation, upload or release key.
[CmdletBinding()]
param(
    [string]$Godot = "$PSScriptRoot/build/engine48/Godot_v4.8-stable_win64_console.exe",
    [string]$Templates = "$PSScriptRoot/build/engine48/templates",
    [string]$Sdk = "$HOME/AppData/Local/Android/Sdk",
    [string]$Jdk = $env:JAVA_HOME,
    [switch]$CheckOnly,
    [switch]$CityPreview,
    [switch]$ReleasePreview
)
$ErrorActionPreference = 'Stop'
$source = "$PSScriptRoot/godot"
$package = 'org.teamds.unbound.m1preview'
$scene = 'game/World.tscn'
$label = 'UNBOUND M1 Preview'
$buildName = 'UNBOUND-M1-preview'
$templateName = 'android_debug.apk'
$exportMode = '--export-debug'
if ($ReleasePreview) {
    if ($CityPreview) { throw 'ReleasePreview requires the full World scene' }
    $package = 'org.teamds.unbound.preview060'
    $label = 'UNBOUND 0.6.0 Preview'
    $buildName = 'UNBOUND-0.6.0-preview'
    $templateName = 'android_release.apk'
    $exportMode = '--export-release'
}
$credits = @('game/world/slice_district/SOURCES.md')
$tests = @('integration/DrivingLabTest')
if ($CityPreview) {
    $package = 'org.teamds.unbound.citypreview'
    $scene = 'game/CityPreview.tscn'
    $label = 'UNBOUND City Preview'
    $buildName = 'UNBOUND-City-preview'
    $tests += 'integration/CityPreviewTest'
} else {
    $credits += 'game/player/provenance/credits.txt','game/player/provenance/MOTION_CC0_LICENSE.txt','game/player/provenance/CHARACTER_CREDITS.md'
    $tests += 'migration/character_assets','migration/character_smoke','migration/WorldIntegrationTest'
}
$files = @('project.godot','export_presets.cfg',$scene,'lab/DrivingLab.tscn',
           'vehicles/unbound/view/geometry.json') + $credits
# Read the same pinned runtime digests as the authorized hydrator.
$manifest = Get-Content "$PSScriptRoot/tools/hydrate_m1_native.py" -Raw
$banks = [regex]::Matches($manifest, '"([\w.]+\.(?:res|scn))":\s*\(\d+,\s*"([a-f0-9]{64})"\)')
if ($banks.Count -ne 6) { throw 'Check the M1 asset manifest in tools/hydrate_m1_native.py' }
$hashes = @{
    'vehicles/unbound/view/sport97.glb' = '087299FADABCB5A547D6ADD3DFB2EC7EB5A58C04C0C125B573B3172121BEA64B'
    'vehicles/unbound/view/sport97_geometry.bin' = '44EA31EA66AB2646E5DCDDED7EF4A85E2D8B592825C2092A3D39F9E8ED87F099'
}
if (!$CityPreview) {
    foreach ($bank in $banks) { $hashes["native_assets/$($bank.Groups[1].Value)"] = $bank.Groups[2].Value }
}
$issues = @()
foreach ($file in ($files + $hashes.Keys)) {
    $path = "$source/$file"
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { $issues += "Missing $file" }
    elseif ($hashes[$file] -and (Get-FileHash -LiteralPath $path).Hash -ne $hashes[$file]) {
        $issues += "Wrong M1 SHA256 for $file"
    }
}
$tools = Get-ChildItem "$Sdk/build-tools" -Directory -ErrorAction SilentlyContinue |
    Where-Object Name -Match '^\d+\.\d+\.\d+$' |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1 -ExpandProperty FullName
$engine = $Godot -replace '_console.exe$', '.exe'
foreach ($file in @($Godot,$engine,"$Templates/$templateName","$Jdk/bin/java.exe","$Jdk/bin/keytool.exe",
                    "$tools/zipalign.exe","$tools/lib/apksigner.jar","$tools/aapt2.exe")) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) { $issues += "Missing $file" }
}
if ($issues) { throw ($issues -join [Environment]::NewLine) }
if ($Godot -notmatch '_console\.exe$') { throw 'Use the Godot Windows *_console.exe runner' }
$version = & $Godot --version
if ($LASTEXITCODE -or "$version" -notmatch '^4\.8\.stable\.') { throw "Expected Godot 4.8 stable, got $version" }
if (!(Select-String "$source/project.godot" -Quiet -Pattern '^run/main_scene="res://game/World\.tscn"$')) {
    throw 'Expected Riverside as main scene'
}
if ($CheckOnly) { Write-Output "M1 prerequisites OK ($version)"; return }

$work = Join-Path ([IO.Path]::GetTempPath()) "unbound-m1-$([guid]::NewGuid().ToString('N'))"
$stage = "$work/project"
$editor = "$work/editor_data"
$templateDir = "$editor/export_templates/4.8.stable"
$runner = Join-Path $work (Split-Path $Godot -Leaf)
$previewKey = "$work/m1.p12"
$out = "$PSScriptRoot/build"
$logs = "$out/$buildName-logs"
$saved = @{}
function Invoke-M1Godot([string]$step, [string[]]$options) {
    $log = "$logs/$step.log"
    Write-Host "Running $step"
    & $runner --headless --path $stage @options *> $log
    $result = $LASTEXITCODE
    $errors = Select-String -LiteralPath $log -Pattern 'ERROR:'
    if ($step -in $tests.ForEach({ $_.Split('/')[-1] })) {
        # Godot 4.8 headless can report dummy renderer resources on shutdown.
        # Keep those diagnostics visible and reject all runtime/script errors.
        $errors = $errors | Where-Object {
            if ($_.Line -match '^ERROR: (\d+ RID allocations of type .+ were leaked at exit\.|\d+ resources still in use at exit .*)$') {
                Write-Warning $_.Line
                return $false
            }
            return $true
        }
    }
    if ($result -or $errors) {
        Get-Content $log -Tail 25
        throw "Godot $step failed. See $log"
    }
}
New-Item -ItemType Directory -Path $work | Out-Null
try {
    New-Item -ItemType Directory -Force -Path $stage,$templateDir,$logs | Out-Null
    foreach ($name in 'APPDATA','LOCALAPPDATA','HOME','XDG_CONFIG_HOME','XDG_DATA_HOME','XDG_CACHE_HOME','ANDROID_USER_HOME') {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        $dir = New-Item -ItemType Directory -Path "$work/$name"
        [Environment]::SetEnvironmentVariable($name,$dir.FullName)
    }
    Copy-Item $engine,$Godot -Destination $work
    New-Item -ItemType File -Path "$work/_sc_" | Out-Null
    Copy-Item "$Templates/$templateName" -Destination $templateDir
    @"
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$($Sdk.Replace('\','/'))"
export/android/java_sdk_path = "$($Jdk.Replace('\','/'))"
export/android/shutdown_adb_on_exit = false
"@ | Set-Content "$editor/editor_settings-4.8.tres"
    (Get-Content "$source/project.godot" -Raw).Replace('res://game/World.tscn',"res://$scene") | Set-Content "$stage/project.godot"
    $dirs = @('lab','vehicles')
    if ($CityPreview) {
        New-Item -ItemType Directory -Path "$stage/game/interaction","$stage/tests" | Out-Null
        Copy-Item "$source/game/interaction/VehicleAdapter.*","$source/game/interaction/RiversideParking.*" -Destination "$stage/game/interaction"
        Copy-Item "$source/game/CityPreview.*","$source/game/world","$source/game/services" -Destination "$stage/game" -Recurse
        Copy-Item "$source/tests/integration" -Destination "$stage/tests" -Recurse
    } else {
        $dirs += 'game','native_assets','tests'
    }
    foreach ($dir in $dirs) {
        Copy-Item "$source/$dir" -Destination $stage -Recurse -Exclude *.keystore,*.jks,*.p12,*.pfx,*.pem,*.key,*.apk,*.log
    }
    # Export unsigned, then sign explicitly. No editor or user signing credentials are used.
    $preset = Get-Content "$source/export_presets.cfg" -Raw
    $preset = $preset.Replace('package/unique_name="org.teamds.unbound"', "package/unique_name=""$package""")
    $preset = $preset.Replace('package/name="UNBOUND"', "package/name=""$label""")
    $preset = $preset.Replace('package/signed=true','package/signed=false')
    $preset = $preset.Replace('version/name="0.4.4"','version/name="M1-preview"')
    if ($ReleasePreview) {
        $preset = $preset.Replace('version/name="M1-preview"','version/name="0.6.0"').Replace('version/code=8','version/code=10')
    }
    $preset = $preset.Replace('*.md,','').Replace('view/geometry.json"', 'view/geometry.json,' + ($credits -join ',') + '"')
    if (!$preset.Contains('package/signed=false') -or !$preset.Contains($package) -or $preset -match 'keystore/') {
        throw 'Review Android preset changes before building'
    }
    if ($CityPreview) {
        # Include the city scene plus textures, sounds and models loaded by runtime paths.
        $selected = Get-ChildItem "$stage/game","$stage/lab","$stage/vehicles" -File -Recurse |
            Where-Object Extension -In '.tscn','.gd','.gdshader','.gdshaderinc','.glb','.png','.jpg','.res','.tres' |
            ForEach-Object { '"res://' + [IO.Path]::GetRelativePath($stage,$_.FullName).Replace('\','/') + '"' }
        $preset = $preset.Replace('export_filter="all_resources"', "export_filter=""resources""`nexport_files=PackedStringArray($($selected -join ', '))")
    }
    if (!(Select-String "$stage/project.godot" -Pattern '^config/icon=' -Quiet)) {
        New-Item -ItemType Directory -Path "$stage/.godot" | Out-Null
        $template = [IO.Compression.ZipFile]::OpenRead("$Templates/$templateName")
        try {
            $icons = @{ main_192x192='icon'; adaptive_foreground_432x432='icon_foreground'
                        adaptive_background_432x432='icon_background'; adaptive_monochrome_432x432='icon_monochrome' }
            foreach ($key in $icons.Keys) {
                $name = $icons[$key] + '.webp'
                $entry = $template.GetEntry("res/mipmap-xxxhdpi-v4/$name")
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, "$stage/.godot/$name")
                $preset += "`nlauncher_icons/$key=""res://.godot/$name"""
            }
        } finally { $template.Dispose() }
    }
    Set-Content "$stage/export_presets.cfg" $preset
    Invoke-M1Godot import @('--import')
    foreach ($test in $tests) {
        Invoke-M1Godot ($test.Split('/')[-1]) @('--fixed-fps','60','--script',"res://tests/$test.gd")
    }
    Invoke-M1Godot export @($exportMode,'Android',"$work/unsigned.apk")
    $apk = "$work/$buildName.apk"
    & "$tools/zipalign.exe" -P 16 4 "$work/unsigned.apk" "$work/aligned.apk"
    if ($LASTEXITCODE) { throw 'zipalign failed' }
    $saved['UNBOUND_M1_PASS'] = $env:UNBOUND_M1_PASS
    $env:UNBOUND_M1_PASS = [guid]::NewGuid().ToString('N')
    & "$Jdk/bin/keytool.exe" -genkeypair -keystore $previewKey -storetype PKCS12 -storepass:env UNBOUND_M1_PASS -alias preview -keyalg RSA -keysize 2048 -validity 365 -dname 'CN=UNBOUND M1 Local Preview'
    if ($LASTEXITCODE) { throw 'Preview key generation failed' }
    $signer = "$tools/lib/apksigner.jar"
    & "$Jdk/bin/java.exe" -jar $signer sign --ks $previewKey --ks-pass env:UNBOUND_M1_PASS --out $apk "$work/aligned.apk"
    if ($LASTEXITCODE) { throw 'Preview signing failed' }
    & "$Jdk/bin/java.exe" -jar $signer verify --verbose --print-certs $apk
    if ($LASTEXITCODE) { throw 'Signature verification failed' }
    & "$tools/zipalign.exe" -c -P 16 4 $apk
    if ($LASTEXITCODE) { throw 'APK alignment failed' }
    $badging = & "$tools/aapt2.exe" dump badging $apk
    if ($LASTEXITCODE -or !$badging[0].StartsWith("package: name='$package'")) { throw 'Wrong package' }
    $badging | Select-String '^(package:|native-code:|sdkVersion:|targetSdkVersion:)'
    $zip = [IO.Compression.ZipFile]::OpenRead($apk)
    try {
        $entries = $zip.Entries.FullName
        $entries | Set-Content "$logs/files.txt"
        $abis = $entries -match '^lib/' | ForEach-Object { $_.Split('/')[1] } | Sort-Object -Unique
        if (($abis -join ',') -ne 'arm64-v8a,x86_64') { throw "Unexpected ABI: $abis" }
        if ($entries -match '^assets/tests/|\.(keystore|jks|pfx|p12|key|pem|ps1|bak|apk)$') { throw 'Unexpected files in APK' }
        foreach ($texture in Get-ChildItem "$stage/game/world/slice_district/textures" -File -Include *.png,*.jpg -Recurse) {
            if (!($entries -clike "assets/.godot/imported/$($texture.Name)-*.ctex")) {
                throw "Missing Riverside texture: $($texture.Name)"
            }
        }
        $required = @('project.binary',"$scene*",'lab/DrivingLab.tscn*','lab/DrivingStage.tscn*',
                      'vehicles/unbound/core/DriverInput.tscn*','game/world/slice_district/RiversideWater.gdshader',
                      'game/services/WorldPresentation.gdc','vehicles/unbound/view/geometry.json*',
                      'vehicles/unbound/core/VehicleController.gdc','.godot/imported/sport97.glb-*.scn',
                      '.godot/imported/sport97_cabin.glb-*.scn','.godot/imported/sport97_steering.glb-*.scn',
                      '.godot/imported/hatch.glb-*.scn','.godot/imported/offroad.glb-*.scn') + $credits
        if ($CityPreview) {
            if ($entries -match '^assets/(native_assets/|game/player/|game/World\.)') { throw 'Unexpected character dependencies in city preview' }
        } else {
            $required += 'game/interaction/VehicleSession.gdc','game/player/native_humanoid.gdc'
            $required += $hashes.Keys -like 'native_assets/*'
        }
        foreach ($item in $required) {
            if (!($entries -clike "assets/$item")) { throw "Missing APK resource: $item" }
        }
    } finally { $zip.Dispose() }
    Copy-Item -LiteralPath $apk -Destination $out -Force
    Get-FileHash "$out/$buildName.apk" | Format-List Path,Hash
} finally {
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name,$saved[$name]) }
    if (Test-Path -LiteralPath $previewKey) { Remove-Item -LiteralPath $previewKey -Force }
    $resolved = (Resolve-Path -LiteralPath $work).Path
    if ($resolved -eq [IO.Path]::GetFullPath($work) -and (Split-Path $resolved -Leaf) -match '^unbound-m1-[a-f0-9]{32}$') {
        for ($attempt=0; $attempt -lt 6; $attempt++) {
            try { Remove-Item -LiteralPath $resolved -Recurse -Force; break }
            catch { Start-Sleep -Milliseconds 500 }
        }
        if (Test-Path -LiteralPath $resolved) { Write-Warning "Temporary files remain in $resolved" }
    }
}
