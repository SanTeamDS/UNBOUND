extends Node

const OFF := 0
const AUTO_PROFILE := 2
const STEP := 5
const FLOOR_PERCENT := 80
const WINDOW_MS := 750.0
const SETTLE_MS := 1000.0

var _lab: Node
var _mode := OFF
var _ceiling := 100
var _scale := 100
var _preset := -1
var _budget_ms := 1000.0 / 60.0
var _choosing := false
var _promotion_cost := {}
var _last_us := 0
var _settle_ms := 0.0
var _elapsed_ms := 0.0
var _gpu_ms := 0.0
var _frames := 0
var _slow := 0
var _fast := 0

func bind(lab: Node) -> void:
	_lab = lab
	process_mode = PROCESS_MODE_PAUSABLE
	set_process(false)

func configure(mode: int, ceiling: float, fps: int) -> void:
	var enabled := mode == 1 or mode == AUTO_PROFILE
	if enabled != (_mode != OFF):
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), enabled)
		set_process(enabled)
	var percent := roundi(ceiling * 100.0)
	var preset: int = _lab.menu.state.preset
	var target := float(fps) if fps > 0 else 60.0
	if _lab.menu.state.vsync and DisplayServer.get_name() != "headless":
		var hz := DisplayServer.screen_get_refresh_rate(get_window().current_screen)
		if hz > 0.0:
			target = minf(target, hz)
	var budget := 1000.0 / target
	# Reapplying unrelated settings also writes the static viewport scale.
	if mode != _mode or preset != _preset or percent != _ceiling or budget != _budget_ms:
		_scale = percent
		if not _choosing:
			_promotion_cost.clear()
	_ceiling = percent
	_preset = preset
	_budget_ms = budget
	if enabled or _mode != OFF:
		_apply_scale(_scale if enabled else _ceiling)
	_mode = mode if enabled else OFF
	_reset_samples()

func _exit_tree() -> void:
	if _mode != OFF:
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		_reset_samples()

func _reset_samples() -> void:
	_last_us = 0
	_settle_ms = SETTLE_MS
	_elapsed_ms = 0.0
	_gpu_ms = 0.0
	_frames = 0
	_slow = 0
	_fast = 0

func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var previous := _last_us
	_last_us = now
	if previous != 0:
		var gpu := RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
		_sample((now - previous) * 0.001, gpu)

func _sample(frame_ms: float, gpu_ms: float) -> void:
	if _mode == OFF:
		return
	if frame_ms > 250.0:
		_reset_samples()
		return
	if _settle_ms > 0.0:
		_settle_ms -= frame_ms
		return
	_elapsed_ms += frame_ms
	# Bound the impact of a shader compilation or a single missed frame.
	_gpu_ms += clampf(gpu_ms, 0.0, _budget_ms * 2.0)
	_frames += 1
	if _elapsed_ms < WINDOW_MS:
		return
	var wall := _elapsed_ms / _frames
	var gpu := _gpu_ms / _frames
	_elapsed_ms = 0.0
	_gpu_ms = 0.0
	_frames = 0
	# CPU stalls and unavailable GPU timestamps must not reduce resolution.
	var floor_percent := mini(FLOOR_PERCENT, _ceiling)
	var up_threshold := 0.72 if _scale < _ceiling else 0.50
	_slow = _slow + 1 if wall > _budget_ms * 1.06 and gpu > _budget_ms * 0.96 else 0
	_fast = _fast + 1 if wall < _budget_ms * 1.05 and gpu > 0.0 and gpu < _budget_ms * up_threshold else 0
	if _slow >= 2 and _scale > floor_percent:
		_apply_scale(maxi(floor_percent, _scale - STEP))
		_reset_samples()
	elif _fast >= 5 and _scale < _ceiling:
		_apply_scale(mini(_ceiling, _scale + STEP))
		_reset_samples()
	elif _mode == AUTO_PROFILE and (_slow >= 4 or _fast >= 12):
		_change_profile(1 if _fast >= 12 else -1, gpu)

func _change_profile(direction: int, gpu: float) -> void:
	var current := _preset if _preset < 7 else int(_lab.menu.default_profile)
	var phone := current < 3 or OS.has_feature("mobile")
	var next := clampi(current + direction, 0 if phone else 3, 2 if phone else 6)
	if next == _preset or _choosing:
		return
	if direction > 0:
		# Retry a failed upgrade only after the load on the lower preset has fallen.
		if _promotion_cost.has(next) and gpu > _promotion_cost[next] * 0.75:
			return
		_promotion_cost[next] = gpu
	_choosing = true
	_lab.menu.choose_profile(next) # Synchronously reapplies settings and calls configure.
	_choosing = false

func _apply_scale(percent: int) -> void:
	_scale = percent
	var vp := get_viewport()
	var fsr: bool = percent < 100 and _lab.menu.forward and _lab.menu.state.filter == 1
	if not fsr:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = percent * 0.01
	if fsr:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		vp.fsr_sharpness = [2.0, 1.0, 0.5, 0.0][_lab.menu.state.sharpness]
