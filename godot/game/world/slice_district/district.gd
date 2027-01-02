extends Node3D
## Permanently resident major architectural silhouettes; distance-batched dressing.
## Unit-scale solids & actual contact shapes share exactly the same transforms.
const Palette=preload("res://game/world/slice_district/palette.gd")
const PROP=preload("res://game/world/slice_district/loose_prop.gd")
const LAMP=preload("res://game/world/slice_district/breakaway_lamp.gd")
# Main cameras include layer 15. Rear-view cameras only see layer 1.
const FINE_DETAIL := 1 << 14
# Only fixed, opaque finishes with back-face culling and no vertex motion.
# Wet roads, alpha masks, foliage and distance-limited details stay separate.
const SHARED_DEPTH := [
	"painted_matte", "painted_satin", "metalwork", "glazing", "cast",
	"brick", "bricklit", "whitewash", "light",
]
var mat:Dictionary={};var geometry:Dictionary={};var batch:Dictionary={};var shape_cache:Dictionary={}
var palette_lookup:Dictionary={}
var vertex_tints:Dictionary={}
var facade_data := {}
var base_transform:=Transform3D.IDENTITY
var static_world:=StaticBody3D.new()
var curb_support:=StaticBody3D.new()
var night_active:=false
var wetness:=0.0
var cover := preload("RainCover.gd").new()
var water_map := preload("RiversideWater.gd").new()
var canopy_positions := PackedVector3Array()
var rainfall:=0.0
var local_rain:=true
var detail:=2;var density:=1;var weather:=0;var enable_lamps:=true;var enable_effects:=true
var detail_nodes:Array[MultiMeshInstance3D]=[]
var plant_nodes:Array[MultiMeshInstance3D]=[]
var foliage := ShaderMaterial.new()
var surface_batches: Dictionary[MultiMeshInstance3D, String] = {}
var reflection_batches: Dictionary[MultiMeshInstance3D, String] = {}
var close_materials: Dictionary[String, ShaderMaterial] = {}
var skyline := preload("HarborSkyline.gd").new()
var street := preload("StreetLighting.gd").new()
var lanterns:Array[OmniLight3D]=[]
var rain:GPUParticles3D
var watcher:Node3D
var road_paint: ShaderMaterial
var road_finish := ShaderMaterial.new()
var batches:=0;var pieces:=0;var touches:=0;var props:=0
var rng:=RandomNumberGenerator.new()
# The same original geometry is emitted once, in body-local batches for movable props.
var _captured:RigidBody3D
var _captured_batch:Dictionary={}
var _captured_tints:Dictionary={}
var _bike_count:=0;var _crate_count:=0;var _lamp_count:=0;var _pallet_count:=0
func _flat(key:String,color:String,rough:float=.75,metal:float=.0)->StandardMaterial3D:
	var m:=StandardMaterial3D.new();m.resource_name=key;m.albedo_color=Color(color);m.roughness=rough;m.metallic=metal;mat[key]=m;return m
func _palette()->void:
	mat.brick=Palette.photo("brick",Color("#cfb5a6"),.37,.67)
	mat.bricklit=Palette.photo("brick",Color("#e6d3ac"),.49,.6)
	mat.cast=Palette.photo("concrete",Color("#d2cebf"),.4,.58)
	mat.whitewash=Palette.photo("concrete",Color("#eee6d4"),.34,.4)
	mat.setts=Palette.photo("pavers",Color("#c1bba8"),.50,.65)
	mat.asphalt=Palette.photo("asphalt",Color("#b1b1b4"),.29,.55)
	for a in [
		["quay","#335458",.55,.18],["iron","#3c4848",.54,.48],["zinc","#899492",.47,.56],
		["copper","#897765",.48,.53],["sill","#d3c7ac",.77,0],["star","#e2ce9d",.80,0],
		["granite","#9f9e92",.91,0],["base","#5d605d",.89,0],["roof","#586467",.64,.15],
		["red","#a3634b",.73,.08],["awning","#4a6d60",.93,0],["canvas","#d5c7a6",.96,0],
		["window","#4b6770",.23,.42],["slate","#32484d",.28,.32],["glint","#849696",.35,.27],
		["oak","#967655",.85,0],["bark","#69604d",.90,0],["earth","#685f4a",.94,0],
		["paint","#c8b680",.81,0],["stripe","#d8d2ba",.82,0],["light","#f1dfb8",.45,.09],
		["room","#b49e75",.48,.1],["maroon","#89594b",.65,.18]]:
		_flat(a[0],a[1],a[2],a[3])
	# A break changes a prepared material reference, never allocates a new
	# material or searches children during the collision callback.
	var dead_bulb:StandardMaterial3D=mat.light.duplicate();dead_bulb.resource_name="light_extinguished";dead_bulb.emission_enabled=false;mat.light_extinguished=dead_bulb
	var leaf:=_flat("leaf","#ffffff");leaf.albedo_texture=load(Palette.TEX+"ash_spray.png");leaf.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR;leaf.alpha_scissor_threshold=.43;leaf.cull_mode=BaseMaterial3D.CULL_DISABLED;leaf.backlight_enabled=true;leaf.backlight=Color(.10,.12,.06)
	var glass:=_flat("tint","#91b7bb",.22,.08);glass.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;glass.albedo_color=Color(.49,.65,.66,.23)
	var windows := ShaderMaterial.new()
	windows.shader = preload("storefront.gdshader")
	windows.set_shader_parameter("atlas", preload("textures/shop_interiors.jpg"))
	windows.set_shader_parameter("grime", mat.cast.albedo_texture)
	mat.storefront = windows
	var signs := ShaderMaterial.new()
	signs.shader = preload("signage.gdshader")
	signs.set_shader_parameter("atlas", preload("textures/enamel_signs.jpg"))
	mat.signage = signs
	# Four shared PBR finishes for small opaque solids. Actual instance colour is
	# carried by the MultiMesh to avoid one submission per swatch and sector.
	for a in [["painted_matte",.85,.02],["painted_satin",.58,.22],["metalwork",.47,.54],["glazing",.27,.39]]:
		var pm:=_flat(a[0],"#ffffff",a[1],a[2]);pm.vertex_color_use_as_albedo=true;pm.vertex_color_is_srgb=true
	for k in ["quay","iron","zinc","copper","sill","star","granite","base","roof","red","awning","canvas","window","slate","glint","oak","bark","earth","paint","stripe","maroon"]:
		var o:StandardMaterial3D=mat[k]
		palette_lookup[k]="glazing" if o.roughness<.40 else ("metalwork" if o.metallic>=.4 else ("painted_satin" if o.roughness<.75 else "painted_matte"))
	var bm:=BoxMesh.new();bm.size=Vector3.ONE;geometry.box=bm
	var cm:=CylinderMesh.new();cm.top_radius=.5;cm.bottom_radius=.5;cm.height=1;cm.radial_segments=12;cm.rings=0;geometry.tube=cm
	var qm:=QuadMesh.new();qm.size=Vector2.ONE;geometry.quad=qm
	# ash_spray alpha bounds are (40,55)..(221,246) in 256². Keep padding
	# for filtered mips and the original pivot, including the bottom edge.
	var spray := QuadMesh.new()
	spray.size = Vector2(208,224) / 256.0
	spray.center_offset = Vector3(0,-16,0) / 256.0
	leaf.uv1_scale = Vector3(spray.size.x,spray.size.y,1)
	leaf.uv1_offset = Vector3(24,32,0) / 256.0
	geometry.spray = spray
	foliage.shader = preload("foliage.gdshader")
	foliage.set_shader_parameter("spray",leaf.albedo_texture)
	foliage.set_shader_parameter("crop",Vector4(leaf.uv1_scale.x,leaf.uv1_scale.y,leaf.uv1_offset.x,leaf.uv1_offset.y))
	# Separate bark from other matte cylinders so railings never sway.
	palette_lookup.erase("bark")
	var branch := ShaderMaterial.new()
	branch.shader = preload("branch.gdshader")
	branch.set_shader_parameter("bark",mat.bark.albedo_color)
	var noise := FastNoiseLite.new()
	noise.seed = 5402
	noise.frequency = 0.092
	noise.fractal_octaves = 4
	var grain := noise.get_seamless_image(256,256)
	grain.convert(Image.FORMAT_R8)
	grain.generate_mipmaps()
	branch.set_shader_parameter("grain",ImageTexture.create_from_image(grain))
	mat.bark = branch
	road_finish.shader = preload("asphalt.gdshader")
	road_finish.set_shader_parameter("wear", preload("textures/road_wear.png"))
	road_finish.set_shader_parameter("aggregate", mat.asphalt.albedo_texture)
	road_finish.set_shader_parameter("relief", mat.asphalt.normal_texture)
	road_finish.set_shader_parameter("finish", mat.asphalt.roughness_texture)
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		road_finish.set_shader_parameter("cloud_map",preload("res://game/sky/kloofendal.exr"))
		# A single batch per sector, with no solid sides or shadow casters.
		var decal := PlaneMesh.new()
		decal.size = Vector2.ONE
		geometry.marking = decal
		road_paint = ShaderMaterial.new()
		road_paint.shader = preload("marking.gdshader")
		water_map.bind_road(road_finish, road_paint)
		road_paint.set_shader_parameter("cloud_map",preload("res://game/sky/kloofendal.exr"))
		road_paint.set_shader_parameter("wear", mat.cast.albedo_texture)
		road_paint.set_shader_parameter("grit", mat.asphalt.normal_texture)
		mat.marking = road_paint
		palette_lookup.paint = "marking"
		palette_lookup.stripe = "marking"
	else:
		# Retain a single tinted batch per sector on Mobile.
		var lines := _flat("road_lines","#ffffff",0.79)
		lines.vertex_color_use_as_albedo = true
		lines.vertex_color_is_srgb = true
		palette_lookup.paint = "road_lines"
		palette_lookup.stripe = "road_lines"
