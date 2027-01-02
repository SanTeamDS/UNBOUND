# Launch isolated, validated Tomsk T7 urban Next visual prototype. No main project edits.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$stage=Join-Path $root 'build\tomsk_t7_patch_world'
$engine=Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe'
$project=Join-Path $stage 'project'
if(-not (Test-Path -LiteralPath (Join-Path $project 'project.godot'))){throw 'Isolated T7 project not present. Build/install T7 stages first.'}
$profileDir=Join-Path $stage 'playtest-urban-next-profile'
New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME')
$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try {
    foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
& $engine --path $project --rendering-method forward_plus --rendering-driver vulkan -- --tomsk-t7-patch --tomsk-t7-district --tomsk-t7-district-opt --tomsk-t7-fast-index --tomsk-t7-lazy-index --tomsk-t7-visual-compact --tomsk-t7-detail --tomsk-t7-materials --tomsk-t7-materials-continuous --tomsk-t7-walk-materials --tomsk-t7-extra-building --tomsk-t7-urban-height --tomsk-t7-urban-facades --tomsk-t7-urban-details --tomsk-t7-urban-roofs --tomsk-t7-urban-facade-next --tomsk-t7-urban-road-materials --tomsk-t7-greenery --tomsk-t7-forest-floor

} finally {
    foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')}
}




