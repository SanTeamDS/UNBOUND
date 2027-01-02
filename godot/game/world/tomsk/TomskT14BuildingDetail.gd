extends RefCounted
# Optional T14 attributes only. Roof candidate records are never read by game rendering.
const PATH := "res://game/world/tomsk/TomskT14BuildingDetail.t14b"
const SHADER := preload("res://game/world/tomsk/TomskT14BuildingDetail.gdshader")
const COUNT := 1720
const PAYLOAD := 88 + COUNT * 20
var file:FileAccess
var table:PackedByteArray
var material:=ShaderMaterial.new()
var read_sectors:=0
var decoded_bytes:=0
var errors:=0

func open_detail()->bool:
	file=FileAccess.open(PATH,FileAccess.READ)
	if file==null: return false
	var h:=file.get_buffer(88)
	if h.size()!=88 or h.slice(0,4).get_string_from_ascii()!="T14D" or h.decode_u32(4)!=1 or h.decode_u32(8)!=COUNT or h.decode_u32(12)!=20 or h.decode_u32(16)!=4 or h.decode_u32(20)!=PAYLOAD:return false
	if h.slice(24,56).hex_encode()!="60ff36a1fab86d0e4d37974d34a50f2aa99ef9f6a4d1f34ff0f0be95cc44f568" or h.slice(56,88).hex_encode()!="0b13e23483f7b98cab86912b0561c3c7a0a1f10da0248604550dfea00c4fa60a":return false
	table=file.get_buffer(COUNT*20)
	if table.size()!=COUNT*20:return false
	material.shader=SHADER
	return true

func _chunk(id:int,nv:int)->PackedByteArray:
	var i:=id*20
	if id<0 or id>=COUNT or nv<=0 or table.size()!=COUNT*20:return PackedByteArray()
	var off:=table.decode_u32(i)
	var size:=table.decode_u32(i+4)
	var raw_size:=table.decode_u32(i+12)
	if off<PAYLOAD or size<=0 or table.decode_u32(i+8)!=nv or raw_size<nv*4+8 or raw_size>8*1024*1024 or off+size>file.get_length():
		errors+=1;return PackedByteArray()
	file.seek(off)
	var raw:=file.get_buffer(size).decompress(raw_size,FileAccess.COMPRESSION_DEFLATE)
	if raw.size()!=raw_size:
		errors+=1;return PackedByteArray()
	read_sectors+=1;decoded_bytes+=raw.size();return raw

func apply(id:int,nv:int,arrays:Array)->bool:
	var raw:=_chunk(id,nv)
	if raw.is_empty():return false
	arrays[Mesh.ARRAY_CUSTOM1]=raw.slice(0,nv*4)
	return true

# Diagnostic tool only: build a standalone preview shell from explicit roof tags.
# Never called from TomskBuildings. No collision nodes or game actors are instantiated.
func preview_roof(id:int,old:Array)->Array:
	var nv:int=old[Mesh.ARRAY_VERTEX].size()
	var raw:=_chunk(id,nv)
	if raw.is_empty():return []
	var dn:=raw.decode_u32(nv*4);var an:=raw.decode_u32(nv*4+4)
	var i:=nv*4+8
	if raw.size()!=i+4*dn+40*an or an%3!=0:return []
	var drop:=raw.slice(i,i+dn*4).to_int32_array();i+=4*dn
	var pts:=raw.slice(i,i+12*an).to_vector3_array();i+=12*an
	var nn:=raw.slice(i,i+12*an).to_vector3_array();i+=12*an
	var uv:=raw.slice(i,i+8*an).to_vector2_array();i+=8*an
	var c:=raw.slice(i,i+4*an);i+=4*an
	var m:=raw.slice(i,i+4*an)
	var drop_ids:={}
	for j:int in drop:drop_ids[j]=true
	var indices:PackedInt32Array=old[Mesh.ARRAY_INDEX]
	var ind:=PackedInt32Array()
	for f in range(indices.size()/3):
		if drop_ids.has(f):continue
		ind.append(indices[f*3]);ind.append(indices[f*3+1]);ind.append(indices[f*3+2])
	for j in an:ind.append(nv+j)
	var out:Array=[];out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX]=old[Mesh.ARRAY_VERTEX]+pts
	out[Mesh.ARRAY_NORMAL]=old[Mesh.ARRAY_NORMAL]+nn
	out[Mesh.ARRAY_TEX_UV]=old[Mesh.ARRAY_TEX_UV]+uv
	out[Mesh.ARRAY_CUSTOM0]=old[Mesh.ARRAY_CUSTOM0]+c
	out[Mesh.ARRAY_CUSTOM1]=old[Mesh.ARRAY_CUSTOM1]+m
	out[Mesh.ARRAY_INDEX]=ind
	return out
