extends Node3D
## Visual-only original T10 detail in existing XZ world metres. No bodies or navigation.
const ROOT := "res://game/world/tomsk/"
const SHADER := preload("res://game/world/tomsk/TomskT10Streets.gdshader")
const BASE := [Color("#8d826c"), Color("#9e9c92"), Color("#aaa69b"), Color("#c2bfb2")]
var index: Dictionary = {}
var origin := Vector2.ZERO
var archive: FileAccess
var materials: Array[ShaderMaterial] = []
var active: Dictionary = {}
var pending: Array[int] = []
var last_a := Vector2i(-200,-200)
var last_b := Vector2i(-200,-200)
var built := 0
var bad := 0
func _ready() -> void:
	name = "TomskT10Streets"
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROOT+"TomskT10Streets.index.json"))
	if not doc is Dictionary or doc.get("schema",0)!=1:
		push_error("T10 street index missing or unsupported");bad+=1;return
	for key: String in doc.sectors: index[int(key)]=doc.sectors[key]
	origin=Vector2(float(doc.origin[0]),float(doc.origin[1]))
	archive=FileAccess.open(ROOT+"TomskT10Streets.pack",FileAccess.READ)
	if archive==null or archive.get_buffer(8)!=PackedByteArray([84,49,48,83,1,0,0,0]):
		push_error("T10 street pack missing or unsupported");archive=null;bad+=1;return
	for i in BASE.size():
		var m:=ShaderMaterial.new();m.shader=SHADER
		m.set_shader_parameter("tint",BASE[i]);m.set_shader_parameter("finish",i);materials.append(m)
	set_process(false)
func _load_sector(sec:int)->void:
	var data:Dictionary=index[sec]
	var mesh:=ArrayMesh.new()
	for layer:String in data:
		var entry:Array=data[layer]
		var offset:=int(entry[0]);var size:=int(entry[1]);var count:=int(entry[2])*3
		if count<=0 or offset<8 or offset+size>archive.get_length() or count>300000:
			bad+=1;push_error("T10 street sector header out of range");return
		archive.seek(offset)
		var raw:=archive.get_buffer(size).decompress(count*12,FileAccess.COMPRESSION_DEFLATE)
		if raw.size()!=count*12:bad+=1;push_error("T10 street sector decompression");return
		var vals:=raw.to_float32_array()
		var pos:=PackedVector3Array();var normals:=PackedVector3Array()
		pos.resize(count);normals.resize(count)
		for j in count:pos[j]=Vector3(vals[3*j],vals[3*j+1],vals[3*j+2])
		for j in range(0,count,3):
			var n:=((pos[j+2]-pos[j]).cross(pos[j+1]-pos[j])).normalized()
			normals[j]=n;normals[j+1]=n;normals[j+2]=n
		var a:=[];a.resize(Mesh.ARRAY_MAX);a[Mesh.ARRAY_VERTEX]=pos;a[Mesh.ARRAY_NORMAL]=normals
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a);mesh.surface_set_material(mesh.get_surface_count()-1,materials[int(layer)])
	var visual:=MeshInstance3D.new();visual.mesh=mesh
	visual.name="StreetDetail_%04d"%sec
	@warning_ignore("integer_division")
	visual.position=Vector3(origin.x+float(sec%40)*500.,0.,origin.y+float(sec/40)*500.)
	visual.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(visual);active[sec]=visual;built+=1
func _cell(p:Vector3)->Vector2i:return Vector2i(((Vector2(p.x,p.z)-origin)/500.).floor())
func prepare_focus(foot:Vector3,vehicle:Vector3)->void:
	if archive==null:return
	var a:=_cell(foot);var b:=_cell(vehicle)
	if a==last_a and b==last_b:return
	last_a=a;last_b=b
	var wanted:Dictionary={}
	for centre:Vector2i in [a,b]:
		for z in range(maxi(0,centre.y-1),mini(42,centre.y+1)+1):
			for x in range(maxi(0,centre.x-1),mini(39,centre.x+1)+1):
				var s:=x+40*z
				if index.has(s):wanted[s]=true
	for s:int in active.keys():
		if not wanted.has(s):
			var old:Node=active[s];remove_child(old);old.queue_free();active.erase(s)
	pending.clear()
	for s:int in wanted: 
		if not active.has(s):pending.append(s)
	set_process(not pending.is_empty())
func _process(_delta:float)->void:
	if pending.is_empty():set_process(false);return
	_load_sector(pending.pop_front())
	if pending.is_empty():set_process(false)
func stats()->Dictionary:return {"indexed":index.size(),"active":active.size(),"built":built,"pending":pending.size(),"errors":bad}

