$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot;$out=Join-Path $root 'build\tomsk_t15_geometry'
python -B (Join-Path $PSScriptRoot 'tomsk_t15_geometry_stage.py')
if($LASTEXITCODE -ne 0){throw 'T15 duplicate failed'}
$profileDir=Join-Path $out 'qa_profile';New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME');$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try{
 foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
 $flags=@('--tomsk-t7-patch','--tomsk-t7-district','--tomsk-t7-district-opt','--tomsk-t7-fast-index','--tomsk-t7-lazy-index','--tomsk-t7-visual-compact','--tomsk-t7-materials','--tomsk-t7-materials-continuous','--tomsk-t7-walk-materials','--tomsk-t7-extra-building','--tomsk-t7-urban-height','--tomsk-t7-urban-roofs','--tomsk-t7-city-materials','--tomsk-t8-city-surfaces','--tomsk-t9-urban-fill','--tomsk-t10-streets','--tomsk-t10-yards','--tomsk-t11-infrastructure','--tomsk-t12-buildings','--tomsk-t15-geometry')
 & (Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe') --headless --path (Join-Path $out 'project') --fixed-fps 60 --quit-after 7000 --script res://tests/integration/TomskT15GeometryTest.gd -- @flags *> (Join-Path $out 'runtime.log')
 $code=$LASTEXITCODE;Get-Content (Join-Path $out 'runtime.log') -Tail 10
 if($code -ne 0 -or (Get-Content (Join-Path $out 'runtime.log') -Raw) -notmatch 'T15_GEOMETRY' -or (Select-String -LiteralPath (Join-Path $out 'runtime.log') -Pattern 'SCRIPT ERROR|SHADER ERROR|^FAIL' -Quiet)){throw "T15 runtime verification failed $code"}
}finally{foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')}}

