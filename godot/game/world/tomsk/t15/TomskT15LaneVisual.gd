extends Node3D
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## T15 opaque, render-only intra-direction paint. Existing road surface/masks and T11 are untouched.
const ROOT := "res://game/world/tomsk/t15/"
const TILE := 500.
const ORIGIN := Vector2(-9913.5687275,-10646.9655605)
const COLS := 40
const ROWS := 43
const NEAR := 575.
var enabled:=false
var proposals:=false
var data:Dictionary={}
var pack:FileAccess
var active:Dictionary={}
var wanted:Dictionary={}
var queue:Array[int]=[]
var last_a:=Vector3(INF,INF,INF)
var last_b:=Vector3(INF,INF,INF)
var material:ShaderMaterial
var errors:=0
var peak_us:=0
func _ready()->void:
	name="TomskT15LaneVisual"
	var args:=RuntimeFlags.args()
	enabled=args.has("--tomsk-t15-visual") and args.has("--tomsk-t7-district-opt")
	proposals=enabled and args.has("--tomsk-t15-lane-proposals")
	if not enabled:set_process(false);return
	var j:Variant=JSON.parse_string(FileAccess.get_file_as_string(ROOT+"TomskT15Paint.index.json"))
	if not j is Dictionary or j.get("version")!=1 or int(j.get("cols",0))!=COLS or int(j.get("rows",0))!=ROWS:
		errors+=1;push_error("T15 invalid paint index");set_process(false);return
	for k:String in j.sectors:data[int(k)]=j.sectors[k]
	pack=FileAccess.open(ROOT+"TomskT15Paint.pack",FileAccess.READ)
	if pack==null:
		errors+=1;push_error("T15 missing paint pack");set_process(false);return
	material=ShaderMaterial.new()
	material.shader=preload("res://game/world/tomsk/t15/TomskT15LanePaint.gdshader")
	var path:="res://game/world/tomsk/TomskT7CityMacro.png"
	var imported:Texture2D=load(path) if ResourceLoader.exists(path) else null
	if imported!=null:material.set_shader_parameter("macro_noise",imported)
	else:
		var tx:=Image.load_from_file(path)
		if tx!=null and not tx.is_empty():
			tx.generate_mipmaps();material.set_shader_parameter("macro_noise",ImageTexture.create_from_image(tx))
		else:errors+=1;push_error("T15 missing licensed macro texture")
func origin(key:int)->Vector2:
	return ORIGIN+Vector2(key%COLS,floori(float(key)/COLS))*TILE
func distance_to_cell(key:int,pos:Vector3)->float:
	var a:Vector2=(Vector2(pos.x,pos.z)-origin(key)-Vector2.ONE*TILE*.5).abs()-Vector2.ONE*TILE*.5
	return Vector2(maxf(a.x,0.),maxf(a.y,0.)).length()
func prepare_focus(foot:Vector3,other:Vector3)->void:
	if not enabled or pack==null:return
	if last_a.distance_to(foot)<32. and last_b.distance_to(other)<32.:return
	last_a=foot;last_b=other;wanted.clear();queue.clear()
	for p in [foot,other]:
		var lo:=Vector2i(((Vector2(p.x,p.z)-ORIGIN-Vector2.ONE*NEAR)/TILE).floor())
		var hi:=Vector2i(((Vector2(p.x,p.z)-ORIGIN+Vector2.ONE*NEAR)/TILE).floor())
		for x in range(maxi(0,lo.x),mini(COLS-1,hi.x)+1):
			for z in range(maxi(0,lo.y),mini(ROWS-1,hi.y)+1):
				var key:int=z*COLS+x
				if not data.has(key) or distance_to_cell(key,p)>NEAR:continue
				if not proposals and int(data[key][2])==0:continue
				wanted[key]=true
	for k:int in active.keys():
		if not wanted.has(k):
			var n:Node=active[k];remove_child(n);n.queue_free();active.erase(k)
	for k:int in wanted:
		if not active.has(k):queue.append(k)
	queue.sort_custom(func(a:int,b:int)->bool:return minf(distance_to_cell(a,foot),distance_to_cell(a,other))<minf(distance_to_cell(b,foot),distance_to_cell(b,other)))
func load_cell(key:int)->void:
	var t0:=Time.get_ticks_usec()
	var ref:Array=data[key];pack.seek(int(ref[0]))
	var raw:=pack.get_buffer(int(ref[1])).decompress_dynamic(20*1024*1024,FileAccess.COMPRESSION_GZIP)
	if raw.size()<12 or raw.slice(0,4).get_string_from_ascii()!="T15P":
		errors+=1;return
	var n0:int=raw.decode_u32(4);var n1:int=raw.decode_u32(8)
	if n0!=int(ref[2]) or n1!=int(ref[3]) or raw.size()!=12+12*(n0+n1) or n0%3!=0 or n1%3!=0:
		errors+=1;return
	var n:int=n0+(n1 if proposals else 0)
	if n==0:return
	var xyz:=raw.slice(12,12+12*n).to_float32_array()
	var vertices:=PackedVector3Array();vertices.resize(n)
	var normals:=PackedVector3Array();normals.resize(n);normals.fill(Vector3.UP)
	for i in n:vertices[i]=Vector3(xyz[i*3],xyz[i*3+1],xyz[i*3+2])
	var arr:Array=[];arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX]=vertices;arr[Mesh.ARRAY_NORMAL]=normals
	var m:=ArrayMesh.new();m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr);m.surface_set_material(0,material)
	var host:=MeshInstance3D.new();host.name="T15Paint_%04d"%key
	var o:=origin(key);host.position=Vector3(o.x,0,o.y);host.mesh=m
	host.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;host.set_meta("count",floori(float(n)/3.))
	add_child(host);active[key]=host;peak_us=maxi(peak_us,Time.get_ticks_usec()-t0)
func _process(_delta:float)->void:
	if enabled and not queue.is_empty():load_cell(queue.pop_front())
func stats()->Dictionary:
	var tris:=0
	for n:Node in active.values():tris+=int(n.get_meta("count"))
	return {"enabled":enabled,"proposals":proposals,"sectors":data.size(),"active":active.size(),"pending":queue.size(),"paint_triangles":tris,"peak_cell_us":peak_us,"errors":errors}