func _local(x:float,z:float,yaw:float=0)->void:
	base_transform=Transform3D(Basis(Vector3.UP,yaw),Vector3(x,0,z))

# Keep street rows narrow so a camera or a shadow cascade can reject an
# entire facade. Central fittings must not widen a row across the courtyard.
func _street_sector(at: Vector3) -> Vector2i:
	if absf(at.x) >= 26.0:
		return Vector2i(1 if at.x > 0 else -1, 0)
	if absf(at.z) >= 22.0:
		return Vector2i(0, 1 if at.z > 0 else -1)
	return Vector2i.ZERO

func _geom(kind:String,m:String,pos:Vector3,size:Vector3,angle:Basis,rank:int=0,tile:int=-1)->Transform3D:
	var w:=base_transform*Transform3D(angle,pos)
	var t:=Transform3D(w.basis.scaled_local(size),w.origin)
	var gx:=floori((w.origin.x+52)/34.0);var gz:=floori((w.origin.z+44)/30.0)
	var sm:String=palette_lookup.get(m,m)
	# Keep each permanent crown and trunk together at its planted origin.
	# A sector boundary could split one tree while grouping distant trees
	# across the entire courtyard. Keep the existing LOD origins for rank 1.
	if rank == 0 and sm in ["leaf", "bark"]:
		gx = roundi(base_transform.origin.x * 100.0)
		gz = roundi(base_transform.origin.z * 100.0)
	# Sparse permanent surfaces cost more as one draw per sector. Keep
	# distance-limited groups spatial so their visibility origins stay intact.
	if rank == 0 and sm in ["glazing","cast","storefront","signage","marking","setts","asphalt","brick","bricklit","whitewash","light"]:
		gx = 0
		gz = 0
	# Group permanent opaque fittings by street. Never move a distance
	# cutoff by changing the bounds of rank 1/2 detail or moving foliage.
	elif rank == 0 and sm in ["painted_matte","painted_satin","metalwork"]:
		var sector := _street_sector(w.origin)
		gx = sector.x
		gz = sector.y
	var k:="%s/%s/%d/%d/%d"%[sm,kind,gx,gz,rank]
	if _captured:
		k="%s/%s/%d"%[sm,kind,rank]
		if not _captured_batch.has(k):_captured_batch[k]=[]
		_captured_batch[k].append(t)
		if sm!=m:
			if not _captured_tints.has(k):_captured_tints[k]=[]
			_captured_tints[k].append(mat[m].albedo_color)
		pieces+=1;return w
	if tile >= 0:
		# Stable across sector rebuilds, independent of the district decoration RNG.
		var seed_value := float(hash(w.origin) & 65535) / 65536.0
		if not facade_data.has(k):
			facade_data[k] = []
		facade_data[k].append(Color(tile, seed_value, 0, 0))
		if m == "storefront" and tile < 5:
			street.window(t,seed_value)
	if sm!=m:
		if not vertex_tints.has(k):vertex_tints[k]=[]
		var tint: Color = mat[m].albedo_color
		# Standard materials decode vertex_color_is_srgb. Custom paint uses linear COLOR.
		vertex_tints[k].append(tint.srgb_to_linear() if kind == "marking" else tint)
	if not batch.has(k):batch[k]=[]
	batch[k].append(t);pieces+=1;return w
func _shape(kind:String,w:Transform3D,size:Vector3,support:bool=false)->void:
	var key:="%s|%.3f %.3f %.3f"%[kind,size.x,size.y,size.z]
	if not shape_cache.has(key):
		if kind=="tube":
			var c:=CylinderShape3D.new();c.height=size.y;c.radius=size.x*.5;shape_cache[key]=c
		else:
			var b:=BoxShape3D.new();b.size=size;shape_cache[key]=b
	var cs:=CollisionShape3D.new();cs.shape=shape_cache[key];cs.transform=w;(_captured if _captured else (curb_support if support else static_world)).add_child(cs);touches+=1
func _capture_begin(body:RigidBody3D)->void:
	_captured=body;base_transform=Transform3D.IDENTITY
