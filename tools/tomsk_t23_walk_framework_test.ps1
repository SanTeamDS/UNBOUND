$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot;$out=Join-Path $root 'build\tomsk_t23_walk_framework';$project=Join-Path $out 'project'
python -B (Join-Path $PSScriptRoot 'tomsk_t23_walk_framework_stage.py')
if($LASTEXITCODE -ne 0){throw 'T23 isolated duplicate failed'}
$profileDir=Join-Path $out 'qa_profile';New-Item -ItemType Directory -Force -Path $profileDir|Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME');$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try{
 foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
 & (Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe') --headless --path $project --fixed-fps 60 --quit-after 5000 --script res://tests/integration/TomskT23WalkTest.gd *> (Join-Path $out 'runtime.log')
 $code=$LASTEXITCODE;Get-Content (Join-Path $out 'runtime.log') -Tail 10
 if($code -ne 0 -or (Select-String -LiteralPath (Join-Path $out 'runtime.log') -Pattern 'SCRIPT ERROR|^ERROR|^FAIL' -Quiet) -or (Get-Content (Join-Path $out 'runtime.log') -Raw) -notmatch 'T23_WALK'){throw "T23 runtime failed: $code"}
}finally{foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')}}

