extends RefCounted
## A negative reading means the platform supplied no data.
var cpu := -1.0
var gpu := -1.0
var ram := -1.0
var vram := -1.0
var memory_label := "RAM"
var gpu_label := "GPU"
const ADRENO_BUSY := "/sys/class/kgsl/kgsl-3d0/gpu_busy_percentage"
var peaks := {}
var _pipe: FileAccess
var _partial := ""
var _last_read := 0
var _android_process
var _android_debug
var _cpu_ms := 0
var _wall_ms := 0

# One read-only sampler for the entire drive. Nonblocking stdout keeps Windows
# counter enumeration and sampling off the game thread. Stop on stdin EOF.
const WINDOWS := """
$p = [Diagnostics.Process]::GetProcessById({PID})
$clock = [Diagnostics.Stopwatch]::StartNew()
$last = $p.TotalProcessorTime.TotalMilliseconds
$t = $clock.ElapsedMilliseconds
$counters = @()
try {
    $category = [Diagnostics.PerformanceCounterCategory]::new('GPU Engine')
    foreach ($name in $category.GetInstanceNames()) {
        if ($name -like 'pid_{PID}_*') {
            $c = [Diagnostics.PerformanceCounter]::new('GPU Engine','Utilization Percentage',$name)
            $null = $c.NextValue()
            $counters += $c
        }
    }
} catch {}
$inputPipe = [Console]::OpenStandardInput()
while (!$p.HasExited) {
    Start-Sleep -Milliseconds 500
    $p.Refresh()
    $now = $clock.ElapsedMilliseconds
    $used = $p.TotalProcessorTime.TotalMilliseconds
    $cpu = [int](1000 * ($used - $last) / (($now - $t) * [Environment]::ProcessorCount))
    $t = $now
    $last = $used
    $gpu = -1
    foreach ($c in $counters) {
        try { $gpu = [Math]::Max($gpu,[int](10 * $c.NextValue())) } catch {}
    }
    [Console]::WriteLine(('{0} {1} {2}' -f $cpu,$gpu,$p.WorkingSet64))
    if ($inputPipe.ReadByte() -lt 0) { break }
}
"""

func start() -> void:
	if OS.get_name() == "Windows":
		var path := OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
		if FileAccess.file_exists(path):
			var command := WINDOWS.replace("{PID}", str(OS.get_process_id()))
			var child := OS.execute_with_pipe(path, ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", command], false)
			_pipe = child.get("stdio")
	elif OS.has_feature("android"):
		if FileAccess.file_exists(ADRENO_BUSY):
			gpu_label = "GPU (система)"
		var java := Engine.get_singleton("JavaClassWrapper")
		if java:
			_android_process = java.wrap("android.os.Process")
			_android_debug = java.wrap("android.os.Debug")
			memory_label = "RAM (native)"
			_wall_ms = Time.get_ticks_msec()
			_cpu_ms = _android_process.getElapsedCpuTime()
	else:
		memory_label = "RAM (Godot)"

func stop() -> void:
	if _pipe:
		_pipe.close()
		_pipe = null

func sample() -> void:
	var now := Time.get_ticks_msec()
	if _pipe:
		_partial += _pipe.get_buffer(4096).get_string_from_ascii()
		while _partial.contains("\n"):
			var parts := _partial.split("\n", true, 1)
			_partial = parts[1]
			var fields := parts[0].strip_edges().split(" ")
			if fields.size() == 3:
				cpu = clampf(fields[0].to_float() / 10.0, 0, 100)
				gpu = minf(fields[1].to_float() / 10.0, 100)
				ram = fields[2].to_float() / 1048576.0
				_last_read = now
				_pipe.store_8(1)
		if now - _last_read > 2500:
			cpu = -1
			gpu = -1
			ram = -1
	elif _android_process and now > _wall_ms:
		var used: int = _android_process.getElapsedCpuTime()
		cpu = clampf(100.0 * (used - _cpu_ms) / ((now - _wall_ms) * OS.get_processor_count()), 0, 100)
		_cpu_ms = used
		_wall_ms = now
		ram = _android_debug.getNativeHeapAllocatedSize() / 1048576.0
		if gpu_label == "GPU (система)":
			var counter := FileAccess.open(ADRENO_BUSY, FileAccess.READ)
			var raw := counter.get_line().strip_edges().trim_suffix("%").strip_edges() if counter else ""
			gpu = raw.to_float() if raw.is_valid_float() and raw.to_float() <= 100 else -1.0
	elif memory_label == "RAM (Godot)":
		ram = OS.get_static_memory_usage() / 1048576.0
	vram = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
	for key in ["cpu", "gpu", "ram", "vram"]:
		var value: float = get(key)
		if value >= 0 and (value > 0 or key in ["cpu", "gpu"]):
			peaks[key] = maxf(peaks.get(key, 0.0), value)

func reading(key: String, peak: bool) -> String:
	var value: float = peaks.get(key, -1.0) if peak else get(key)
	if key in ["cpu", "gpu"]:
		return "%.1f%%" % value if value >= 0 else "—"
	return "%.0f МиБ" % value if value > 0 else "—"
