extends RefCounted
## Owned by each existing rain layer. Keep its stream and playback position
## when the weather changes again during a fade.
var fade: Tween

func update(player: AudioStreamPlayer, target: float, dt: float) -> void:
	if fade:
		fade.kill()
		fade = null
	if not player.playing:
		player.volume_linear = .0001
		player.play()
	player.volume_linear = lerpf(player.volume_linear, target, 1. - exp(-dt * 4.))

func release(player: AudioStreamPlayer) -> void:
	if not player.playing or (fade and fade.is_valid()): return
	fade = player.create_tween()
	fade.tween_property(player, "volume_linear", .0001, .42).set_trans(Tween.TRANS_SINE)
	fade.tween_callback(player.stop)
	fade.tween_callback(func(): player.stream = null)
