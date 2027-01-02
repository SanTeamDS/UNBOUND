$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$isolated=Join-Path $root 'build\tomsk_t10_streets'
python -B (Join-Path $PSScriptRoot 'tomsk_t10_streets_stage.py')
if($LASTEXITCODE -ne 0){throw 'Isolated T10 test stage creation failed.'}
$profileDir=Join-Path $isolated 'qa_profile';New-Item -ItemType Directory -Force -Path $profileDir|Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME');$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try{
 foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
 $flags=@('--tomsk-t7-patch','--tomsk-t7-district','--tomsk-t7-district-opt','--tomsk-t7-fast-index','--tomsk-t7-lazy-index','--tomsk-t7-visual-compact','--tomsk-t7-materials','--tomsk-t7-materials-continuous','--tomsk-t7-walk-materials','--tomsk-t7-extra-building','--tomsk-t7-urban-height','--tomsk-t7-urban-roofs','--tomsk-t7-city-materials','--tomsk-t8-city-surfaces','--tomsk-t9-urban-fill','--tomsk-t10-streets')
 & (Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe') --headless --path (Join-Path $isolated 'project') --fixed-fps 60 --quit-after 4400 --script res://tests/integration/TomskT10StreetsTest.gd -- @flags *> (Join-Path $isolated 'runtime.log')
 $out=Get-Content (Join-Path $isolated 'runtime.log') -Raw
 if($LASTEXITCODE -ne 0 -or $out -notmatch 'T10_STREETS' -or $out -match 'SCRIPT ERROR|SHADER ERROR|FAIL:'){Get-Content (Join-Path $isolated 'runtime.log') -Tail 30;throw 'Runtime verification failed.'}
 Get-Content (Join-Path $isolated 'runtime.log') -Tail 4
}finally{foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')}}

