extends RefCounted
const LaunchFlags := preload("res://shared/LaunchFlags.gd")
## Current default Tomsk foundation, isolated from other maps and gameplay.
const CITY_DEFAULTS: Array[String] = ["--tomsk-t7-patch", "--tomsk-t7-district", "--tomsk-t7-district-opt", "--tomsk-t7-fast-index", "--tomsk-t7-lazy-index", "--tomsk-t7-visual-compact", "--tomsk-t7-materials", "--tomsk-t7-materials-continuous", "--tomsk-t7-walk-materials", "--tomsk-t7-extra-building", "--tomsk-t7-urban-height", "--tomsk-t7-urban-roofs", "--tomsk-t7-city-materials", "--tomsk-t8-city-surfaces", "--tomsk-t9-urban-fill", "--tomsk-t10-streets", "--tomsk-t10-yards", "--tomsk-t11-infrastructure", "--tomsk-t12-buildings", "--tomsk-t14-buildings", "--tomsk-t15-geometry", "--tomsk-t15-visual", "--tomsk-t18-yards", "--unbound-t20-terrain-slots", "--tomsk-t17-vegetation", "--tomsk-t19-props", "--tomsk-t21-map"]
static var _cached: PackedStringArray
static var _ready_flags:=false
static func args()->PackedStringArray:
	if _ready_flags:return _cached
	_ready_flags=true
	_cached=LaunchFlags.args()
	if _cached.has(LaunchFlags.LEGACY):return _cached
	var explicit:=false
	for a:String in _cached:
		if a.begins_with("--tomsk-t") and a not in ["--tomsk-t22-zones", "--tomsk-t21-map", "--tomsk-t15-lane-proposals","--tomsk-t7-mobile-budget","--tomsk-t11-night-lights"]:explicit=true
	if not explicit:
		for a:String in CITY_DEFAULTS:
			if not _cached.has(a):_cached.append(a)
	return _cached

static func mask_image(path:String)->Image:
	var texture:=load(path) as Texture2D
	if texture==null:return Image.new()
	return texture.get_image()
