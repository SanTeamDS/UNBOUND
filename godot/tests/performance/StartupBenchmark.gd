extends SceneTree
## Repeatable startup/settings benchmark. Run with:
## godot --headless --path . --script tests/performance/StartupBenchmark.gd -- --runs=3
## Add --benchmark-sync-warmup to compare the pre-optimization synchronous warmup.

const WORLD := preload("res://game/World.tscn")
const DEFAULT_RUNS := 3
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func _ms(start: int) -> float:
	return float(Time.get_ticks_usec() - start) / 1000.0

func _arg_int(name: String, fallback: int) -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(name + "="):
			return maxi(1, int(arg.trim_prefix(name + "=")))
	return fallback

func _settle(frames := 2) -> void:
	for i in frames:
		await process_frame

func run() -> void:
	var runs := _arg_int("--runs", DEFAULT_RUNS)
	print("BENCH_START runs=", runs, " sync_warmup=", OS.get_cmdline_user_args().has("--benchmark-sync-warmup"))
	for index in runs:
		var start := Time.get_ticks_usec()
		print("BENCH_PHASE run=", index + 1, " instantiate_start")
		var world := WORLD.instantiate()
		root.add_child(world)
		await process_frame
		var world_ready := _ms(start)
		print("BENCH_PHASE run=", index + 1, " world_ready_ms=", snappedf(world_ready, 0.01))
		var settings_start := Time.get_ticks_usec()
		world.menu.open()
		get_tree().paused = false
		await process_frame
		var settings_open := _ms(settings_start)
		print("BENCH_PHASE run=", index + 1, " settings_open_ms=", snappedf(settings_open, 0.01))
		world.menu._cancel()
		var tuning_start := Time.get_ticks_usec()
		world.open_tuning()
		get_tree().paused = false
		await process_frame
		var tuning_open := _ms(tuning_start)
		print("BENCH_PHASE run=", index + 1, " tuning_open_ms=", snappedf(tuning_open, 0.01))
		world.tuning.close()
		await _settle(3)
		print("BENCH_RUN index=", index + 1, " world_ready_ms=", snappedf(world_ready, 0.01),
			" settings_open_ms=", snappedf(settings_open, 0.01),
			" tuning_open_ms=", snappedf(tuning_open, 0.01))
		world.queue_free()
		await _settle(5)
	print("BENCH_END")
	quit(failures)
