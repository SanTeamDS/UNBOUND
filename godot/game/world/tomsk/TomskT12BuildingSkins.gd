extends RefCounted
## 27 KiB of descriptors at startup; one sector read when the existing mesh streams in.
const DATA := "res://game/world/tomsk/TomskT12BuildingSkins.t12b"
const SHADER := preload("res://game/world/tomsk/TomskT12BuildingSkin.gdshader")
const COUNT := 1720
const PAYLOAD := 56 + COUNT * 16
var file: FileAccess
var table: PackedByteArray
var material := ShaderMaterial.new()
var read_sectors := 0
var decoded_bytes := 0
var errors := 0

func open_sidecar() -> bool:
	file=FileAccess.open(DATA,FileAccess.READ)
	if file==null: return false
	var h:=file.get_buffer(56)
	if h.size()!=56 or h.slice(0,4).get_string_from_ascii()!="T12F" or h.decode_u32(4)!=1 or h.decode_u32(8)!=COUNT or h.decode_u32(12)!=16 or h.decode_u32(16)!=12 or h.decode_u32(20)!=PAYLOAD: return false
	if h.slice(24,56).hex_encode()!="60ff36a1fab86d0e4d37974d34a50f2aa99ef9f6a4d1f34ff0f0be95cc44f568": return false
	table=file.get_buffer(COUNT*16)
	if table.size()!=COUNT*16: return false
	material.shader=SHADER
	return true

func apply(id:int, nv:int, arrays:Array) -> bool:
	if id<0 or id>=COUNT or nv<=0 or table.size()!=COUNT*16: return false
	var i:=id*16
	var off:=table.decode_u32(i)
	var size:=table.decode_u32(i+4)
	if off<PAYLOAD or size<=0 or table.decode_u32(i+8)!=nv or nv*12>8*1024*1024 or off+size>file.get_length():
		errors+=1;return false
	file.seek(off)
	var raw:=file.get_buffer(size).decompress(nv*12,FileAccess.COMPRESSION_DEFLATE)
	if raw.size()!=nv*12:
		errors+=1;return false
	arrays[Mesh.ARRAY_TEX_UV]=raw.slice(0,nv*8).to_vector2_array()
	# Standard RGBA8_UNORM format for CUSTOM0: the format enum and shift default to zero.
	arrays[Mesh.ARRAY_CUSTOM0]=raw.slice(nv*8)
	read_sectors+=1;decoded_bytes+=raw.size()
	return true
