extends RefCounted
## Registry only: does not instantiate any model or modify the world.
## Anchor y is an offline terrain hint; future spawner should snap against current support.
var sectors: Dictionary = {}
var coordinate_frame: Dictionary = {}
func load_registry(path:String) -> bool:
	sectors.clear(); coordinate_frame.clear()
	var bytes:PackedByteArray=FileAccess.get_file_as_bytes(path)
	if bytes.is_empty(): return false
	var raw:PackedByteArray=bytes.decompress_dynamic(128*1024*1024,FileAccess.COMPRESSION_GZIP)
	if raw.is_empty(): return false
	var data:Variant=JSON.parse_string(raw.get_string_from_utf8())
	if not data is Dictionary or data.get("schema_version",0)!=1 or not data.get("sectors",null) is Dictionary: return false
	sectors=data.sectors; coordinate_frame=data.coordinate_frame
	return true
func anchors_for_sector(sector:int,kind:String="",include_proposed:bool=true)->Array:
	var result:Array=[]
	for row:Dictionary in sectors.get(str(sector),[]):
		if (kind.is_empty() or row.kind==kind) and (include_proposed or row.confidence!="procedural_candidate"): result.append(row)
	return result
func anchor_position(row:Dictionary)->Variant:
	if row.y_hint_m==null: return null
	return Vector3(float(row.xz[0]),float(row.y_hint_m),float(row.xz[1]))
