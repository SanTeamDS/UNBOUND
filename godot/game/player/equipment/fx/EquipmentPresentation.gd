extends Node3D
## Cosmetic-only consumer of the existing accepted presentation signal.
## It observes the currently rendered inert prop after its pose is sampled.
## No gameplay action, target, ray, trajectory, damage or physics state.

const BURST = preload("res://game/player/equipment/fx/DecorativeBurst.gd")
const SFX = preload("res://game/player/equipment/audio/EquipmentSfx.gd")

var _player: Node3D
var _rig: Node3D
var _burst: Node3D
var _bursts: Dictionary = {}
var _audio: Node3D
var _pending_mode := -1
var _active_mode := -1
var _presentation_left := 0.0
var _accepted := 0
var _presented := 0
var _suppressed := 0
var _flash_count := 0
var _sound_count := 0
var _last_mode := -1
var _pose_mode := 0
var _pose_phase := 0.0
var _pose_action := ""
var _pose_frame := -1

func _ready() -> void:
	_audio = SFX.new()
	_audio.name = "EquipmentSfx"
	add_child(_audio)
	# Native visual prop attachment is finalized at priority 65, after
	# retargeting. The cue samples the same rendered marker afterwards.
	process_priority = 80
	set_process(false)
	set_physics_process(false)

func bind(player: Node3D, rig: Node3D) -> void:
	cancel()
	if is_instance_valid(_player) and _player != player:
		if _player.is_connected("attack_started",_accept):_player.disconnect("attack_started",_accept)
		if _player.is_connected("weapon_changed",_changed):_player.disconnect("weapon_changed",_changed)
	_player = player
	if _rig != rig or _bursts.is_empty():
		for old in _bursts.values():
			if is_instance_valid(old):old.queue_free()
		_bursts.clear()
		_burst=null
		_rig = rig
		# Two prebuilt slots, one for each actual visible-art marker. No
		# per-action reparent or stale world snapshot from BoneAttachment.
		for mode in [1,2]:
			var prop := _prop_node(mode)
			var marker := prop.get_node_or_null("VisualAccent") as Marker3D if is_instance_valid(prop) else null
			if not is_instance_valid(marker):continue
			var slot: Node3D = BURST.new()
			slot.name = "DecorativeBurst"
			# The marker's decorative outward side is -X; glyph uses +X.
			slot.rotation.y = PI
			marker.add_child(slot)
			_bursts[mode] = slot
	else:
		_rig = rig
	if not _player.is_connected("attack_started",_accept):_player.connect("attack_started",_accept)
	if not _player.is_connected("weapon_changed",_changed):_player.connect("weapon_changed",_changed)

# No new action is issued here. The original controller has already accepted
# the button edge and applied its existing action cooldown.
func _accept(mode: int) -> void:
	if mode < 1 or mode > 3:
		return
	_accepted += 1
	# A presentation is never replayed after its actor is disabled or paused.
	if not is_instance_valid(_player) or not _player.is_processing() or not _player.is_physics_processing() or get_tree().paused:
		_suppressed += 1
		return
	if _pending_mode >= 0:
		_suppressed += 1
	_pending_mode = mode
	set_process(true)

func _changed(_mode: int) -> void:
	cancel()

func _prop_node(mode: int) -> Node3D:
	if not is_instance_valid(_rig) or not "props" in _rig:
		return null
	var props: Variant = _rig.get("props")
	if not props is Array or mode <= 0 or mode >= props.size():
		return null
	var prop: Variant = props[mode]
	return prop if prop is Node3D and is_instance_valid(prop) else null

func _visible_prop(mode: int) -> Node3D:
	var prop := _prop_node(mode)
	return prop if is_instance_valid(prop) and prop.is_visible_in_tree() else null

# The player's normal native pose invocation supplies only scalar context.
# The idle bridge does no work; its short active render callback runs after
# the actual visible attachment has been composed.
func after_pose(_delta: float, selected_mode: int, phase: float, action: String) -> void:
	if _pending_mode < 0 and _presentation_left<=0.0:
		return
	_pose_mode=selected_mode
	_pose_phase=phase
	_pose_action=action
	_pose_frame=Engine.get_process_frames()

func _process(delta: float) -> void:
	if _pose_frame != Engine.get_process_frames():
		# Never present a stale pose after its owning actor stops processing.
		cancel()
		return
	_consume_pose(delta,_pose_mode,_pose_phase,_pose_action)
	if _pending_mode<0 and _presentation_left<=0.0:set_process(false)

func _consume_pose(delta: float, selected_mode: int, phase: float, action: String) -> void:
	var ordinary := action in ["idle","free"] and is_instance_valid(_player) and _player.is_physics_processing() and not get_tree().paused
	if _presentation_left>0.0:
		if not ordinary or _active_mode!=selected_mode or not is_instance_valid(_visible_prop(_active_mode)):
			_clear_active()
		else:
			if is_instance_valid(_burst):_burst.call("advance",delta)
			_presentation_left = maxf(0.,_presentation_left-maxf(delta,0.))
			if _presentation_left<=0.0:_active_mode=-1
	if _pending_mode<0:
		return
	var mode := _pending_mode
	_pending_mode = -1 # Consume before doing anything; impossible to replay.
	var prop := _visible_prop(mode)
	if not ordinary or mode!=selected_mode or phase<=0.0 or not is_instance_valid(prop) or not is_instance_valid(_audio):
		_suppressed += 1
		return
	if mode in [1,2]:
		var marker := prop.get_node_or_null("VisualAccent") as Marker3D
		var slot: Variant = _bursts.get(mode)
		if not is_instance_valid(marker) or not marker.is_visible_in_tree() or not is_instance_valid(slot):
			_suppressed += 1
			return # no fabricated origin, no orphaned sound
		_burst = slot
		_burst.call("present",mode)
		_audio.global_position = marker.global_position
		_audio.call("play_action",&"compact" if mode==1 else &"long")
		_flash_count += 1
	else:
		# The third abstract token has only a brief nonfunctional cue.
		_audio.global_position = prop.global_position
		_audio.call("play_action",&"mechanical")
	_sound_count += 1
	_presented += 1
	_last_mode = mode
	_active_mode = mode
	_presentation_left = .30

func _clear_active() -> void:
	_active_mode = -1
	_presentation_left = 0.0
	if is_instance_valid(_burst):_burst.call("cancel")
	if is_instance_valid(_audio):_audio.call("cancel")

# Existing player control cancellation already covers pause, reset, modal,
# seat transfer, focus loss and source rebind. It never clears gameplay state here.
func cancel() -> void:
	if _pending_mode>=0:_suppressed+=1
	_pending_mode=-1
	_pose_frame=-1
	_clear_active()
	set_process(false)

func get_debug_state() -> Dictionary:
	return {
		"accepted":_accepted, "presented":_presented,
		"suppressed":_suppressed, "pending_mode":_pending_mode,
		"active_mode":_active_mode, "last_mode":_last_mode,
		"flash_count":_flash_count, "sound_count":_sound_count,
		"pooled_slots":_bursts.size(), "pooled_mesh_instances":2*_bursts.size(),
		"audio_origin":_audio.global_position if is_instance_valid(_audio) else Vector3.ZERO,
		"visual":_burst.call("get_visual_report") if is_instance_valid(_burst) else {"active":false,"star_visible":false,"stripe_visible":false,"mesh_instances":0,"dynamic_lights":0,"physics_objects":0},
		"audio":_audio.call("get_debug_state") if is_instance_valid(_audio) else {},
	}