func _capture_finish()->void:
	for k:String in _captured_batch:
		var p:=k.split("/");var material:=p[0];var kind:=p[1];var rank:=int(p[2])
		var transforms:Array=_captured_batch[k];var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.mesh=geometry[kind]
		mm.use_colors=_captured_tints.has(k);mm.instance_count=transforms.size()
		for i in transforms.size():
			mm.set_instance_transform(i,transforms[i])
			if mm.use_colors:mm.set_instance_color(i,_captured_tints[k][i])
		var n:=MultiMeshInstance3D.new();n.name="%s_%s_%d"%[material,kind,rank];n.multimesh=mm;n.material_override=mat[material];n.set_meta("rank",rank)
		if "--capture-layout" in OS.get_cmdline_user_args():
			n.set_meta("qa_cpu_layout",transforms)
			if mm.use_colors:n.set_meta("qa_cpu_color",_captured_tints[k])
		if rank>0:
			n.layers=FINE_DETAIL;n.visibility_range_end=44. if rank==1 else 26.;n.visibility_range_end_margin=3.0
			n.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;detail_nodes.append(n)
		_captured.add_child(n);batches+=1
	_captured_batch.clear();_captured_tints.clear();_captured=null
func box(m:String,p:Vector3,s:Vector3,solid:bool=false,rot:Vector3=Vector3.ZERO,rank:int=0)->void:
	if road_paint and not solid and m in ["paint","stripe"]:
		_geom("marking",m,p,Vector3(s.x,1.0,s.z),Basis.from_euler(rot),rank)
		return
	var w:=_geom("box",m,p,s,Basis.from_euler(rot),rank)
	if solid:_shape("box",w,s,m=="setts")
	if solid and rank==0 and m in ["base","iron"] and w.origin.y-s.y*0.5 < 0.03:
		cover.footprint(w,s)
func tube(m:String,p:Vector3,d:float,h:float,solid:bool=false,rank:int=0)->void:
	var s:=Vector3(d,h,d);var w:=_geom("tube",m,p,s,Basis.IDENTITY,rank)
	if solid:_shape("tube",w,s)
	if solid and rank==0 and m=="base" and w.origin.y-h*0.5 < 0.03:
		cover.footprint(w,s)
func rod(m:String,a:Vector3,b:Vector3,width:float,solid:bool=false,rank:int=0)->void:
	var vec:=b-a;var s:=Vector3(width,vec.length(),width);var basis:=Basis(Quaternion(Vector3.UP,vec.normalized()));var w:=_geom("tube",m,(a+b)*.5,s,basis,rank)
	if solid:_shape("tube",w,s)
func sign_panel(id:int,p:Vector3,w:float,yaw:float=0.0)->void:
	var yawbasis:=Basis(Vector3.UP,yaw);var h:=w*.25
	box("iron",p,Vector3(w+.08,h+.07,.09),false,Vector3(0,yaw,0))
	_geom("quad","signage",p+yawbasis.z*.052,Vector3(w,h,1),yawb(yaw),0,id)
func yawb(a:float)->Basis:return Basis(Vector3.UP,a)
func _window(x:float,y:float,z:float,w:float,h:float,n:int)->void:
	box("base",Vector3(x,y,z+.035),Vector3(w+.22,h+.16,.07))
	box("iron",Vector3(x,y,z+.084),Vector3(w+.10,h+.08,.075))
	var tile := posmod(n,5) if y < 3.0 else 5 + posmod(n,3)
	_geom("quad","storefront",Vector3(x,y,z+.152),Vector3(w-.14,h-.13,1),Basis.IDENTITY,0,tile)
	# Glass plane, sill with reveal and warm top transom distinguish lit interiors.
	box("sill",Vector3(x,y-h*.5-.045,z+.125),Vector3(w+.29,.115,.25),h>1.8)
	box("iron",Vector3(x,y,z+.164),Vector3(.055,h,.04))
	box("iron",Vector3(x,y+h*.19,z+.164),Vector3(w,.055,.04))
	if n%3==0:
		for i in range(4):box("granite",Vector3(x,y+h*.33-.065*i,z+.158),Vector3(w-.11,.034,.02),false,Vector3.ZERO,1)
func _roof_unit(x:float,z:float,h:float)->void:
	box("base",Vector3(x,h+.10,z),Vector3(1.7,.2,1.3),true)
	box("zinc",Vector3(x,h+.51,z),Vector3(1.6,.62,1.16),true)
	for i in range(8):box("iron",Vector3(x-.62+i*.17,h+.51,z+.596),Vector3(.065,.42,.028),false,Vector3.ZERO,1)
	box("sill",Vector3(x,h+.84,z),Vector3(1.67,.075,1.22),true)
func building(x:float,z:float,w:float,d:float,h:float,yaw:float,typ:int,shop:int)->void:
	_local(x,z,yaw)
	var wall:String=["brick","whitewash","bricklit","cast"][typ%4];var f:=d*.5
	box(wall,Vector3(0,h*.5,0),Vector3(w,h,d),true)
	box("base",Vector3(0,.27,0),Vector3(w+.12,.54,d+.12),true)
	box("roof",Vector3(0,h+.075,0),Vector3(w+.45,.15,d+.45),true)
	for side in [-1,1]:
		box("cast",Vector3(side*(w*.5-.085),h+.26,0),Vector3(.17,.28,d),true)
		box("cast",Vector3(0,h+.26,side*(d*.5-.085)),Vector3(w-.34,.28,.17),true)
		var xx:float=side*(w*.5-.25)
		tube("zinc",Vector3(xx,h*.50,f+.135),.13,h-.38,true)
		for y in range(1,ceili(h),2):box("base",Vector3(xx,y,f+.11),Vector3(.19,.035,.23),false,Vector3.ZERO,1)
	var bays:=maxi(2,roundi(w/3.3));var span:=w/bays;var floors:=maxi(1,floori((h-3.1)/2.65));var industrial:=typ%2==0
	# Shopfront/canopy, visibly closed doorway and robust collision on projecting fascia.
	for i in range(bays):
		var bx:float=-w*.5+span*(i+.5)
		if i==0:
			box("quay",Vector3(bx,1.38,f+.102),Vector3(1.44,2.77,.2),true)
			box("slate",Vector3(bx,1.65,f+.215),Vector3(1.06,1.67,.03))
			box("oak",Vector3(bx,.41,f+.217),Vector3(1.1,.60,.038))
			box("zinc",Vector3(bx+.41,1.12,f+.255),Vector3(.045,.28,.08),false)
		else:
			_window(bx,1.44,f,span-.49,1.95,i+typ)
		box("cast",Vector3(bx-span*.5+.09,h*.5,f+.055),Vector3(.21,h,.11),true)
	for fl in range(floors):
		var yy:=5.28+fl*2.7
		if yy+1.04>h:break
		for i in range(bays):
			_window(-w*.5+(i+.5)*span,yy,f,span-.65,1.75,i+fl+typ)
		box("sill",Vector3(0,yy-1.11,f+.08),Vector3(w+.15,.15,.17),true)
	# Opposite side and both end walls get glazing and structural masonry too.
	for side in [-1,1]:
		for j in range(maxi(1,floori(d/3.3))):
			var zz:float=-d*.5+(j+.53)*d/maxi(1,floori(d/3.3))
			for fl in range(maxi(1,floori(h/3))):
				var yy:float=1.6+fl*2.8
				box("iron",Vector3(side*(w*.5+.055),yy,zz),Vector3(.11,1.65,1.5))
				box("window" if j%2==0 else "slate",Vector3(side*(w*.5+.12),yy,zz),Vector3(.026,1.46,1.31))
				box("iron",Vector3(side*(w*.5+.145),yy,zz),Vector3(.027,.059,1.35))
				box("sill",Vector3(side*(w*.5+.11),yy-.89,zz),Vector3(.23,.13,1.66),true)
	for i in range(bays):
		box("iron",Vector3(-w*.5+(i+.5)*span,2.09,-f-.045),Vector3(span-.43,1.44,.09))
		box("slate",Vector3(-w*.5+(i+.5)*span,2.09,-f-.10),Vector3(span-.61,1.25,.04))
	_awning(w,f,industrial)
	sign_panel(shop,Vector3(0,3.64,f+.14),minf(w-1.3,5.25))
	_roof_unit(-w*.25,-d*.13,h+.16)
	if w>11.0:_roof_unit(w*.22,-d*.19,h+.16)
	preload("RoofDressing.gd").add(self,w,d,h,typ,shop)
	if industrial:
		var big:=minf(4.4,h*.58)
		sign_panel(8,Vector3(-w*.5-.1,h*.68,-d*.06),big,-PI/2)
