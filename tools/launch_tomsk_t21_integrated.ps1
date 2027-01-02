# UNBOUND T17-T21 integration preview from the current main T16 project.
param([switch]$HeadlessQA,[switch]$VisualQA,[switch]$WalkQA,[switch]$MapQA,[switch]$MapVisualQA,[switch]$AudioQA,[switch]$LaneProposals,[switch]$LegacyAudio)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$stage=Join-Path $root 'build\tomsk_t17_t20_integrated'
$engine=Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe'
$project=Join-Path $stage 'project'
$source=Join-Path $root 'docs\tomsk-t17-t20-integration'
$qa=Join-Path $source 'qa-integrated';$profileDir=Join-Path $stage 'playtest-T21-profile'
New-Item -ItemType Directory -Force -Path $profileDir,$qa | Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME');$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
$flags=@(); if($LaneProposals){$flags+=@('--tomsk-t15-lane-proposals')};if($LegacyAudio){$flags+=@('--unbound-legacy-audio')}
try {
 foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
 if($HeadlessQA){
  $fixture=Join-Path $root 'build\tomsk_t7_city_qa\fixture.json';$out=Join-Path $qa 'citywide.json'
  & $engine --headless --path $project --fixed-fps 60 --script res://tests/integration/TomskT7CitywideQA.gd -- @flags "--fixture=$fixture" "--output=$out" *> (Join-Path $qa 'citywide.log')
 } elseif($WalkQA){
  $fixture=Join-Path $root 'build\tomsk_t7_pedestrian\walk-fixture-connected.json';$out=Join-Path $qa 'walk.json'
  & $engine --headless --path $project --fixed-fps 60 --script res://tests/integration/TomskT7WalkTest.gd -- @flags "--fixture=$fixture" "--output=$out" *> (Join-Path $qa 'walk.log')
 } elseif($VisualQA){
  $fixture=Join-Path $source 'visual-fixture.json';$out=Join-Path $qa 'materials.json'
  & $engine --path $project --rendering-method forward_plus --rendering-driver vulkan --resolution 1280x720 --script res://tests/integration/TomskT10T13VisualTest.gd -- @flags "--fixture=$fixture" "--output=$out" *> (Join-Path $qa 'materials.log')
 } elseif($MapQA -or $MapVisualQA){
  $a=if($MapQA){@('--headless','--fixed-fps','60')}else{@('--rendering-method','forward_plus','--rendering-driver','vulkan','--resolution','1280x720')}
  & $engine --path $project @a --script res://tests/integration/TomskT21TravelQA.gd -- @flags *> (Join-Path $qa $(if($MapQA){'map-headless.log'}else{'map-vulkan.log'}))
 } elseif($AudioQA){
  $out=Join-Path $qa 'audio'
  & $engine --headless --path $project --fixed-fps 60 --script res://tests/audio_fx/Smoke.gd -- @flags "--fx-qa=$out" *> (Join-Path $qa 'audio.log')
 } else { & $engine --path $project --rendering-method forward_plus --rendering-driver vulkan -- @flags }
 $code=$LASTEXITCODE;if($code -ne 0){throw "UNBOUND returned $code"}
} finally {foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')}}

