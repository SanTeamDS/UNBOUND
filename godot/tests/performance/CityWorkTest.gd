extends SceneTree

const Rain := preload("res://lab/weather/Rain.gd")
const Stress := preload("res://game/stress/CityStress.gd")

func _initialize() -> void:
	_run.call_deferred()

func _start_rain() -> Node3D:
	var rain := Rain.new()
	root.add_child(rain)
	rain._rng.seed = 23948
	rain._drop_job = Rain.DropBuffer.new()
	rain._task = WorkerThreadPool.add_task(rain._drop_job.build.bind(23948, Rain.FALL_COUNT))
	return rain

func _run() -> void:
	var drops := Rain.DropBuffer.new()
	var lap := Stress.Lap.new()
	lap.samples = PackedFloat64Array([40, 4, 6, 8, 2])
	var drop_id := WorkerThreadPool.add_task(drops.build.bind(23948, Rain.FALL_COUNT))
	var lap_id := WorkerThreadPool.add_task(lap.calculate)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23948
	var initial := rng.state
	var expected := PackedFloat32Array()
	expected.resize(16 * Rain.FALL_COUNT)
	for offset in range(0, expected.size(), 16):
		for diagonal in [0, 5, 10]:
			expected[offset + diagonal] = 1.0
		for channel in 4:
			expected[offset + 12 + channel] = rng.randf()
	WorkerThreadPool.wait_for_task_completion(drop_id)
	WorkerThreadPool.wait_for_task_completion(lap_id)
	var same := drops.buffer == expected and drops.start_state == initial and drops.end_state == rng.state
	var stats := lap.row == {"frames":5, "fps":5000.0/60.0, "p50_ms":6.0,
			"p95_ms":40.0, "p99_ms":40.0, "max_ms":40.0, "over_33_ms":1}
	var rain = _start_rain()
	rain._batch(Rain.SPRAY, 112)
	rain._batch(Rain.FALL, Rain.FALL_COUNT)
	for i in 112 * 4:
		rng.randf()
	var fallback: bool = rain._rng.state == rng.state and rain._task == -1 and rain._drop_job == null
	rain.free()
	var early = _start_rain()
	root.remove_child(early)
	var stopped: bool = early._task == -1 and early._drop_job == null
	early.free()
	print("CITY_WORK drops_and_rng=", same, " lap=", stats, " spray_first=", fallback, " exit=", stopped)
	quit(0 if same and stats and fallback and stopped else 1)