func _awning(w:float,f:float,industrial:bool)->void:
	var aw:=minf(w-1,8.0);var cx:=w*.5-aw*.5-.4
	var color:="quay" if industrial else "awning"
	cover.add(base_transform * Transform3D(Basis.IDENTITY, Vector3(cx,3.04,f+.73)), Vector2(aw,1.52))
	box(color,Vector3(cx,3.04,f+.73),Vector3(aw,.12,1.52),true,Vector3(.11,0,0))
	if not industrial:
		for j in range(ceili(aw/.56)):
			var wx:float=cx-aw*.5+.14+j*.56
			box("canvas",Vector3(wx,3.104,f+.73),Vector3(.20,.015,1.50),false,Vector3(.11,0,0))
	box(color,Vector3(cx,2.89,f+1.465),Vector3(aw,.16,.07),true)

func market_clock(x:float,z:float)->void:
	_local(x,z,PI)
	# Civic market clock rises above the roof; fluted columns & copper lantern,
	# bolted clock hands read correctly from the yard and do not use UI text.
	var zf:=6.35
	box("brick",Vector3(0,8.48,zf),Vector3(3.88,7.0,1.43),true)
	for side in [-1,1]:
		box("cast",Vector3(side*2.00,9.24,zf+.79),Vector3(.32,6.20,.32),true)
		box("sill",Vector3(side*1.78,9.43,zf+.86),Vector3(.13,5.51,.22),true)
	box("sill",Vector3(0,12.05,zf),Vector3(4.44,.24,1.87),true)
	box("quay",Vector3(0,12.45,zf),Vector3(3.84,.58,1.55),true)
	box("copper",Vector3(0,12.80,zf),Vector3(3.22,.19,1.44),true)
	var cen:=Vector3(0,10.48,zf+.86);var faced:=Basis(Vector3.RIGHT,PI/2)
	var wt:=_geom("tube","iron",cen,Vector3(1.95,.15,1.95),faced);_shape("tube",wt,Vector3(1.95,.15,1.95))
	_geom("tube","canvas",cen+Vector3.BACK*.093,Vector3(1.75,.09,1.75),faced)
	for j in range(12):
		var a:=TAU*j/12.;var point:=cen+Vector3(sin(a)*.70,cos(a)*.70,.15)
		box("quay",point,Vector3(.04,.142,.03),false,Vector3(0,0,-a))
	var pivot:=cen+Vector3.BACK*.169
	rod("iron",pivot,pivot+Vector3(.32,.23,0),.062);rod("iron",pivot+Vector3.BACK*.029,pivot+Vector3(-.43,.39,.029),.043)
func balconies(x:float,z:float,yaw:float,w:float,d:float,yy:=4.31)->void:
	_local(x,z,yaw)
	for side in [-1,1]:
		var bx:float=side*w*.25;var zz:=d*.5
		box("cast",Vector3(bx,yy,zz+.64),Vector3(3.13,.185,1.35),true)
		rod("iron",Vector3(bx-1.48,yy+1.06,zz+1.25),Vector3(bx+1.48,yy+1.06,zz+1.25),.061,true)
		for j in range(9):rod("quay",Vector3(bx-1.46+j*.365,yy+.08,zz+1.25),Vector3(bx-1.46+j*.365,yy+1.05,zz+1.25),.044,true)
		for s in [-1,1]:
			rod("iron",Vector3(bx+s*1.46,yy+1.06,zz+.09),Vector3(bx+s*1.46,yy+1.06,zz+1.25),.058,true)
			rod("quay",Vector3(bx+s*1.30,yy-.94,zz+.06),Vector3(bx+s*1.30,yy-.11,zz+1.08),.072,true)
func tree(x:float,z:float,height:float,seed_i:int)->void:
	canopy_positions.append(Vector3(x, height*.72, z))
	_local(x,z);rng.seed=seed_i
	# Keep the original frame collider. Raise only the visible assembly on paving.
	var frame := base_transform.translated_local(Vector3(0,.044,0))
	var size := Vector3(1.34,.08,1.34)
	_shape("box",frame,size)
	cover.footprint(frame,size)
	if absf(x)>20.0 or absf(z)>20.0:
		base_transform.origin.y = 0.058
	box("iron",Vector3(0,.044,0),size)
	box("earth",Vector3(0,.09,0),Vector3(1.18,.025,1.18))
	for i in range(-4,5):box("iron",Vector3(i*.11,.113,0),Vector3(.034,.024,1.05),false,Vector3.ZERO,1)
	base_transform.origin.y = 0.0
	var trunkh:=height*.65;rod("bark",Vector3.ZERO,Vector3(.09,trunkh,.08),.27,true)
	for j in range(10):
		var a:=j*2.3999+seed_i*.01;var outward:=Vector3(cos(a),0,sin(a));var frac:=j/10.0
		var b:=outward*(1.60-frac*.81)+Vector3.UP*(trunkh+.2+frac*(height*.34))
		var start:=Vector3(.06,trunkh*.5+frac*trunkh*.38,.04)
		rod("bark",start,b,.095-frac*.045,true)
		var fork:=b.lerp(start,.26)+Vector3(-outward.z,.40,outward.x)*.64;rod("bark",b.lerp(start,.52),fork,.052)
		for n in range(14):
			var az:=rng.randf_range(-PI,PI);var q:=b+Vector3(cos(az)*rng.randf_range(.1,.77),rng.randf_range(-.36,.74),sin(az)*rng.randf_range(.1,.77))
			var bs:=Basis.from_euler(Vector3(rng.randf_range(-.56,.54),az,rng.randf_range(-.81,.81)))
			var sc:=rng.randf_range(.95,1.70)
			_geom("quad","leaf",q,Vector3(sc,sc,1),bs,0 if n<9 else 1)
