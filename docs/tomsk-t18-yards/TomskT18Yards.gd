extends Node3D
## Separate opt-in, visual-only yard/empty parking layer. Coordinates are already ground-fitted, not navigation data.
const BASE := "res://game/world/tomsk/TomskT18Yards"
const CELL := 256.0
const COLORS := {"rubber":"#ae806d","asphalt":"#74746c","pavers":"#a59c8e","chalk":"#d6d3bf","concrete":"#a09e90","paved":"#939085","sand":"#beaa84","gravel":"#9d9685","earth":"#9f8262","woodchips":"#9b7955","wall_brick":"#886756","wall_neutral":"#a09b92","gatepost":"#686c67"}
const CITY_ASPHALT := "res://game/world/tomsk/TomskT7CityAsphaltDiffuse.png"
const SURFACE_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 tint : source_color;
uniform int material_id = 0;
uniform bool has_city_asphalt = false;
uniform sampler2D city_asphalt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 world_uv;
varying vec3 world_pos;
void vertex(){world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;world_uv=world_pos.xz;}
vec2 city_hash(vec2 p){return fract(sin(vec2(dot(p,vec2(127.1,311.7)),dot(p,vec2(269.5,183.3))))*43758.5453);}
vec3 city_sample_asphalt(vec2 p) {
 vec2 v=vec2(p.x-p.y*.577350269,p.y*1.154700538)/12.;
 vec2 i=floor(v);vec2 f=fract(v);
 vec2 a=i;vec2 b=i+vec2(1.,0.);vec2 c=i+vec2(0.,1.);
 vec3 weights=vec3(1.-f.x-f.y,f.x,f.y);
 if(f.x+f.y>1.){a=i+vec2(1.);weights=vec3(f.x+f.y-1.,1.-f.y,1.-f.x);}
 weights=weights*weights*(3.-2.*weights);weights/=max(.0001,dot(weights,vec3(1.)));
 vec2 uv=p/3.8;vec2 dx=dFdx(p)/3.8;vec2 dy=dFdy(p)/3.8;
 return textureGrad(city_asphalt,uv+city_hash(a)*43.,dx,dy).rgb*weights.x
 +textureGrad(city_asphalt,uv+city_hash(b)*43.,dx,dy).rgb*weights.y
 +textureGrad(city_asphalt,uv+city_hash(c)*43.,dx,dy).rgb*weights.z;
}
float rand2(vec2 cell){vec3 q=fract(vec3(cell.xyx)*0.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
void fragment(){
 vec2 p=world_uv;
 float footprint=max(length(dFdx(p)),length(dFdy(p)));
 float fine=(rand2(floor(p*22.0))-.5)*(1.0-smoothstep(.018,.075,footprint));
 float tone=1.0+.065*fine;
 if(material_id==1){
   float row=floor(p.y/.16);vec2 tile=vec2(p.x/.32+mod(row,2.0)*.5,p.y/.16);
   vec2 local=abs(fract(tile)-.5);vec2 distance_to_joint=(.5-local)*vec2(.32,.16);
   float seam=1.0-smoothstep(.001,.008+footprint*.25,min(distance_to_joint.x,distance_to_joint.y));
   float near_joint=1.0-smoothstep(.035,.13,footprint);
   tone+=near_joint*(.065*(rand2(floor(tile))-.5)-.16*seam);
 }else if(material_id==2){
   tone+=.055*fine;
 }else if(material_id==3){
   tone+=.045*(rand2(floor(p*5.))-.5)*(1.0-smoothstep(.06,.18,footprint));
 }
 if(material_id==4){
   float h=world_pos.y/.095;vec2 brick=vec2((world_pos.x+world_pos.z)/.24+mod(floor(h),2.)*.5,h);
   float bw=max(length(dFdx(brick)),length(dFdy(brick)));vec2 bx=abs(fract(brick)-.5);
   float seam=smoothstep(.43,.495,max(bx.x,bx.y))*(1.-smoothstep(.15,.80,bw));
   tone+=.08*(rand2(floor(brick))-.5)*(1.-smoothstep(.3,1.,bw))-.17*seam;
 }
 ALBEDO=tint.rgb*tone;ROUGHNESS=1.0;
 if(material_id==2 && has_city_asphalt){ALBEDO=city_sample_asphalt(p);ROUGHNESS=.91;}
}
"""
var cells:Dictionary={}
var pack:FileAccess
var active:Dictionary={}
var pending:Array[String]=[]
var mats:Dictionary={}
var enabled:=false
var errors:=0
var triangles_live:=0
var focus_a:=Vector2(INF,INF)
var focus_b:=Vector2(INF,INF)
func _ready()->void:
	name="TomskT18Yards"
	enabled=OS.get_cmdline_user_args().has("--tomsk-t18-yards")
	set_process(false)
	if not enabled:return
	var info:Variant=JSON.parse_string(FileAccess.get_file_as_string(BASE+".index.json"))
	if not info is Dictionary or int(info.get("schema",0))!=1:
		errors+=1;push_error("T18 yards: invalid index");return
	cells=info.cells
	pack=FileAccess.open(BASE+".pack",FileAccess.READ)
	if pack==null:
		errors+=1;push_error("T18 yards: missing source pack");return
	var yard_shader:=Shader.new();yard_shader.code=SURFACE_SHADER
	var city_tex:Texture2D=null
	if ResourceLoader.exists(CITY_ASPHALT):city_tex=load(CITY_ASPHALT)
	for k:String in COLORS:
		var mat:=ShaderMaterial.new();mat.shader=yard_shader;mat.set_shader_parameter("tint",Color(COLORS[k]))
		mat.set_shader_parameter("material_id",1 if k=="pavers" else 2 if k=="asphalt" else 3 if k=="rubber" else 4 if k=="wall_brick" else 0)
		if k=="asphalt" and city_tex!=null:
			mat.set_shader_parameter("city_asphalt",city_tex);mat.set_shader_parameter("has_city_asphalt",true)
		mats[k]=mat
		if k=="asphalt" or k=="pavers" or k=="concrete" or k=="paved":mats["lot_"+k]=mat
func prepare_focus(a:Vector3,b:Vector3)->void:
	if not enabled or pack==null:return
	var aa:=Vector2(a.x,a.z);var bb:=Vector2(b.x,b.z)
	if aa.distance_to(focus_a)<16. and bb.distance_to(focus_b)<16.:return
	focus_a=aa;focus_b=bb
	var radius:=250. if (OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--tomsk-t7-mobile-budget")) else 430.
	var wants:Dictionary={}
	for pt:Vector2 in [aa,bb]:
		var lo:=Vector2i(((pt-Vector2.ONE*radius)/CELL).floor());var hi:=Vector2i(((pt+Vector2.ONE*radius)/CELL).floor())
		for j in range(lo.y,hi.y+1):
			for i in range(lo.x,hi.x+1):
				var tag:="%d:%d"%[i,j]
				if not cells.has(tag):continue
				var org:=Vector2(i,j)*CELL;var d:=pt.distance_to(pt.clamp(org,org+Vector2.ONE*CELL));if d>radius:continue
				wants[tag]=minf(float(wants.get(tag,INF)),d)
	for tag:String in active.keys():
		if not wants.has(tag):
			var item:MeshInstance3D=active[tag];triangles_live-=int(item.get_meta("triangles"));remove_child(item);item.queue_free();active.erase(tag)
	pending.clear()
	for k:String in wants:
		if not active.has(k):pending.append(k)
	pending.sort_custom(func(i:String,j:String)->bool:return float(wants[i])<float(wants[j]) if wants[i]!=wants[j] else i<j)
	set_process(not pending.is_empty())
func _process(_delta:float)->void:
	if not pending.is_empty():_install_tile(pending.pop_front())
	if pending.is_empty():set_process(false)
func _install_tile(tag:String)->void:
	if not cells.has(tag) or active.has(tag):return
	var mesh:=ArrayMesh.new();var count:=0;var entry:Dictionary=cells[tag]
	for kind:String in entry:
		var d:Array=entry[kind];var n:=int(d[3]);var raw_size:=int(d[2])
		if not mats.has(kind) or raw_size!=n*36 or n<=0 or raw_size>33554432 or int(d[0])+int(d[1])>pack.get_length():errors+=1;return
		pack.seek(int(d[0]))
		var raw:=pack.get_buffer(int(d[1])).decompress(raw_size,FileAccess.COMPRESSION_GZIP)
		if raw.size()!=raw_size:errors+=1;return
		var xyz:=raw.to_float32_array();var verts:=PackedVector3Array();var normals:=PackedVector3Array()
		verts.resize(n*3);normals.resize(n*3)
		for i in verts.size():
			verts[i]=Vector3(xyz[i*3],xyz[i*3+1],xyz[i*3+2])
		for i in range(0,verts.size(),3):
			var norm:Vector3=(verts[i+1]-verts[i]).cross(verts[i+2]-verts[i]).normalized()
			if norm.y<0.:norm=-norm
			normals[i]=norm;normals[i+1]=norm;normals[i+2]=norm
		var arrays:=[];arrays.resize(Mesh.ARRAY_MAX);arrays[Mesh.ARRAY_VERTEX]=verts;arrays[Mesh.ARRAY_NORMAL]=normals
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays);mesh.surface_set_material(mesh.get_surface_count()-1,mats[kind]);count+=n
	if count==0:return
	var inst:=MeshInstance3D.new();inst.name="YardCell_"+tag.replace(":","_");inst.mesh=mesh
	inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;inst.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	inst.set_meta("triangles",count);add_child(inst);active[tag]=inst;triangles_live+=count
func stats()->Dictionary:
	return {"enabled":enabled,"errors":errors,"source_cells":cells.size(),"active":active.size(),"pending":pending.size(),"triangles":triangles_live}

