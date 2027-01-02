extends Node3D
## Contact particles are local presentation only. Four short-lived preallocated emitters.
var emitters:Array[CPUParticles3D]=[]
var cursor:=0
var count:=0
func _ready()->void:
	var mat:=StandardMaterial3D.new();mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;mat.vertex_color_use_as_albedo=true
	mat.vertex_color_is_srgb=true;mat.billboard_mode=BaseMaterial3D.BILLBOARD_ENABLED;mat.billboard_keep_scale=true
	var im:=Image.create_empty(32,32,false,Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var r:float=Vector2(x-15.5,y-15.5).length()/15.5
			im.set_pixel(x,y,Color(1,1,1,pow(maxf(0.,1.-r*r),2.)))
	mat.albedo_texture=ImageTexture.create_from_image(im)
	var q:=QuadMesh.new();q.size=Vector2(.065,.065);q.material=mat
	for i in 4:
		var em:=CPUParticles3D.new()
		em.emitting=false;em.one_shot=true;em.explosiveness=.88;em.amount=6;em.lifetime=.32
		em.mesh=q;em.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		em.local_coords=false;em.direction=Vector3.UP;em.spread=55;em.scale_amount_min=.40;em.scale_amount_max=1.1
		em.fixed_fps=30;em.speed_scale=1.;em.visibility_aabb=AABB(Vector3(-1,-1,-1),Vector3(2,2,2))
		var grad:=Gradient.new();grad.set_color(0,Color.WHITE);grad.set_color(1,Color(1,1,1,0));em.color_ramp=grad
		add_child(em);emitters.append(em)
func puff(at:Vector3,mat:String,weight:float)->void:
	var e:=emitters[cursor];cursor=(cursor+1)%emitters.size();e.global_position=at+Vector3.UP*.025
	var wet:=mat=="wet"
	e.color=Color(.74,.87,.91,.7) if wet else Color(.66,.59,.46,.38)
	e.gravity=Vector3.DOWN*(2.5 if wet else .35)
	e.initial_velocity_min=.22 if wet else .12;e.initial_velocity_max=(1.05 if wet else .57)*weight
	e.restart();e.emitting=true;count+=1