func bench(x:float,z:float,yaw:float)->void:
	_local(x,z,yaw)
	for side in [-.73,.73]:
		box("iron",Vector3(side,.23,0),Vector3(.10,.46,.59),true)
		box("iron",Vector3(side,.59,-.19),Vector3(.075,.57,.07),true,Vector3(-.12,0,0))
	for j in range(5):box("oak",Vector3(0,.47,-.20+.101*j),Vector3(1.78,.07,.092),true)
	for j in range(3):box("oak",Vector3(0,.65+.11*j,-.23-.014*j),Vector3(1.78,.083,.045),true)
func lamp(x:float,z:float,dir:float,real_light:bool,floor_y:float=0.)->void:
	_local(x,z);base_transform.origin.y=floor_y
	var post:=LAMP.new();post.name="lamp_%02d"%_lamp_count;_lamp_count+=1;add_child(post);post.initialize(base_transform)
	_capture_begin(post)
	tube("base",Vector3(0,.17,0),.31,.34,true);tube("iron",Vector3(0,2.4,0),.13,4.52,true)
	rod("iron",Vector3(0,4.42,0),Vector3(dir*.86,4.78,0),.084,true)
	box("iron",Vector3(dir*.94,4.78,0),Vector3(.59,.15,.29),true)
	box("light",Vector3(dir*.94,4.692,0),Vector3(.48,.036,.214))
	_capture_finish()
	post.bulb=get_node(str(post.name)+"/light_box_0") as MultiMeshInstance3D;post.dead_bulb=mat.light_extinguished
	post.extinguished.connect(street.extinguish.bind(street.emitters.size()))
	street.lamp(Vector3(x+dir*.94,4.65+floor_y,z),real_light)
	if real_light:
		var l := OmniLight3D.new()
		l.position = Vector3(x+dir,4.4,z)
		l.light_color = Color("#ffd3a0")
		l.omni_range = 9
		l.light_energy = 1.35
		if RenderingServer.get_current_rendering_method() == "forward_plus":
			l.omni_range = 10.5
			l.omni_attenuation = 1.65
			l.light_specular = 0.72
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 22
		l.distance_fade_length = 8
		if RenderingServer.get_current_rendering_method() == "mobile":
			# Mobile shades the car shell dynamically, static ground uses the IES map.
			l.light_cull_mask = 1 << 17
		post.lantern=l
		add_child(l)
		lanterns.append(l)
func rail(x:float,z:float,w:float,yaw:float)->void:
	_local(x,z,yaw);var n:=maxi(1,ceili(w/2.1))
	for i in range(n+1):tube("iron",Vector3(-w/2+w*i/n,.54,0),.088,1.08,true)
	for y in [.31,.96]:rod("zinc",Vector3(-w*.5,y,0),Vector3(w*.5,y,0),.067,true)
func tower(x:float,z:float)->void:
	_local(x,z);var leg:=2.03
	for a in [-1,1]:
		for b in [-1,1]:
			box("cast",Vector3(a*2.3,.28,b*2.3),Vector3(.9,.56,.9),true)
			rod("quay",Vector3(a*2.3,.56,b*2.3),Vector3(a*1.68,8.48,b*1.68),.22,true)
	for s in [-1,1]:
		for y in [1.0,4.3]:
			rod("iron",Vector3(-leg,y,s*leg),Vector3(leg,y+3.45,s*leg),.087,true);rod("iron",Vector3(leg,y,s*leg),Vector3(-leg,y+3.45,s*leg),.087,true)
			rod("iron",Vector3(s*leg,y,-leg),Vector3(s*leg,y+3.45,leg),.087,true)
	tube("iron",Vector3(0,8.15,0),5.24,.22,true);tube("quay",Vector3(0,10.22,0),4.82,4.09,true)
	for y in [8.31,9.37,10.41,11.44,12.25]:tube("zinc",Vector3(0,y,0),4.91,.083,true)
	tube("roof",Vector3(0,12.40,0),5.14,.20,true);tube("iron",Vector3(0,12.59,0),1.00,.24,true)
	sign_panel(13,Vector3(0,10.52,2.43),3.22)
func factory(x:float,z:float)->void:
	building(x,z,24.,10.,7.4,0,0,0)
	_local(x,z)
	# Offset sawtooth glazing and broad angled roofs identify the old assembly hall.
	for j in range(4):
		var px:float=-9.+j*6.
		box("window",Vector3(px-2.62,8.23,-.1),Vector3(.17,1.57,9.4),true)
		box("roof",Vector3(px,8.14,-.1),Vector3(5.83,.21,9.8),true,Vector3(0,0,-.268))
		for k in range(7):box("zinc",Vector3(px-2.75,8.23,-4.55+k*1.46),Vector3(.10,1.60,.07),false,Vector3.ZERO,1)
	# Kiln stack with a heavy plinth, paired metal bands and radial crown.
	tube("brick",Vector3(9.73,7.88,-4.72),1.42,15.77,true)
	for y in [3.8,7.08,11.78,14.93,15.69]:tube("iron",Vector3(9.73,y,-4.72),1.49,.12,true)
	tube("sill",Vector3(9.73,15.94,-4.72),1.71,.23,true)
	sign_panel(1,Vector3(-7.74,5.57,5.13),3.36)
func shelter(x:float,z:float,yaw:float)->void:
	_local(x,z,yaw)
	# Open, brace-supported stop. Glass is only at the two visible windscreens.
	var hh:=2.56
	cover.add(base_transform.translated_local(Vector3.UP*hh),Vector2(4.96,1.82))
	for ax in [-2.27,2.27]:
		for az in [-.73,.65]:
			box("iron",Vector3(ax,.055,az),Vector3(.23,.11,.21),true)
			box("quay",Vector3(ax,hh*.5,az),Vector3(.093,hh,.093),true)
	box("iron",Vector3(0,hh+.01,0),Vector3(4.91,.13,1.77),true,Vector3(.06,0,0))
	box("zinc",Vector3(0,hh+.094,0),Vector3(4.96,.053,1.82),true,Vector3(.06,0,0))
	box("quay",Vector3(0,2.42,.84),Vector3(4.9,.26,.061),true)
	sign_panel(5,Vector3(-.72,2.39,.892),1.75)
	for ax in [-1.12,1.12]:
		box("tint",Vector3(ax,1.22,-.72),Vector3(2.15,1.85,.044),true)
		box("zinc",Vector3(ax,1.2,-.68),Vector3(2.15,.032,.028))
	box("quay",Vector3(0,1.24,-.72),Vector3(.065,2.15,.065),true)
	box("tint",Vector3(-2.27,1.22,-.06),Vector3(.044,1.85,1.20),true)
	# Waiting seat mounted entirely inside the shelter.
	for side in [-.82,.82]:box("iron",Vector3(side,.23,-.33),Vector3(.11,.46,.54),true)
	for i in range(4):box("oak",Vector3(0,.49,-.52+i*.11),Vector3(2.36,.087,.10),true)
	sign_panel(9,Vector3(1.48,1.61,-.65),1.)
