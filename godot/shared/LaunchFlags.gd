extends RefCounted
## Command-line defaults shared by menus, audio and the optional Tomsk layers.
const AUDIO := "--unbound-audio-fx"
const LEGACY := "--unbound-legacy"

static func resolve(raw: PackedStringArray) -> PackedStringArray:
	var flags := raw.duplicate()
	if not flags.has(LEGACY) and not flags.has("--unbound-legacy-audio") and not flags.has(AUDIO):
		flags.append(AUDIO)
	return flags

static var _args := resolve(OS.get_cmdline_user_args())

static func args() -> PackedStringArray:
	return _args.duplicate()

static func audio_enabled() -> bool:
	return _args.has(AUDIO)
