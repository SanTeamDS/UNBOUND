extends RefCounted
## Read-only T23 citywide framework; query, not path automation.
## States deliberately separate dedicated paths/crossings from conditional
## shared roads and withheld source geometry. Never weld by XZ proximity.
const BASE:="res://game/world/tomsk/t23/"
const WIDTH:=40
const HEIGHT:=43
const SECTOR:=500.
const MAX_CACHE:=8
const MAX_BYTES:=32*1024*1024
var index:Dictionary={}
var sectors:Dictionary={}
var refs:Dictionary={}
var origin:=Vector2.ZERO
var archive:FileAccess
var cache:Dictionary={}
var sizes:Dictionary={}
var lru:Array[int]=[]
var errors:=0
var reads:=0
var hits:=0
var raw_cached:=0
var verified:Array=["supported_walk","supported_crossing","supported_sidewalk"]
func open()->bool:
	var v:Variant=JSON.parse_string(FileAccess.get_file_as_string(BASE+"TomskT23Walk.index.json"))
	if not v is Dictionary or v.get("schema",0)!=1:errors+=1;return false
	index=v;origin=Vector2(float(v.origin[0]),float(v.origin[1]))
	for key:String in v.sectors:sectors[int(key)]=v.sectors[key]
	for key:String in v.refs:refs[int(key)]=v.refs[key]
	archive=FileAccess.open(BASE+"TomskT23Walk.pack",FileAccess.READ)
	if archive==null or archive.get_buffer(8)!=PackedByteArray([84,50,51,87,1,0,0,0]):archive=null;errors+=1;return false
	return true
func sector_at(p:Vector2)->int:
	var c:=Vector2i(((p-origin)/SECTOR).floor())
	return c.y*WIDTH+c.x if c.x>=0 and c.x<WIDTH and c.y>=0 and c.y<HEIGHT else -1
func _get_owner(s:int)->Dictionary:
	if cache.has(s):
		hits+=1;lru.erase(s);lru.append(s);return cache[s]
	if archive==null or not sectors.has(s):return {}
	var d:Array=sectors[s]
	var off:=int(d[0]);var n:=int(d[1]);var enc:=int(d[2])
	if off<8 or n<=0 or off+n>archive.get_length() or enc<=0 or enc>MAX_BYTES:errors+=1;return {}
	archive.seek(off)
	var raw:=archive.get_buffer(n).decompress(enc,FileAccess.COMPRESSION_GZIP)
	if raw.size()!=enc:errors+=1;return {}
	var v:Variant=JSON.parse_string(raw.get_string_from_utf8())
	if not v is Dictionary or int(v.get("sector",-1))!=s or v.edges.size()!=int(d[3]) or v.features.size()!=int(d[4]) or v.proposals.size()!=int(d[5]):errors+=1;return {}
	while not lru.is_empty() and (lru.size()>=MAX_CACHE or raw_cached+enc>MAX_BYTES):
		var old:int=lru.pop_front();raw_cached-=int(sizes[old]);sizes.erase(old);cache.erase(old)
	cache[s]=v;sizes[s]=enc;lru.append(s);raw_cached+=enc;reads+=1
	return v
func _allowed(row:Dictionary,mode:String)->bool:
	return mode=="all" or verified.has(row.state) or (mode=="conditional" and row.state=="conditional_shared_local")
## For user inspection only. Exact source owners referenced by intersected sectors.
## "verified" = sampled source/support + skin, not surveyed or legal certification.
## "conditional" adds ordinary accessible local roads, never calls them sidewalks.
## "all" includes review source geometry and explicit unresolved proposals.
func query_sector(s:int,mode:String="verified")->Dictionary:
	var rows:Array=[];var anchors:Array=[];var proposals:Array=[]
	if s<0 or s>=WIDTH*HEIGHT or archive==null:return {"sector":s,"edges":rows,"features":anchors,"proposals":proposals}
	var owners:Array=refs.get(s,[]).duplicate()
	if not owners.any(func(v):return int(v)==s):owners.append(s)
	var ids:Dictionary={}
	for id:Variant in owners:
		var cell:=_get_owner(int(id))
		if cell.is_empty():continue
		for e:Dictionary in cell.edges:
			if e.tiles.any(func(v):return int(v)==s) and _allowed(e,mode) and not ids.has(e.id):ids[e.id]=true;rows.append(e)
		if int(id)==s:
			anchors.assign(cell.features)
			if mode=="all":proposals.assign(cell.proposals)
	rows.sort_custom(func(a,b):return str(a.id)<str(b.id))
	return {"sector":s,"edges":rows,"features":anchors,"proposals":proposals}