func cycle(x:float,z:float,yaw:float,paint:String)->void:
	_local(x,z,yaw)
	var bicycle:=PROP.new();bicycle.name="bike_%02d"%_bike_count;_bike_count+=1;add_child(bicycle);bicycle.initialize_capture("bike",base_transform,15.)
	_capture_begin(bicycle)
	# Actual 3D rims around open centres, not an opaque wheel plane.
	for side in [-1,1]:
		var c:=Vector3(0,.345,side*.54)
		for j in range(14):
			var a:=TAU*j/14.;var b:=TAU*(j+1)/14.;var va:=Vector3(0,cos(a),sin(a));var vb:=Vector3(0,cos(b),sin(b))
			rod("iron",c+va*.327,c+vb*.327,.048,false)
			if j%2==0:rod("zinc",c,c+va*.317,.011,false,1)
		var rot:=Basis(Vector3.FORWARD,PI/2);_shape("tube",base_transform*Transform3D(rot,c),Vector3(.69,.055,.69))
	for seg in [[Vector3(0,.34,-.53),Vector3(0,.66,-.42)],[Vector3(0,.66,-.42),Vector3(0,.79,.16)],[Vector3(0,.79,.16),Vector3(0,.32,0)],[Vector3(0,.32,0),Vector3(0,.66,-.42)],[Vector3(0,.32,0),Vector3(0,.34,.54)],[Vector3(0,.34,.54),Vector3(0,.79,.16)]]:rod(paint,seg[0],seg[1],.043,true)
	rod("iron",Vector3(0,.66,-.42),Vector3(0,1.02,-.52),.038,true);rod("iron",Vector3(-.22,1.04,-.52),Vector3(.22,1.04,-.52),.035,true)
	box("base",Vector3(0,.88,.17),Vector3(.15,.077,.27),true)
	# Visible double-leg centre stand keeps the parked cycle near upright without locks.
	for side in [-1,1]:rod("iron",Vector3(side*.035,.32,.08),Vector3(side*.14,.015,.11),.024,true)
	_capture_finish();bicycle.sleeping=true
func crate_stack(x:float,z:float,yaw:float,floor_y:float)->void:
	_local(x,z,yaw);base_transform.origin.y=floor_y
	var pallet_pose:=base_transform
	var pallet:=PROP.new();pallet.name="pallet_%02d"%_pallet_count;_pallet_count+=1;add_child(pallet)
	pallet.initialize_capture("pallet",pallet_pose,18.)
	_capture_begin(pallet)
	for side in [-1,1]:
		box("oak",Vector3(side*.39,.057,0),Vector3(.14,.11,1.02),true)
	# Six *visible* contiguous deck slats, with 15 mm gaps. Their same-height
	# bearing surface is one contact manifold, not six parallel box contacts.
	# Outer dimensions, height and both open fork channels are unchanged.
	for i in range(6):box("oak",Vector3(0,.14,-.43+i*.17),Vector3(1.33,.07,.155))
	_shape("box",Transform3D(Basis.IDENTITY,Vector3(0,.14,-.005)),Vector3(1.33,.07,1.005))
	_capture_finish()
	for i in range(3):
		var cx:float=-.34+i%2*.67;var cy:float=.37+floori(i/2.)*.40
		var crate:=PROP.new();crate.name="pallet_crate_%02d"%_crate_count;_crate_count+=1;add_child(crate)
		crate.initialize_capture("crate",pallet_pose*Transform3D(Basis.IDENTITY,Vector3(cx,cy,0)),7.8)
		_capture_begin(crate)
		box("oak",Vector3.ZERO,Vector3(.65,.39,.73),true)
		for zside in [-1,1]:
			for j in range(3):box("base",Vector3(0,-.12+j*.111,zside*.37),Vector3(.59,.015,.018))
			for j in [-1,1]:box("canvas",Vector3(j*.26,0,zside*.38),Vector3(.065,.38,.025))
		_capture_finish()
	base_transform=pallet_pose
func _roads(offset_z:=0.0, driveway:=false)->void:
	# Two-block service loop: east/west Quay Street at z=12; side streets x=+/-23;
	# former goods lane behind the public court at z=-20. No invisible obstruction.
	_local(0,offset_z)
	box("asphalt",Vector3(0,.004,13.50),Vector3(88,.008,10.95))
	box("asphalt",Vector3(0,.005,-20.3),Vector3(88,.010,8.65))
	for s in [-1,1]:box("asphalt",Vector3(s*23.42,.006,-3.5),Vector3(9.85,.012,33.2))
	# Pavements have a real 11 cm curb; leave junctions and a long accessible driveway open.
	for id in [[0,21.10,89,4.06],[0,-25.99,89,2.42],[-30.10,-4.3,3.8,40.5],[30.10,-4.3,3.8,40.5]]:
		if driveway and id[0]==0:
			for side in [-1,1]:
				box("setts",Vector3(side*24.75,.058,id[1]),Vector3(39.5,.116,id[3]),true)
		else:
			box("setts",Vector3(id[0],.058,id[1]),Vector3(id[2],.116,id[3]),true)
	for i in range(-4,5):
		var xx:float=i*8.
		if absf(absf(xx)-24)<4.:continue
		box("paint",Vector3(xx,.018,13.5),Vector3(3.43,.008,.105))
	for side in [-1,1]:
		for z in [-12.5,-5.7,1.15,7.8]:box("paint",Vector3(side*23.5,.018,z),Vector3(.11,.008,2.8))
	for x in [-24.2,23.4]:
		for j in range(7):box("stripe",Vector3(x-2.7+j*.83,.02,16.76),Vector3(.38,.008,2.65))
	for x in [-33.,1.4,34.2]:
		tube("iron",Vector3(x,.017,13.92),.75,.024)
		for k in range(5):box("base",Vector3(x-.22+k*.105,.036,13.92),Vector3(.021,.008,.34),false,Vector3.ZERO,2)

