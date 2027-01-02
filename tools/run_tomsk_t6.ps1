$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$engine = Join-Path $root 'build\engine48\Godot_v4.8-stable_win64_console.exe'
$project = Join-Path $root 'godot'
$qa = Join-Path $root 'build\tomsk_t6_run'
$profile = Join-Path $qa 'profile'
$logDir = Join-Path $qa 'logs'

if (-not (Test-Path -LiteralPath $engine)) { throw "Godot 4.8 console binary not found: $engine" }
New-Item -ItemType Directory -Force -Path $profile, $logDir | Out-Null

$old = @{}
foreach ($key in @('APPDATA','LOCALAPPDATA','HOME','XDG_CONFIG_HOME','XDG_DATA_HOME','XDG_CACHE_HOME')) {
    $old[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
    [Environment]::SetEnvironmentVariable($key, $profile, 'Process')
}

$buildingFixture = (Resolve-Path (Join-Path $root 'docs\tomsk-t6\building-live-fixtures.json')).Path
$junctionFixture = (Resolve-Path (Join-Path $root 'docs\tomsk-t6\junction-drive-fixture.json')).Path
$tests = @(
    @{ Name = 'character_smoke'; Script = 'res://tests/migration/character_smoke.gd'; Args = @() },
    @{ Name = 'WorldIntegrationTest'; Script = 'res://tests/migration/WorldIntegrationTest.gd'; Args = @() },
    @{ Name = 'DrivingLabTest'; Script = 'res://tests/integration/DrivingLabTest.gd'; Args = @() },
    @{ Name = 'TomskFlatTest'; Script = 'res://tests/integration/TomskFlatTest.gd'; Args = @() },
    @{ Name = 'TomskRefinementTest'; Script = 'res://tests/integration/TomskRefinementTest.gd'; Args = @() },
    @{ Name = 'TomskIslandTest'; Script = 'res://tests/integration/TomskIslandTest.gd'; Args = @() },
    @{ Name = 'TomskStructuralQualityTest'; Script = 'res://tests/integration/TomskStructuralQualityTest.gd'; Args = @() },
    @{ Name = 'TomskBuildingsTest'; Script = 'res://tests/integration/TomskBuildingsTest.gd'; Args = @() },
    @{ Name = 'TomskRoadsTest'; Script = 'res://tests/integration/TomskRoadsTest.gd'; Args = @('--fixtures=' + (Resolve-Path (Join-Path $root 'docs\tomsk-t5\physics-fixtures.json')).Path) },
    @{ Name = 'TomskT6GeometryTest'; Script = 'res://tests/integration/TomskT6GeometryTest.gd'; Args = @() },
    @{ Name = 'TomskT6CorrectionsTest'; Script = 'res://tests/integration/TomskT6CorrectionsTest.gd'; Args = @($buildingFixture, $junctionFixture) },
    @{ Name = 'LabSwitchTest'; Script = 'res://tests/migration/LabSwitchTest.gd'; Args = @() },
    @{ Name = 'PolygonFleetTest'; Script = 'res://tests/integration/PolygonFleetTest.gd'; Args = @() }
)

$failed = @()
try {
    foreach ($test in $tests) {
        $log = Join-Path $logDir ($test.Name + '.log')
        & $engine --headless --path $project --fixed-fps 60 --script $test.Script -- @($test.Args) *> $log
        $code = $LASTEXITCODE
        Write-Output ("{0}: exit {1}" -f $test.Name, $code)
        if ($code -ne 0) { $failed += $test.Name }
    }
} finally {
    foreach ($key in $old.Keys) { [Environment]::SetEnvironmentVariable($key, $old[$key], 'Process') }
}

if ($failed.Count -gt 0) {
    Write-Error ('Failed tests: ' + ($failed -join ', '))
    exit 1
}
Write-Output ('All Tomsk T6 tests passed: ' + $tests.Count)
