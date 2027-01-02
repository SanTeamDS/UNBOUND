# Launch isolated, physically validated Tomsk T7 hybrid. No main project edits.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$stage=Join-Path $root 'build\tomsk_t7_patch_world'
$engine=Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe'
$project=Join-Path $stage 'project'
if(-not (Test-Path -LiteralPath (Join-Path $project 'project.godot'))){throw 'Isolated T7 project not present. Build/install T7 stages first.'}
$profileDir=Join-Path $stage 'playtest-hybrid-profile'
New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME')
$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try {
    foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
& $engine --path $project --rendering-method forward_plus --rendering-driver vulkan -- --tomsk-t7-patch --tomsk-t7-core-compact --tomsk-t7-fast-index --tomsk-t7-visual-compact

} finally {
    foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')}
}