func _city(on_course:bool)->void:
	_roads()
	factory(0,-32.35)
	building(-19.1,-33.5,12.1,10.4,8.65,0,1,3)
	building(20.3,-32.86,14.3,9.6,6.65,0,2,14)
	building(-14.18,29.24,13.20,11.33,7.94,PI,1,2)
	building(-.23,30.2,13.2,13.29,10.24,PI,0,10)
	building(14.03,29.18,14.22,11.29,8.13,PI,3,4)
	building(-37.1,-9.18,15.50,9.21,6.5,PI*.5,0,5)
	building(-37.4,8.02,16.20,9.8,7.98,PI*.5,1,12)
	building(38.1,-6.32,14.67,10.71,7.94,-PI*.5,1,11)
	building(37.85,10.67,12.25,10.3,6.40,-PI*.5,2,3)
	tower(-36.0,-29.3);market_clock(-.23,30.2)
	balconies(38.1,-6.32,-PI*.5,14.67,10.71);balconies(-19.1,-33.5,0,12.1,10.4)
	for a in [[-15.9,-8.4,5.5],[16.65,4.12,5.33],[-16.7,3.02,5.91],[15.65,-9.9,5.79],[-22.4,21.2,6.34],[22.8,21.2,5.71],[2.5,21.37,5.66],[-27.,-26.1,5.93],[31.3,-19.8,6.31]]:
		tree(a[0],a[1],a[2],absi(roundi(a[0]*137+a[1]*97)))
	for a in [[-14.9,1.7,-PI/2],[15.93,1.74,PI/2],[-16.0,20.56,PI],[12.68,20.51,PI]]:bench(a[0],a[1],a[2])
	for a in [[-15.87,8.1,1,true,0.],[16.45,8.0,-1,true,0.],[-16.4,-16.0,1,true,0.],[16.85,-16.01,-1,true,0.],[-25.56,19.7,1,false,.116],[26.4,-24.99,-1,false,.116]]:lamp(a[0],a[1],a[2],a[3],a[4])
	shelter(-8.67,6.8,0);cycle(-13.31,7.33,-.28,"quay");cycle(-14.18,7.1,-.38,"red");crate_stack(12.86,-22.87,.05,0.);crate_stack(-29.5,-19.0,.37,.116);rail(13.45,7.63,4.2,0);rail(17.18,-10.9,7.0,PI/2)
	# Tall brick dock floodwall has a visible coping and reinforcement pilasters.
	# Inaccessible facilities beyond the wall are not empty playable streets.
	# Keep the east and south sides open to the course.
	for side in ([-1] if on_course else [-1,1]):
		_local(side*46.1,0,PI/2)
		box("bricklit",Vector3(0,2.25,0),Vector3(80.95,4.50,.50),true)
		box("cast",Vector3(0,4.56,0),Vector3(81.0,.12,.65),true)
		for j in range(-5,6):box("cast",Vector3(j*7.7,2.22,0),Vector3(.32,4.44,.68),true)
		_local(0,side*40.58,0)
		box("bricklit",Vector3(0,2.25,0),Vector3(92.7,4.5,.50),true)
		box("cast",Vector3(0,4.56,0),Vector3(92.75,.12,.65),true)
		for j in range(-6,7):box("cast",Vector3(j*7.35,2.22,0),Vector3(.32,4.44,.68),true)
	_local(0,0)
	for a in [[-2.51,16.6],[18.7,9.30],[18.7,10.54],[17.7,12.12],[-9.35,19.4],[32.18,4.1]]:
		_loose("cone",Vector3(a[0],.14,a[1]))
	for a in [[-13.6,19.59],[14.5,19.65],[-30.11,4.2]]:_loose("bin",Vector3(a[0],.19,a[1]))
	for a in [[-32.05,-15.92],[26.9,-24.16],[34.0,-20.]]:_loose("crate",Vector3(a[0],.19,a[1]))
	# Vary dense decorative street dressing without changing character contacts.
	for i in range(54):
		var x:float=rng.randf_range(-42,42);var z:float=rand_sign(i)*(21.9+rng.randf_range(-.45,1.1))
		box("oak",Vector3(x,.123,z),Vector3(.066,.008,.14),false,Vector3(0,i*1.36,0),2)
func rand_sign(i:int)->float:return 1. if i%2==0 else -1.
func _loose(kind:String,at:Vector3)->void:
	var p:=PROP.new();p.name="%s_%02d"%[kind,props];add_child(p);p.initialize(kind,at,mat);props+=1
