# T9 city, independent visual-only streamed environment.
param([switch]$HeadlessQA,[switch]$VisualQA,[switch]$FurnitureQA)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$stage=Join-Path $root 'build\tomsk_t7_patch_world'
$engine=Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe'
$project=Join-Path $stage 'project'
$source=Join-Path $root 'docs\tomsk-t9-urban-fill'
$res=Join-Path $project 'game\world\tomsk'
if(-not (Test-Path -LiteralPath (Join-Path $project 'project.godot'))){throw 'Isolated city foundation project is missing.'}
$qa=Join-Path $source 'qa-t9';$profileDir=Join-Path $stage 'playtest-city-t9-profile'
New-Item -ItemType Directory -Force -Path $profileDir,$qa | Out-Null
$keys=@('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME');$previous=@{}
foreach($key in $keys){$previous[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
$flags=@('--tomsk-t7-patch','--tomsk-t7-district','--tomsk-t7-district-opt','--tomsk-t7-fast-index','--tomsk-t7-lazy-index','--tomsk-t7-visual-compact','--tomsk-t7-materials','--tomsk-t7-materials-continuous','--tomsk-t7-walk-materials','--tomsk-t7-extra-building','--tomsk-t7-urban-height','--tomsk-t7-urban-roofs','--tomsk-t7-city-materials','--tomsk-t8-city-surfaces','--tomsk-t9-urban-fill')
try {
 foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$profileDir,'Process')}
 if($HeadlessQA){
  & $engine --headless --path $project --script res://tests/integration/TomskT8AnchorTest.gd *> (Join-Path $qa 'anchors.log')
  if($LASTEXITCODE -ne 0){Get-Content (Join-Path $qa 'anchors.log');throw 'Anchor test failed'}
  Get-Content (Join-Path $qa 'anchors.log')
  $fixture=Join-Path $root 'build\tomsk_t7_city_qa\fixture.json'
  $output=Join-Path $qa 'citywide.json'
  & $engine --headless --path $project --fixed-fps 60 --script res://tests/integration/TomskT7CitywideQA.gd -- @flags "--fixture=$fixture" "--output=$output" *> (Join-Path $qa 'citywide.log')
  $code=$LASTEXITCODE; Get-Content (Join-Path $qa 'citywide.log') -Tail 8
  if($code -ne 0){throw "Citywide QA returned $code"}
 } elseif($VisualQA -or $FurnitureQA){
  $fixture=Join-Path $source $(if($FurnitureQA){'furniture-fixture.json'}else{'visual-fixture.json'})
  $output=Join-Path $qa $(if($FurnitureQA){'furniture.json'}else{'materials.json'})
  $ErrorActionPreference='Continue'
  & $engine --path $project --rendering-method forward_plus --rendering-driver vulkan --resolution 1280x720 --script res://tests/integration/TomskT9VisualTest.gd -- @flags "--fixture=$fixture" "--output=$output" *> (Join-Path $qa $(if($FurnitureQA){'furniture.log'}else{'materials.log'}))
  $code=$LASTEXITCODE;$ErrorActionPreference='Stop'; Get-Content (Join-Path $qa $(if($FurnitureQA){'furniture.log'}else{'materials.log'})) -Tail 10
  if(Select-String -LiteralPath (Join-Path $qa $(if($FurnitureQA){'furniture.log'}else{'materials.log'})) -Pattern 'SHADER ERROR|SCRIPT ERROR|ERROR: Shader compilation failed|^FAIL ' -Quiet){throw 'Visual QA had engine errors'}
  if($code -ne 0){throw "Visual QA returned $code"}
 } else { & $engine --path $project --rendering-method forward_plus --rendering-driver vulkan -- @flags }
} finally { foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$previous[$key],'Process')} }






