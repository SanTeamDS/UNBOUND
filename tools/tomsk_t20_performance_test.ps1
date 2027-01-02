param([string]$Case='baseline',[switch]$Headless,[double]$Step=2.5,[switch]$Optimized,[switch]$Verify)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot;$out=Join-Path $root 'build\tomsk_t20_performance';$project=Join-Path $out 'project'
python -B (Join-Path $PSScriptRoot 'tomsk_t20_performance_stage.py')
if($LASTEXITCODE -ne 0){throw 'T20 stage failed'}
$profileDir=Join-Path $out 'profile';New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME');$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try{
 foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
 $flags=@("--t20-output=$(Join-Path $out ($Case+'.json'))","--t20-case=$Case","--t20-step=$Step")
 if($Optimized){$flags+=@('--unbound-t20-terrain-slots')}
 if($Verify){$flags+=@('--t20-verify-slots')}
 $render=if($Headless){@('--headless','--fixed-fps','60')}else{@('--rendering-method','forward_plus','--rendering-driver','vulkan','--resolution','1280x720')}
 & (Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe') @render --path $project --script res://tests/integration/TomskT20Probe.gd -- @flags *> (Join-Path $out ($Case+'.log'))
 $code=$LASTEXITCODE;Get-Content (Join-Path $out ($Case+'.log')) -Tail 10
 if($code -ne 0 -or (Select-String -LiteralPath (Join-Path $out ($Case+'.log')) -Pattern 'SCRIPT ERROR|SHADER ERROR|^ERROR|T20 .*failed' -Quiet)){throw "T20 probe failed $code"}
}finally{foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')}}

