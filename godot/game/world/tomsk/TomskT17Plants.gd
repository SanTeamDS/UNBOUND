extends RefCounted
const PACK := "res://game/world/tomsk/TomskT17Plants.t17v"
const SHADER := preload("res://game/world/tomsk/TomskT17Plants.gdshader")
var models:Dictionary={}
var material:ShaderMaterial
var triangles:Dictionary={}
var errors:=0
const TREE_NEAR := ["tree:0:near","tree:1:near","tree:2:near"]
const TREE_FAR := ["tree:0:far","tree:1:far","tree:2:far"]
const PINE_NEAR := ["pine:0:near","pine:1:near"]
const PINE_FAR := ["pine:0:far","pine:1:far"]
const SHRUB_NEAR := ["shrub:0:near","shrub:1:near"]
const SHRUB_FAR := ["shrub:0:far","shrub:1:far"]
func load_plants(mobile:bool=false)->bool:
	var file:=FileAccess.open(PACK,FileAccess.READ)
	if file==null:return false
	if file.get_buffer(4).get_string_from_ascii()!="T17V" or file.get_32()!=1:return false
	var texn:=file.get_32();var count:=file.get_32()
	if texn>16*1024*1024 or texn<=0 or count!=15:return false
	var im:=Image.new()
	if im.load_png_from_buffer(file.get_buffer(texn))!=OK or im.get_size()!=Vector2i(2048,2048):return false
	if mobile:im.resize(1024,1024,Image.INTERPOLATE_LANCZOS)
	im.generate_mipmaps()
	material=ShaderMaterial.new();material.shader=SHADER
	material.set_shader_parameter("botanical_atlas",ImageTexture.create_from_image(im))
	material.set_shader_parameter("atlas_dimension",float(im.get_width()))
	for j in count:
		var ln:=file.get_32();var sz:=file.get_32()
		if ln==0 or ln>64 or sz>2*1024*1024 or sz<8:return false
		var name:=file.get_buffer(ln).get_string_from_ascii();var raw:=file.get_buffer(sz)
		if raw.size()!=sz:return false
		var nv:=raw.decode_u32(0);var ni:=raw.decode_u32(4)
		if nv<=0 or ni%3!=0 or ni<=0 or 8+36*nv+4*ni!=raw.size():return false
		var off:=8
		var pts:=raw.slice(off,off+12*nv).to_vector3_array();off+=12*nv
		var nn:=raw.slice(off,off+12*nv).to_vector3_array();off+=12*nv
		var uv:=raw.slice(off,off+8*nv).to_vector2_array();off+=8*nv
		var tint:=raw.slice(off,off+4*nv);off+=4*nv
		var inds:=raw.slice(off).to_int32_array()
		var colors:=PackedColorArray();colors.resize(nv)
		for k in nv:colors[k]=Color(tint[k*4]/255.,tint[k*4+1]/255.,tint[k*4+2]/255.,1.0)
		var a:Array=[];a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX]=pts;a[Mesh.ARRAY_NORMAL]=nn;a[Mesh.ARRAY_TEX_UV]=uv;a[Mesh.ARRAY_COLOR]=colors;a[Mesh.ARRAY_INDEX]=inds
		var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a);mesh.surface_set_material(0,material)
		if mesh.get_surface_count()!=1 or models.has(name):return false
		models[name]=mesh;triangles[name]=ni/3
	return file.get_position()==file.get_length() and models.size()==count
func key_for(kind:String,id:String,tier:int)->String:
	if kind=="verge_grass":return "grass:0:near"
	var count:=3 if kind=="tree" else 2
	var v:=(int(hash(id)) & 0x7fffffff)%count if tier<=1 else 0
	if kind=="tree":return TREE_NEAR[v] if tier==0 else TREE_FAR[v]
	if kind=="pine":return PINE_NEAR[v] if tier==0 else PINE_FAR[v]
	return SHRUB_NEAR[v] if tier==0 else SHRUB_FAR[v]
func tone(kind:String,source_tone:float)->Color:
	# Colors are intrinsic to T17 species. Preserve per-object T9 brightness as a neutral tint.
	var gray:=clampf(0.82+(source_tone-.7)*.54,.80,1.10)
	return Color(gray,gray,gray,1.0)