func connections(node_id:String,location:Vector2,mode:String="verified")->Array:
	var sec:=sector_at(location);var out:Array=[]
	if sec<0:return out
	for e:Dictionary in query_sector(sec,mode).edges:
		if e.u==node_id or e.v==node_id:
			if e.u==node_id and str(e.dirs).contains("+") or e.v==node_id and str(e.dirs).contains("-"):out.append(e)
	return out
## Nearest sampled source segment, never returns a new graph junction.
func nearest(location:Vector2,radius:float=12.,mode:String="verified")->Dictionary:
	if archive==null or radius<=0. or radius>100.:return {}
	var lo:=Vector2i(((location-Vector2.ONE*radius-origin)/SECTOR).floor())
	var hi:=Vector2i(((location+Vector2.ONE*radius-origin)/SECTOR).floor())
	var seen:Dictionary={};var best:=radius*radius;var result:Dictionary={}
	for z in range(maxi(0,lo.y),mini(HEIGHT-1,hi.y)+1):
		for x in range(maxi(0,lo.x),mini(WIDTH-1,hi.x)+1):
			for e:Dictionary in query_sector(z*WIDTH+x,mode).edges:
				if seen.has(e.id):continue
				seen[e.id]=true
				for i in range(1,e.coords.size()):
					var a:Array=e.coords[i-1];var b:Array=e.coords[i]
					var p:=Vector2(float(a[0]),float(a[2]));var q:=Vector2(float(b[0]),float(b[2]));var d:=q-p
					var k:=clampf((location-p).dot(d)/maxf(0.0000001,d.length_squared()),0.,1.);var hit:=p+d*k;var dist:=location.distance_squared_to(hit)
					if dist<best:
						best=dist
						var ground:Variant=null
						if a[1]!=null and b[1]!=null:ground=lerpf(float(a[1]),float(b[1]),k)
						result={"id":e.id,"kind":e.kind,"state":e.state,"distance_m":sqrt(dist),"xyz":[hit.x,ground,hit.y],"u":e.u,"v":e.v,"way":e.way,"segment":i-1,"source_connectivity_only":true}
	return result
## Exact known source feature ID in the cell containing a supplied XZ.
func feature_by_id(id:String,location:Vector2)->Dictionary:
	var s:=sector_at(location)
	if s<0:return {}
	for f:Dictionary in query_sector(s,"all").features:
		if f.id==id:return f
	return {}
func nearby_features(location:Vector2,radius:float=12.,kind:String="")->Array:
	var out:Array=[]
	if archive==null or radius<=0. or radius>100.:return out
	var lo:=Vector2i(((location-Vector2.ONE*radius-origin)/SECTOR).floor())
	var hi:=Vector2i(((location+Vector2.ONE*radius-origin)/SECTOR).floor())
	for z in range(maxi(0,lo.y),mini(HEIGHT-1,hi.y)+1):
		for x in range(maxi(0,lo.x),mini(WIDTH-1,hi.x)+1):
			for f:Dictionary in query_sector(z*WIDTH+x,"all").features:
				var dist:=location.distance_to(Vector2(float(f.xz[0]),float(f.xz[1])))
				if dist<=radius and (kind.is_empty() or f.kind==kind):out.append({"feature":f,"distance_m":dist})
	out.sort_custom(func(a,b):return float(a.distance_m)<float(b.distance_m))
	return out
func stats()->Dictionary:return {"ready":archive!=null,"owner_tiles":sectors.size(),"reference_tiles":refs.size(),"cache_entries":cache.size(),"cached_raw_bytes":raw_cached,"reads":reads,"hits":hits,"errors":errors}

