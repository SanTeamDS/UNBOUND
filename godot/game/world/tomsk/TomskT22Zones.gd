extends RefCounted
## T22 optional read-only primary semantic zone query. No nodes, collisions or draw calls.
## Coordinates are Tomsk world X/Z (negative world Y is irrelevant).
const PATH := "res://game/world/tomsk/TomskT22Zones.t22z"
const NX:=40
const NZ:=43
const COUNT:=1720
const CELL:=500.0
const MAX_CACHE:=4
const MAX_CACHE_BYTES:=2*1024*1024
var file:FileAccess
var table:PackedByteArray
var _catalog_offset:=0
var _sources:=0
var _origin_x:=0.0
var _origin_z:=0.0
var _width:=0.0
var _height:=0.0
var cache:Dictionary={}
var lru:Array[int]=[]
var cached_bytes:=0
var reads:=0
var errors:=0
func open_zones()->bool:
	file=FileAccess.open(PATH,FileAccess.READ)
	if file==null:return false
	var header:=file.get_buffer(64)
	if header.size()!=64 or header.slice(0,4).get_string_from_ascii()!="T22Z" or header.decode_u32(4)!=2 or header.decode_u32(8)!=NX or header.decode_u32(12)!=NZ or header.decode_u32(16)!=COUNT:return false
	_sources=header.decode_u32(20);_catalog_offset=header.decode_u32(28)
	_origin_x=header.decode_double(32);_origin_z=header.decode_double(40);_width=header.decode_double(48);_height=header.decode_double(56)
	if _sources<=0 or header.decode_u32(24)!=64 or _catalog_offset!=64+COUNT*24 or absf(_origin_x+9913.5687275)>.001 or absf(_origin_z+10646.9655605)>.001 or _catalog_offset+_sources*16>=file.get_length():return false
	table=file.get_buffer(COUNT*24)
	return table.size()==COUNT*24
func _tile(id:int)->Dictionary:
	if cache.has(id):
		lru.erase(id);lru.append(id);return cache[id]
	var at:=id*24
	var offset:=table.decode_u64(at);var size:=table.decode_u32(at+8);var raw_size:=table.decode_u32(at+12);var n:=table.decode_u32(at+16)
	if size==0:return {}
	if offset<_catalog_offset+_sources*16 or raw_size!=n*28 or raw_size>8*1024*1024 or offset+size>file.get_length():errors+=1;return {}
	file.seek(offset)
	var raw:=file.get_buffer(size).decompress(raw_size,FileAccess.COMPRESSION_DEFLATE)
	if raw.size()!=raw_size:errors+=1;return {}
	var floats:=raw.to_float32_array();var ints:=raw.to_int32_array()
	var entry:Dictionary={"f":floats,"i":ints,"n":n,"bytes":raw_size*2}
	reads+=1
	if raw_size*2<=MAX_CACHE_BYTES:
		while not lru.is_empty() and (lru.size()>=MAX_CACHE or cached_bytes+raw_size*2>MAX_CACHE_BYTES):
			var old:int=lru.pop_front();cached_bytes-=int(cache[old].bytes);cache.erase(old)
		cache[id]=entry;lru.append(id);cached_bytes+=raw_size*2
	return entry
func _source(i:int,id:int)->Dictionary:
	if i<0 or i>=_sources:return {}
	file.seek(_catalog_offset+i*16)
	var ptr:=file.get_64();var size:=file.get_32();file.get_32()
	if ptr<_catalog_offset+_sources*16 or size==0 or size>1024*1024 or ptr+size>file.get_length():errors+=1;return {}
	file.seek(ptr)
	var raw:=file.get_buffer(size).decompress_dynamic(1024*1024,FileAccess.COMPRESSION_DEFLATE)
	if raw.is_empty():errors+=1;return {}
	var v:Variant=JSON.parse_string(raw.get_string_from_utf8())
	if not v is Dictionary:errors+=1;return {}
	v["sector"]=id
	v["zone_id"]=v.get("zone_id",v.get("id",""))
	return v
func _outside()->Dictionary:
	return {"id":"outside_city","zone_id":"outside_city","source_id":"","category":"outside_city","confidence":"outside","surface_hint":"none","material_category":"unspecified","sector":-1}
func zone_at(xz:Vector2)->Dictionary:
	if file==null or table.size()!=COUNT*24:return {"category":"unavailable","confidence":"none","surface_hint":"none"}
	var x:=float(xz.x)-_origin_x;var z:=float(xz.y)-_origin_z
	if x<0.0 or z<0.0 or x>_width or z>_height:return _outside()
	var ix:=clampi(floori(x/CELL),0,NX-1);var iz:=clampi(floori(z/CELL),0,NZ-1);var id:=iz*NX+ix
	var entry:=_tile(id)
	if entry.is_empty():return _outside()
	var q:=Vector2(x-ix*CELL,z-iz*CELL)
	var fs:PackedFloat32Array=entry.f;var si:PackedInt32Array=entry.i
	var best:=_sources
	for j in int(entry.n):
		var k:=7*j
		var candidate:=si[k]
		if candidate>=best or candidate<0:continue
		var a:=Vector2(fs[k+1],fs[k+2]);var b:=Vector2(fs[k+3],fs[k+4]);var c:=Vector2(fs[k+5],fs[k+6])
		if q.x<minf(a.x,minf(b.x,c.x))-.002 or q.x>maxf(a.x,maxf(b.x,c.x))+.002 or q.y<minf(a.y,minf(b.y,c.y))-.002 or q.y>maxf(a.y,maxf(b.y,c.y))+.002:continue
		var area:float=(b-a).cross(c-a)
		if absf(area)<1e-8:continue
		var e0:=(b-a).cross(q-a);var e1:=(c-b).cross(q-b);var e2:=(a-c).cross(q-c)
		# Exact/near shared boundaries pick the highest-ranked catalog index deterministically.
		var eps:=maxf(maxf(a.distance_to(b),b.distance_to(c)),c.distance_to(a))*.0005
		if (e0>=-eps and e1>=-eps and e2>=-eps) or (e0<=eps and e1<=eps and e2<=eps):best=candidate
	return _source(best,id) if best<_sources else _outside()
func stats()->Dictionary:
	return {"ready":file!=null and table.size()==COUNT*24,"source_count":_sources,"cached_tiles":cache.size(),"cached_bytes":cached_bytes,"reads":reads,"errors":errors}
