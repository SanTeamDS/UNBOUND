# Integrated T10–T12, with T9 baseline preserved; no people, cars or traffic.
param([switch]$HeadlessQA,[switch]$VisualQA,[switch]$WalkQA,[switch]$LaneProposals,[switch]$LegacyAudio,[switch]$AudioQA)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$stage=Join-Path $root 'build\tomsk_t14_t15_integrated'
$engine=Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe'
$project=Join-Path $stage 'project'
$source=Join-Path $root 'docs\tomsk-t14-t15-integration'
$res=Join-Path $project 'game\world\tomsk'
if(-not (Test-Path -LiteralPath (Join-Path $project 'project.godot'))){throw 'Isolated city foundation project is missing.'}
$qa=Join-Path $source 'qa-t14-t15-no-people';$profileDir=Join-Path $stage 'playtest-t16-audio-profile'
New-Item -ItemType Directory -Force -Path $profileDir,$qa | Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME');$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
$flags=@('--tomsk-t7-patch','--tomsk-t7-district','--tomsk-t7-district-opt','--tomsk-t7-fast-index','--tomsk-t7-lazy-index','--tomsk-t7-visual-compact','--tomsk-t7-materials','--tomsk-t7-materials-continuous','--tomsk-t7-walk-materials','--tomsk-t7-extra-building','--tomsk-t7-urban-height','--tomsk-t7-urban-roofs','--tomsk-t7-city-materials','--tomsk-t8-city-surfaces','--tomsk-t9-urban-fill','--tomsk-t10-streets','--tomsk-t10-yards','--tomsk-t11-infrastructure','--tomsk-t12-buildings','--tomsk-t14-buildings','--tomsk-t15-geometry','--tomsk-t15-visual')
if($LaneProposals){$flags+=@('--tomsk-t15-lane-proposals')}
if(-not $LegacyAudio){$flags+=@('--unbound-audio-fx')}
try {
 foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
 if($AudioQA){
  $aq=Join-Path $source 'qa-audio-integrated';New-Item -ItemType Directory -Force $aq | Out-Null
  $mode=if($LegacyAudio){'legacy-retest'}else{'audio-retest'}
  $out=Join-Path $aq $mode
  & $engine --headless --path $project --fixed-fps 60 --script res://tests/audio_fx/Smoke.gd -- @flags "--fx-qa=$out" *> ($out+'.log')
  $code=$LASTEXITCODE; Get-Content ($out+'.log') -Tail 4; if($code -ne 0){throw "Audio QA returned $code"}
 } elseif($HeadlessQA){
  & $engine --headless --path $project --script res://tests/integration/TomskT8AnchorTest.gd *> (Join-Path $qa 'anchors.log')
  if($LASTEXITCODE -ne 0){Get-Content (Join-Path $qa 'anchors.log');throw 'Anchor test failed'}
  Get-Content (Join-Path $qa 'anchors.log')
  $fixture=Join-Path $root 'build\tomsk_t7_city_qa\fixture.json'
  $output=Join-Path $qa 'citywide.json'
  & $engine --headless --path $project --fixed-fps 60 --script res://tests/integration/TomskT7CitywideQA.gd -- @flags "--fixture=$fixture" "--output=$output" *> (Join-Path $qa 'citywide.log')
  $code=$LASTEXITCODE; Get-Content (Join-Path $qa 'citywide.log') -Tail 8
  if($code -ne 0){throw "Citywide QA returned $code"}
 } elseif($WalkQA){
  $fixture=Join-Path $root 'build\tomsk_t7_pedestrian\walk-fixture-connected.json'
  $output=Join-Path $qa 'walk.json'
  & $engine --headless --path $project --fixed-fps 60 --script res://tests/integration/TomskT7WalkTest.gd -- @flags "--fixture=$fixture" "--output=$output" *> (Join-Path $qa 'walk.log')
  $code=$LASTEXITCODE; Get-Content (Join-Path $qa 'walk.log') -Tail 10; if($code -ne 0){throw "Walk QA returned $code"}
 } elseif($VisualQA){
  $fixture=Join-Path $source 'visual-fixture.json'
  $output=Join-Path $qa 'materials.json'
  $ErrorActionPreference='Continue'
  & $engine --path $project --rendering-method forward_plus --rendering-driver vulkan --resolution 1280x720 --script res://tests/integration/TomskT10T13VisualTest.gd -- @flags "--fixture=$fixture" "--output=$output" *> (Join-Path $qa 'materials.log')
  $code=$LASTEXITCODE;$ErrorActionPreference='Stop'; Get-Content (Join-Path $qa 'materials.log') -Tail 10
  if(Select-String -LiteralPath (Join-Path $qa 'materials.log') -Pattern 'SHADER ERROR|SCRIPT ERROR|ERROR: Shader compilation failed|^FAIL ' -Quiet){throw 'Visual QA had engine errors'}
  if($code -ne 0){throw "Visual QA returned $code"}
 } else { & $engine --path $project --rendering-method forward_plus --rendering-driver vulkan -- @flags }
} finally { foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')} }