func setup(actor:Node3D,on_course:=false)->void:
	watcher=actor;name="RiversideDockworks";rng.seed=5402;static_world.name="ArchitectureCollisions";static_world.collision_layer=1;static_world.collision_mask=0;add_child(static_world)
	curb_support.name="CurbSupport";curb_support.collision_layer=1|32;curb_support.collision_mask=0
	curb_support.set_meta("surface","dry");add_child(curb_support)
	_palette();_city(on_course);props+=_bike_count+_crate_count+_pallet_count
	if not on_course:
		pieces += skyline.build(self)
		batches += 1
	cover.finish(mat.setts)
	street.finish(self, road_finish, mat.setts, road_paint)
	# Opaque static boxes and cylinders have identical depth passes
	# regardless of albedo. Keep their visible materials and RT inputs.
	var casters: Dictionary = {}
	const EMPTY: Array = []
	var capture_layout := "--capture-layout" in OS.get_cmdline_user_args()
	for k:String in batch:
		var p:=k.split("/");var kind:String=p[1];var material:String=p[0];var rank:=int(p[4])
		var transforms: Array = batch[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = geometry.spray if material == "leaf" else geometry[kind]
		var colors: Array = vertex_tints.get(k, EMPTY)
		var custom: Array = facade_data.get(k, EMPTY)
		var tinted := not colors.is_empty()
		var decorated := not custom.is_empty()
		mm.use_colors = tinted
		mm.use_custom_data = decorated
		mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			mm.set_instance_transform(i,transforms[i])
			if decorated:
				mm.set_instance_custom_data(i, custom[i])
			if tinted:
				mm.set_instance_color(i, colors[i])
		var node:=MultiMeshInstance3D.new();node.name="%s_%s_%s_%s_%d"%[material,kind,p[2],p[3],rank];node.multimesh=mm;node.material_override=mat[material];node.set_meta("rank",rank)
		if capture_layout:
			node.set_meta("qa_cpu_layout", transforms)
			if tinted:
				node.set_meta("qa_cpu_color", colors)
		if rank>0:node.visibility_range_end=44. if rank==1 else 26.;node.visibility_range_end_margin=3.0
		if rank>0:node.layers=FINE_DETAIL
		if material in ["leaf","bark"]:
			node.extra_cull_margin = 0.5
			plant_nodes.append(node)
			if material == "leaf":
				node.material_override = foliage
		if material == "setts":
			cover.paving.append(node)
			node.material_override = cover.tiles
		if material == "asphalt":
			node.material_override = road_finish
		if rank == 0 and kind in ["box", "tube", "quad"] and material not in ["leaf", "tint"]:
			reflection_batches[node] = material
		if kind == "box" and material in ["brick","bricklit","cast","whitewash"]:
			surface_batches[node] = material
		if kind in ["quad","marking"] or rank>0:node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if rank == 0 and kind in ["box","tube"] and material in SHARED_DEPTH:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for pose: Transform3D in transforms:
				var sector := _street_sector(pose.origin)
				# Facades use the four axial keys. Split the courtyard into
				# four diagonal keys so local lights skip unrelated casters.
				if sector == Vector2i.ZERO:
					sector = Vector2i(1 if pose.origin.x >= 0.0 else -1, 1 if pose.origin.z >= 0.0 else -1)
				var cell := Vector3i(sector.x, int(kind == "tube"), sector.y)
				if not casters.has(cell):
					casters[cell] = []
				casters[cell].append(pose)
		add_child(node);batches+=1;if rank>0:detail_nodes.append(node)
	for cell: Vector3i in casters:
		_add_shadow_batch(geometry.box if cell.y == 0 else geometry.tube, casters[cell], capture_layout)
	batch.clear();vertex_tints.clear();facade_data.clear();_rain_setup();_select_surfaces();apply_modes()

func _add_shadow_batch(mesh: Mesh, poses: Array, capture_layout: bool) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = poses.size()
	for i in poses.size():
		mm.set_instance_transform(i, poses[i])
	var caster := MultiMeshInstance3D.new()
	caster.name = "DistrictShadow_%d" % batches
	caster.multimesh = mm
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	caster.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if capture_layout:
		caster.set_meta("qa_cpu_layout", poses)
	add_child(caster)
	batches += 1

func _select_surfaces() -> void:
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var detailed := detail == 2 and (forward or wetness > 0.0)
	for node in surface_batches:
		var key := surface_batches[node]
		if detailed and not close_materials.has(key):
			var source: StandardMaterial3D = mat[key]
			var shader := ShaderMaterial.new()
			shader.shader = preload("masonry.gdshader")
			shader.set_shader_parameter("roofs",cover.texture)
			if forward:
				shader.set_shader_parameter("cloud_map",preload("res://game/sky/kloofendal.exr"))
			shader.set_shader_parameter("base_color", source.albedo_texture)
			shader.set_shader_parameter("relief", source.normal_texture)
			shader.set_shader_parameter("finish", source.roughness_texture)
			shader.set_shader_parameter("repeats", source.uv1_scale.x)
			shader.set_shader_parameter("grain", mat.asphalt.normal_texture)
			shader.set_shader_parameter("variation", mat.cast.albedo_texture)
			close_materials[key] = shader
			_sync_surface(key)
		node.material_override = close_materials[key] if detailed else mat[key]

func _sync_surface(key: String) -> void:
	var source: StandardMaterial3D = mat[key]
	var shader := close_materials[key]
	shader.set_shader_parameter("tint", source.albedo_color)
	shader.set_shader_parameter("strength", source.normal_scale)
	shader.set_shader_parameter("rough", source.roughness)
	shader.next_pass = source.next_pass

func _rain_setup()->void:
	rain=GPUParticles3D.new();rain.name="LocalRain";rain.amount=380;rain.lifetime=.67;rain.preprocess=.55;rain.local_coords=false;rain.visibility_aabb=AABB(Vector3(-14,-10,-14),Vector3(28,24,28));rain.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var proc:=ParticleProcessMaterial.new();proc.emission_shape=ParticleProcessMaterial.EMISSION_SHAPE_BOX;proc.emission_box_extents=Vector3(9,.35,9);proc.direction=Vector3(.12,-1,.06).normalized();proc.initial_velocity_min=14;proc.initial_velocity_max=17;proc.spread=2.8;proc.gravity=Vector3(0,-2,0)
	var line:=BoxMesh.new();line.size=Vector3(.014,.22,.014)
	var drop:=StandardMaterial3D.new();drop.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;drop.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;drop.albedo_color=Color(.68,.77,.85,.40);line.material=drop;rain.process_material=proc;rain.draw_pass_1=line;rain.emitting=false;add_child(rain)
func _process(_dt:float)->void:
	if is_instance_valid(rain) and rain.emitting and is_instance_valid(watcher):rain.global_position=watcher.global_position+Vector3.UP*7.7
func _update_wet_materials()->void:
	mat.storefront.set_shader_parameter("wetness",wetness)
	if road_paint:
		road_paint.set_shader_parameter("wetness", wetness)
	cover.apply(wetness,detail)
	for facade in close_materials.values():
		facade.set_shader_parameter("water",wetness)
		facade.set_shader_parameter("rain",rainfall if enable_effects else 0.0)
	water_map.apply_weather(mat.asphalt, wetness, rainfall, enable_effects and detail > 0)
	Palette.wet_asphalt(mat.asphalt, wetness)
	road_finish.set_shader_parameter("tint", mat.asphalt.albedo_color)
	road_finish.set_shader_parameter("strength", mat.asphalt.normal_scale)
	road_finish.set_shader_parameter("rough", mat.asphalt.roughness)
	road_finish.set_shader_parameter("wetness", wetness)
	if road_finish.next_pass != mat.asphalt.next_pass:
		road_finish.next_pass = mat.asphalt.next_pass
	Palette.wet_pavers(mat.setts, wetness)

func apply_modes()->void:
	road_finish.set_shader_parameter("detail", detail)
	foliage.set_shader_parameter("flutter",detail > 0)
	if road_paint:
		road_paint.set_shader_parameter("detailed",detail == 2)
	for n in detail_nodes:n.visible=int(n.get_meta("rank"))<=density
	for key in ["brick","bricklit","cast","whitewash","setts","asphalt"]:
		Palette.set_detail(mat[key], detail)
	mat.storefront.set_shader_parameter("detail",detail)
	_apply_conditions(true)

func _apply_conditions(update_lights: bool) -> void:
	_update_wet_materials()
	var lit := night_active and enable_lamps
	if update_lights:
		for key in ["light","room"]:
			mat[key].emission = Color("#edc28b")
			mat[key].emission_enabled = lit
			mat[key].emission_energy_multiplier = 1.6 if key == "light" else 0.45
		mat.storefront.set_shader_parameter("night",night_active)
		mat.storefront.set_shader_parameter("lights_on",lit)
		mat.signage.set_shader_parameter("lights_on",lit)
		skyline.material.set_shader_parameter("lamps",enable_lamps)
	street.apply(road_finish,mat.setts,lit,enable_effects and detail > 0,rainfall)
	if cover.tiles.next_pass != mat.setts.next_pass:
		cover.tiles.next_pass = mat.setts.next_pass
	if update_lights:
		if road_paint:
			road_paint.set_shader_parameter("street_lit",lit)
		else:
			# Mobile batches road paint separately from the other tinted solids.
			mat.road_lines.emission_enabled = lit
			mat.road_lines.emission = Color("#d8c59d")
			mat.road_lines.emission_energy_multiplier = 0.075
		for l in lanterns: l.visible = lit and not l.has_meta("broken")
	if is_instance_valid(rain):
		rain.amount_ratio=[.42,.67,1.0][detail]*rainfall;rain.emitting=rainfall>0.0 and local_rain and enable_effects;rain.visible=rain.emitting
		set_process(rain.emitting)
func set_density(v:int)->void:density=clampi(v,0,2);apply_modes()
func set_detail_level(v:int)->void:
	detail=clampi(v,0,2)
	_select_surfaces()
	apply_modes()
func set_weather_mode(v:int)->void:
	weather=clampi(v,0,2)
	apply_weather_state(weather==1,1.0 if weather==2 else 0.0,1.0 if weather==2 else 0.0,true)
func apply_weather_state(night:bool,wet:float,rate:float,use_local_rain:bool=false)->void:
	# Drying changes every tick. Keep the water map exact without reapplying
	# window emission, street lights, foliage visibility and texture filters.
	var next_rate := clampf(rate, 0.0, 1.0)
	var next_wet := clampf(wet, 0.0, 1.0)
	var changed_light := night != night_active
	var changed_rain := next_rate != rainfall or use_local_rain != local_rain
	if not changed_light and not changed_rain and next_wet == wetness:
		return
	var transition := (wetness > 0.0) != (next_wet > 0.0)
	night_active = night
	wetness = next_wet
	rainfall = next_rate
	local_rain = use_local_rain
	# Only high-detail non-Forward+ facades change material when getting wet.
	if transition and detail == 2 and RenderingServer.get_current_rendering_method() != "forward_plus":
		_select_surfaces()
	if changed_light or changed_rain:
		_apply_conditions(changed_light)
	else:
		_update_wet_materials()
func set_lamps_enabled(v:bool)->void:enable_lamps=v;apply_modes()
func set_effects_enabled(v:bool)->void:enable_effects=v;apply_modes()

func set_weather_state(night:bool,rain_ratio:float,wet:float,_quality:int)->void:
	apply_weather_state(night,wet,rain_ratio,false)
