extends RefCounted
## Shared variable fonts. Build once so HUD drawing never allocates a font per frame.
const TITLE := preload("res://game/ui/shell/fonts/RobotoCondensed-Italic.ttf")
const BODY := preload("res://game/ui/shell/fonts/GolosText.ttf")
static var _faces: Dictionary = {}

static func font(display: bool = false) -> Font:
	if not _faces.has(display):
		var face := FontVariation.new()
		face.base_font = TITLE if display else BODY
		face.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 900 if display else 550}
		_faces[display] = face
	return _faces[display]
