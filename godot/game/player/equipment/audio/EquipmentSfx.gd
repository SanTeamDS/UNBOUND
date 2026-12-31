extends Node3D
## Original non-functional fictional equipment presentation cues.
## Caller owns accepted presentation events; this node has no gameplay input,
## target queries or action logic. No per-frame processing or runtime sampling.
signal cue_played(cue: StringName, variant: int, stream_path: String, voice_index: int)

const VOICE_COUNT := 4
const COMPACT_BANK := [
	preload("res://game/player/equipment/audio/compact_01.wav"),
	preload("res://game/player/equipment/audio/compact_02.wav"),
	preload("res://game/player/equipment/audio/compact_03.wav"),
	preload("res://game/player/equipment/audio/compact_04.wav")]
const LONG_BANK := [
	preload("res://game/player/equipment/audio/long_01.wav"),
	preload("res://game/player/equipment/audio/long_02.wav"),
	preload("res://game/player/equipment/audio/long_03.wav"),
	preload("res://game/player/equipment/audio/long_04.wav")]
const MECHANICAL_BANK := [
	preload("res://game/player/equipment/audio/mechanical_01.wav"),
	preload("res://game/player/equipment/audio/mechanical_02.wav"),
	preload("res://game/player/equipment/audio/mechanical_03.wav")]
const EQUIP_BANK := [
	preload("res://game/player/equipment/audio/equip_01.wav"),
	preload("res://game/player/equipment/audio/equip_02.wav"),
	preload("res://game/player/equipment/audio/equip_03.wav")]

@export var bus: StringName = &"Master"
@export_range(-30.0, -3.0, 0.5) var level_db := -7.0
var _voices: Array[AudioStreamPlayer3D] = []
var _variant_cursors := PackedInt32Array([0, 0, 0, 0])
var _voice_cursor := 0
var _play_count := 0
var _rejected_count := 0
var _reused_active_voice_count := 0
var _last_cue: StringName = &""
var _last_variant := -1
var _last_voice := -1

func _ready() -> void:
	# Four bounded voices allocated only once. Clips are mono PCM, all
	# non-looping, short, static resources; no runtime generation or loading.
	var actual_bus: StringName = bus if AudioServer.get_bus_index(bus) >= 0 else &"Master"
	_voices.resize(VOICE_COUNT)
	for i in VOICE_COUNT:
		var player := AudioStreamPlayer3D.new()
		player.name = "CueVoice%d" % i
		player.bus = actual_bus
		player.volume_db = level_db
		player.max_db = -4.0
		player.unit_size = 3.0
		player.max_distance = 22.0
		player.max_polyphony = 1
		add_child(player)
		_voices[i] = player
	set_process(false)
	set_physics_process(false)

## Call once for the already-accepted cosmetic event. Unrecognized cues are
## rejected; there is no auto-repeat, timer, polling, or emitted action.
func play_action(cue: StringName) -> void:
	if _voices.size() != VOICE_COUNT or not is_inside_tree():
		_rejected_count += 1
		return
	var bank: Array
	var bank_id: int
	match cue:
		&"compact": bank = COMPACT_BANK; bank_id = 0
		&"long": bank = LONG_BANK; bank_id = 1
		&"mechanical": bank = MECHANICAL_BANK; bank_id = 2
		&"equip": bank = EQUIP_BANK; bank_id = 3
		_: _rejected_count += 1; return
	var variant := _variant_cursors[bank_id]
	_variant_cursors[bank_id] = (variant + 1) % bank.size()
	var index := _voice_cursor
	for offset in VOICE_COUNT:
		var candidate := (_voice_cursor + offset) % VOICE_COUNT
		if not _voices[candidate].playing:
			index = candidate
			break
	var voice := _voices[index]
	if voice.playing:
		# An abnormal burst cannot allocate extra nodes/streams forever.
		voice.stop()
		_reused_active_voice_count += 1
	voice.stream = bank[variant]
	voice.play()
	_voice_cursor = (index + 1) % VOICE_COUNT
	_play_count += 1
	_last_cue = cue
	_last_variant = variant
	_last_voice = index
	cue_played.emit(cue, variant, voice.stream.resource_path, index)

## A presentation reset (map change/modal/seat) must not leave a stale cue.
## There is no queue. Preserve the deterministic variant cursor across resets.
func cancel() -> void:
	for voice in _voices:
		voice.stop()

## Diagnostic snapshot only (not polled in gameplay).
func get_debug_state() -> Dictionary:
	var active := 0
	for voice in _voices:
		if voice.playing:
			active += 1
	return {"plays": _play_count, "rejected": _rejected_count,
		"voice_reuses": _reused_active_voice_count, "voice_count": _voices.size(),
		"active_voices": active, "last_cue": _last_cue,
		"last_variant": _last_variant, "last_voice": _last_voice,
		"variant_cursors": _variant_cursors.duplicate()}
