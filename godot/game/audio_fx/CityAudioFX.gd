extends Node
const LaunchFlags := preload("res://shared/LaunchFlags.gd")
## Presentation observer. Never writes physics, gameplay transforms, the map or traffic.
const ROOT="res://game/audio_fx/"
const BEDS=["wind","leaves","water"]
const SURF=["hard","gravel","grass","wood","wet","soil","ice","metal"]
const MECH="UF Mechanisms"
const ENGINE="UF Ignition"
const SUB=["UF Ambience","UF Foley","UF Interface","UF Equipment",MECH,ENGINE]
const KEY=["ambience_volume","foley_volume","ui_volume","equipment_volume","effects_volume","engine_volume"]
const MAIN="UF Mix"
const FIELD="UF World"
var enabled:=false
var bank:Dictionary={}
var atlas
var world:Node
var pose:=Vector3.INF
var prev_ground:=false
var airborne:=0.
var down_speed:=0.
var last_phase:=-1.
var moving_time:=0.
var pending_foot:=-1
var last_action:=""
var last_progress:=0.
var last_probe:=Vector3.INF
var acoustics:=preload("res://game/audio_fx/LocalAcoustics.gd").new()
var vehicle:=preload("res://game/audio_fx/VehicleFoley.gd").new()
var followers:Dictionary={}
var priorities:Dictionary={}
var previous_speed:=0.
var floor_mat:="soil"
var wet_floor:=false
var fx
var origin:Node3D
var air:=AudioStreamPlayer.new()
var ui:=AudioStreamPlayer.new()
var foliage:AudioStreamPlayer3D
var river:AudioStreamPlayer3D
var pool:Array[AudioStreamPlayer3D]=[]
var last_variant:Dictionary={}
var counters:Dictionary={}
var rng:=RandomNumberGenerator.new()
var settings:Dictionary={"ambience_volume":7,"foley_volume":8,"ui_volume":6,"field_fx":1,
	"master_volume":10,"equipment_volume":9,"effects_volume":8,"engine_volume":8,"room_fx":1}
var gain:=Vector3.ZERO
var desired:=Vector3.ZERO
var water_at:=Vector3.INF
var tree_at:=Vector3.INF
var since_probe:=1.
var event_clock:=0.
var last_event:Dictionary={}
var last_ui_ms:=-500
var last_confirm_ms:=-500
var world_key:=-1
var mobile:=false
var snapshot_clock:=0.
var max_voices:=0
var paused_fx:=false
var mixer_owned:Array[String]=[]

func _ready()->void:
	enabled=LaunchFlags.audio_enabled()
	if not enabled:
		air.free();ui.free();set_physics_process(false);return
	process_mode=Node.PROCESS_MODE_ALWAYS;process_physics_priority=90
	mobile=OS.has_feature("mobile") or RenderingServer.get_current_rendering_method()=="mobile"
	rng.randomize()
	for k:String in SURF:
		for n in 4:_add_bank(k+str(n))
	for n in 4:_add_bank("cloth"+str(n))
	for k:String in ["land","scuff","knock","focus","confirm","roll","slide","grip","seat","shut","latch","relay","wipe","crank"]:
		for n in 2:_add_bank(k+str(n))
	for k:String in BEDS:_add_bank(k)
	atlas=load(ROOT+"AudioAtlas.tres")
	for b:String in [MAIN,FIELD]+SUB:
		if AudioServer.get_bus_index(b)<0:
			AudioServer.add_bus();AudioServer.set_bus_name(AudioServer.bus_count-1,b);mixer_owned.append(b)
		var idx:=AudioServer.get_bus_index(b);AudioServer.set_bus_send(idx,"Master" if b==MAIN else (MAIN if b==FIELD or b==SUB[2] else FIELD))
	if MAIN in mixer_owned:
		var limiter:=AudioEffectHardLimiter.new();limiter.ceiling_db=-1.8;limiter.pre_gain_db=0.
		AudioServer.add_bus_effect(AudioServer.get_bus_index(MAIN),limiter)
	acoustics.setup(SUB[0],SUB[1])
	origin=Node3D.new();origin.name="AudioCoordinates";add_child(origin)
	for i in (5 if mobile else 8):
		var voice:=AudioStreamPlayer3D.new();voice.unit_size=4.5;voice.max_distance=28
		voice.max_db=-5;voice.bus=SUB[1];voice.process_mode=Node.PROCESS_MODE_PAUSABLE
		origin.add_child(voice);pool.append(voice)
	air.bus=SUB[0];air.volume_db=-80;air.process_mode=Node.PROCESS_MODE_PAUSABLE;add_child(air);air.stream=bank.wind
	foliage=_bed3d("leaves");river=_bed3d("water");ui.bus=SUB[2];add_child(ui)
	get_tree().node_added.connect(_on_node)
	var saved:=ConfigFile.new()
	var path:="user://settings_mobile.cfg" if mobile else "user://settings_pc.cfg"
	if saved.load(path)==OK:
		for k:String in settings:settings[k]=saved.get_value("lab",k,settings[k])
	apply_mix(settings)
func _add_bank(k:String)->void:
	bank[k]=load(ROOT+"bank/"+k+".tres")
	# AFX1 padded every switch to 380 ms. Drop silent tails on a private
	# stream so closed menus don't hold pending UI voices for another .3 s.
	if k.begins_with("focus") or k.begins_with("confirm"):
		var clip:AudioStreamWAV=bank[k].duplicate()
		var frames:=roundi(clip.mix_rate*(.055 if k.begins_with("focus") else .09))
		clip.data=clip.data.slice(0,frames*2)
		clip.loop_end=frames
		bank[k]=clip
func _bed3d(k:String)->AudioStreamPlayer3D:
	var a:=AudioStreamPlayer3D.new();a.unit_size=8.0;a.max_distance=50;a.max_db=-10;a.bus=SUB[0];a.volume_db=-80
	a.process_mode=Node.PROCESS_MODE_PAUSABLE;origin.add_child(a);a.stream=bank[k];return a
func _exit_tree()->void:
	if not enabled:return
	mixer_owned.reverse()
	for b:String in mixer_owned:
		var idx:=AudioServer.get_bus_index(b)
		if idx>0 and b in mixer_owned:AudioServer.remove_bus(idx)
func _on_node(n:Node)->void:
	if n is AnimatableBody3D and n.get_script()==preload("res://game/interaction/PushDoor.gd"):
		if not n.state_changed.is_connected(_door_state):n.state_changed.connect(_door_state.bind(n))
	elif n is RigidBody3D and n.get_script()==preload("res://game/world/slice_district/breakaway_lamp.gd"):
		if not n.extinguished.is_connected(_lamp):n.extinguished.connect(_lamp.bind(n))
	elif n is Control and n.get_script()==preload("res://lab/Radial.gd"):
		if not n.selection_sound.is_connected(_radial):n.selection_sound.connect(_radial)
	elif n is BaseButton:
		if n.pressed.is_connected(_button):return
		n.pressed.connect(_button.bind(n,"confirm"));n.focus_entered.connect(_button.bind(n,"focus"))
		if n is OptionButton:n.item_selected.connect(_selection.bind(n))
	elif n is AudioStreamPlayer or n is AudioStreamPlayer3D:
		_route_old.call_deferred(weakref(n))

func _lamp(post:Node3D)->void:
	if not is_instance_valid(world) or not world.is_ancestor_of(post):return
	cue("metal",post.global_position+Vector3.UP*.55,.95,"lamp",SUB[1],.68)

func _door_state(state:String,leaf:Node3D)->void:
	if not is_instance_valid(world) or not world.is_ancestor_of(leaf):return
	var latch:=leaf.to_global(Vector3(leaf.leaf_width*.88,leaf.leaf_height*.5,0))
	if state=="opening" and absf(leaf.get_open_angle_degrees())<4.:
		cue("latch",latch,.35,"push_open",SUB[1],1.22)
	elif state=="closed":
		cue("wood",latch,.6,"push_close",SUB[1],.72)
	elif state=="blocked":
		cue("knock",latch,.32,"push_block")
func _route_old(ref:WeakRef)->void:
	var n=ref.get_ref()
	if not is_instance_valid(n) or not n.is_inside_tree() or n.bus!=&"Master":return
	var p:Node=n.get_parent()
	if not is_instance_valid(p) or p.get_script()==null:return
	var path:String=p.get_script().resource_path
	if path.ends_with("Rain.gd"):n.bus=SUB[0]
	elif path.ends_with("EquipmentSfx.gd"):n.bus=SUB[3]
	elif path.ends_with("/World.gd") and n==p._horn:n.bus=MECH
func _selection(_index:int,button:BaseButton)->void:
	_button(button,"confirm")
func _route_engine()->void:
	# Dynamic vehicle buses already hold a cabin filter; preserve it and route only their output.
	for idx in range(1,AudioServer.bus_count):
		if String(AudioServer.get_bus_name(idx)).begins_with("Vehicle_") and AudioServer.get_bus_send(idx)==&"Master":
			AudioServer.set_bus_send(idx,FIELD)
func _button(button:BaseButton,k:String)->void:
	if (k=="focus" and not button.is_visible_in_tree()) or button.disabled:return
	_ui_cue(k)
func _radial(confirmed:bool)->void:
	_ui_cue("confirm" if confirmed else "focus")
func _ui_cue(k:String)->void:
	if int(settings.ui_volume)==0:return
	var now:=Time.get_ticks_msec()
	if k=="focus" and now-last_ui_ms<105:return
	if k=="confirm":
		if now-last_confirm_ms<50:return
		last_confirm_ms=now
	last_ui_ms=now;ui.stream=bank[k+str(_variant(k,2))];ui.volume_db=-12.5 if k=="focus" else -9.;ui.play()
	counters[k]=int(counters.get(k,0))+1
func apply_mix(state:Dictionary)->void:
	if not enabled:return
	for i in KEY.size()+1:
		var master:=i==KEY.size()
		var k:String="master_volume" if master else KEY[i]
		settings[k]=clampi(int(state.get(k,settings[k])),0,10)
		var idx:=AudioServer.get_bus_index(MAIN if master else SUB[i]);if idx<0:continue
		var vol:float=float(settings[k])*.1
		AudioServer.set_bus_mute(idx,vol==0.);AudioServer.set_bus_volume_db(idx,linear_to_db(maxf(.001,vol)))
	settings.field_fx=clampi(int(state.get("field_fx",settings.field_fx)),0,1)
	settings.room_fx=clampi(int(state.get("room_fx",settings.room_fx)),0,1)
	acoustics.enabled=bool(settings.room_fx)
func _variant(k:String,n:int)->int:
	var old:int=last_variant.get(k,-1)
	var next:=rng.randi_range(0,n-1) if old<0 else (old+rng.randi_range(1,n-1))%n
	last_variant[k]=next;return next
const COOLDOWN={"step":.17,"jump":.20,"land":.20,"wall":.55,"prop":.38,"brake":.42,"fabric":.23}
func cue(k:String,at:Vector3,strength:float,group:String,bus:String="UF Foley",pitch:=1.,trim:=0.)->bool:
	if not enabled or paused_fx or get_tree().paused or not at.is_finite():return false
	if AudioServer.is_bus_mute(AudioServer.get_bus_index(bus)):return false
	if event_clock-float(last_event.get(group,-100.))<float(COOLDOWN.get(group,.12)):return false
	var priority:=2 if group in ["land","close","grip","roll","starter"] else (0 if k in ["cloth","wipe","relay"] else 1)
	var a:AudioStreamPlayer3D
	for ch in pool:
		if not ch.playing:a=ch;break
		if int(priorities.get(ch,1))<priority and (not a or priorities[ch]<priorities[a]):a=ch
	if a==null:return false
	if a.playing:a.stop()
	priorities[a]=priority
	followers.erase(a)
	a.bus=bus
	if bus in [ENGINE,MECH] and is_instance_valid(world):
		followers[a]=world.car.to_local(at)
	var n:=4 if k in SURF or k=="cloth" else 2
	var variant:=_variant(k,n);a.stream=bank[k+str(variant)]
	a.global_position=at
	a.pitch_scale=pitch*rng.randf_range(.96,1.04)
	a.volume_db=lerpf(-8.5,-2.8,clampf(strength,0.,1.))+trim
	a.play()
	last_event[group]=event_clock;counters[group]=int(counters.get(group,0))+1
	var busy:=0
	for ch in pool:
		if ch.playing:busy+=1
	max_voices=maxi(max_voices,busy);return true
func _clear_world()->void:
	pose=Vector3.INF;world_key=-1;world=null;previous_speed=0;airborne=0;down_speed=0;since_probe=1.
	last_probe=Vector3.INF;last_phase=-1.;last_action="";last_progress=0.
	vehicle.car_id=0;acoustics.reset();followers.clear();priorities.clear()
	last_event.clear();water_at=Vector3.INF;tree_at=Vector3.INF;gain=Vector3.ZERO;desired=Vector3.ZERO
	for ch in pool:ch.stop()
	for ch in [air,foliage,river]:ch.stop();ch.volume_db=-80.
	if is_instance_valid(fx):fx.queue_free()
	fx=null;paused_fx=false
	AudioServer.set_bus_mute(AudioServer.get_bus_index(FIELD),false)
func _physics_process(dt:float)->void:
	var s:=get_tree().current_scene
	if not is_instance_valid(s) or s.scene_file_path!="res://game/World.tscn":
		if world_key!=-1:_clear_world()
		return
	if not is_instance_valid(world) or world!=s or world_key!=int(s.map_index):
		_clear_world();world=s;world_key=int(s.map_index);apply_mix(s.menu.state)
		fx=preload("res://game/audio_fx/FieldFX.gd").new();fx.process_mode=Node.PROCESS_MODE_PAUSABLE;s.add_child(fx)
	var is_paused:bool=get_tree().paused or world.modal
	if is_paused:
		if not paused_fx:
			paused_fx=true
			_route_engine();AudioServer.set_bus_mute(AudioServer.get_bus_index(FIELD),true)
			for ch in [air,foliage,river]:ch.stream_paused=true
			for ch in pool:ch.stop()
		pose=Vector3.INF;vehicle.car_id=0;followers.clear();return
	if paused_fx:
		paused_fx=false
		AudioServer.set_bus_mute(AudioServer.get_bus_index(FIELD),false)
		for ch in [air,foliage,river]:ch.stream_paused=false
	event_clock+=dt
	var p:CharacterBody3D=world.player
	var foot:bool=world.session.foot_mode() and not world.remote
	var body:Node3D=p if foot else world.car
	if not is_instance_valid(body) or not is_instance_valid(world.car) or not is_instance_valid(world.session.car):return
	var at:=body.global_position
	if last_probe.is_finite() and last_probe.distance_squared_to(at)>55.*55.:
		gain=Vector3.ZERO
		acoustics.reset()
		for ch in pool:ch.stop()
		for ch in [air,foliage,river]:ch.stop();ch.volume_db=-80.
	since_probe+=dt;snapshot_clock+=dt
	if snapshot_clock>=1.:snapshot_clock=0;_route_engine()
	if since_probe>.7 or not last_probe.is_finite() or at.distance_squared_to(last_probe)>25.:
		since_probe=0;last_probe=at;_probe(at)
	_mix_beds(at,dt,not foot)
	var cabin:bool=not foot and world.camera_mode==world.rig.CABIN
	acoustics.update(world,dt,foot,cabin,mobile)
	for ch:AudioStreamPlayer3D in followers:
		if ch.playing:ch.global_position=world.car.to_global(followers[ch])
	vehicle.update(self,world,cabin)
	if not foot:pose=Vector3.INF;airborne=0;down_speed=0;return
	_walk(p,at,dt)

func _walk(p:CharacterBody3D,at:Vector3,dt:float)->void:
	var ground:bool=p.grounded
	if not pose.is_finite() or at.distance_squared_to(pose)>9.:
		last_action=p.action;last_progress=p.parkour_progress;last_phase=-1.;moving_time=0.;pending_foot=-1
		pose=at;prev_ground=ground;airborne=0;down_speed=0;previous_speed=0;return
	var displacement:=Vector2(at.x-pose.x,at.z-pose.z).length();var speed:=displacement/maxf(dt,.001)
	var mat:=_material(p,at)
	var action:String=p.action
	var traversal:=action in ["vault","mantle","climb","hang"]
	if traversal:
		var progress:float=p.parkour_progress
		var entry:=last_action!=action
		var grip_at:=.29 if action=="climb" else .23
		if entry:cue("cloth",at+Vector3.UP,.76,"fabric")
		var caught:bool=p._air_grip.get("caught",false)
		var plant:bool=entry if caught else ((entry or last_progress<grip_at) and progress>=grip_at)
		if plant:
			cue("grip",p._parkour_contact_world,.78,"grip")
		if not entry and last_progress<.64 and progress>=.64:
			cue("slide",p._parkour_contact_world,.42,"clearance")
		airborne=0.;down_speed=0.
	elif not ground:
		airborne+=dt;down_speed=maxf(down_speed,-p.velocity.y)
		if prev_ground and p.velocity.y>1.5:
			cue("scuff",at,.50,"jump")
			cue("cloth",at+Vector3.UP,.62,"fabric")
	elif not prev_ground and ((airborne>.085 and down_speed>.85) or action=="land"):
		var force:=clampf(down_speed/7.,.28,1.)
		cue(mat,at,force,"land")
		if down_speed>3.:cue("land",at,force,"thud")
		if p._impact_elapsed>=0.:
			match p._landing_variant:
				"roll":cue("roll",at+Vector3.UP*.38,force,"roll")
				"brace":cue("grip",at-p.global_basis.z*.46,.57,"brace")
				"moving":cue("slide",at,.45,"slide")
				"settle":cue("cloth",at+Vector3.UP*.6,.64,"fabric")
		_particles(at,mat,force,true)
		airborne=0.;down_speed=0.
	elif ground:
		airborne=0.;down_speed=0.
		if speed>.25 and speed<14. and action=="free":
			moving_time+=dt
			_stride(p,speed,mat)
		if previous_speed>2.8 and speed<previous_speed*.55 and not p.is_on_wall() and action!="land":
			cue("slide",at,.37,"brake")
		if previous_speed>2.8 and speed<previous_speed*.55 and p.is_on_wall():
			cue("knock",at+Vector3.UP*.65,.55,"wall")
		if not p._foot_prop_contacts.is_empty():
			for id:int in p._foot_prop_contacts:
				var record:Vector3i=p._foot_prop_contacts[id]
				if record.y==Engine.get_physics_frames():
					var prop:=instance_from_id(id) as RigidBody3D
					if not is_instance_valid(prop):continue
					var kind:String=prop.kind if "kind" in prop else ""
					var sound:="wood" if kind in ["crate","pallet"] else ("metal" if kind in ["bike","bin"] else "knock")
					cue(sound,prop.global_position+Vector3.UP*.24,.42,"prop",SUB[1],1.22 if kind=="cone" else .85)
					break
	if not ground or action!="free" or speed<=.25 or speed>=14.:
		last_phase=-1.;moving_time=0.;pending_foot=-1
	last_action=action;last_progress=p.parkour_progress
	prev_ground=ground;pose=at;previous_speed=speed

func _stride(p:CharacterBody3D,speed:float,mat:String)->void:
	# R4 left/right heel strikes are half a cycle apart. Sprint plants later.
	# Read the underlying gait even while an upper-body equipment clip plays.
	var phase:float=p.rig._gait.phase
	var offset:=lerpf(.015,.13,smoothstep(1.52,6.2,speed))
	var current:=fposmod(phase-offset,1.)
	var before:=last_phase
	last_phase=current
	if before>=0. and fposmod(current-before,1.)<=.24 and int(before*2.)!=int(current*2.):
		pending_foot=int(current*2.)
	# R4 starts by lifting the forward shoe during the idle blend. A phase
	# crossing at rest would play the first heel before it comes back down.
	if pending_foot<0 or moving_time<.145:return
	var sk:Skeleton3D=p.rig.skeleton
	var shoe=p.rig._gait._contact.feet[pending_foot]
	pending_foot=-1
	var heel:=sk.to_global(sk.get_bone_global_pose(shoe.ankle)*shoe.heel_local)
	var ball:=sk.to_global(sk.get_bone_global_pose(shoe.toe)*shoe.ball_local)
	var actual:=heel if heel.y<ball.y else ball
	var force:=clampf(.23+speed*.10,.27,.91)
	_particles(actual,mat,force,false)
	if cue(mat,actual,force,"step",SUB[1],.94+.026*speed):
		if world_key==0 and world.road_water>0.:
			var depth:float=world.city.district.water_map.depth_mm(p.global_position,world.road_water)
			if depth>.65:
				cue("wet",actual,smoothstep(.65,8.,depth),"puddle",SUB[1],1.32,-3.)
		if speed>2.4:cue("cloth",p.global_position+Vector3.UP,force,"fabric",SUB[1],1.,-3.)
func _particles(at:Vector3,mat:String,force:float,landing:bool)->void:
	if not is_instance_valid(fx) or int(settings.field_fx)==0:return
	if mat=="wet" or (mat in ["soil","gravel"] and (landing or force>.58)):
		fx.puff(at,mat,1.1 if landing else .77)
func _material(p:CharacterBody3D,at:Vector3)->String:
	var meta:=""
	for i in p.get_slide_collision_count():
		var h:=p.get_slide_collision(i)
		if h.get_normal().y>.62:
			var obj:=h.get_collider()
			if obj is Node:meta=String(obj.get_meta("surface","")).to_lower()
			break
	var base:="hard"
	if "wood" in meta or "plank" in meta:base="wood"
	elif "gravel" in meta or "loose" in meta:base="gravel"
	elif "grass" in meta:base="grass"
	elif "metal" in meta or "steel" in meta:base="metal"
	elif "ice" in meta:base="ice"
	elif "wet" in meta or "water" in meta:base="wet"
	elif "dirt" in meta or "earth" in meta:base="soil"
	elif world_key==3:base=atlas.material_at(at)
	if wet_floor and base=="hard":base="wet"
	floor_mat=base;return base
func _probe(at:Vector3)->void:
	var wind:float=clampf(world.presentation._gust,0.,1.)
	wet_floor=float(world.road_water)>.24
	desired=Vector3(.095+.105*wind,0,0);tree_at=Vector3.INF;water_at=Vector3.INF
	if world_key==0:
		var district:Node3D=world.city.district
		var nearest:=26.*26.
		for local:Vector3 in district.canopy_positions:
			var canopy:=district.to_global(local)
			var distance:=canopy.distance_squared_to(at)
			if distance<nearest:
				tree_at=canopy;nearest=distance
		desired.y=(.12+.12*wind)*(1.-smoothstep(8.,26.,sqrt(nearest)))
	if world_key==3 and is_instance_valid(world.tomsk):
		tree_at=atlas.canopy_near(at)
		if tree_at.is_finite():
			desired.y=(.12+.12*wind)*(1.-smoothstep(8.,26.,at.distance_to(tree_at)))
		var t:Node=world.tomsk
		if t.has_method("water_height_at"):
			for radius:float in [0.,7.,16.,30.]:
				var found:=false
				for d in (1 if radius==0 else 8):
					var phase:=TAU*d/8.;var q:=at+Vector3(cos(phase)*radius,0,sin(phase)*radius)
					var y:float=t.water_height_at(q)
					if not is_finite(y) or absf(y-at.y)>18.:continue
					q.y=y+.2;water_at=q;desired.z=.22*(1.-smoothstep(5.,33.,q.distance_to(at)));found=true;break
				if found:break
func _mix_beds(_at:Vector3,dt:float,vehicle:bool)->void:
	var inside:bool=vehicle and world.camera_mode==world.rig.CABIN
	var g:Vector3=desired*(.28 if inside else .68 if vehicle else 1.)
	var gust:float=world.presentation._gust
	var wind:=1.+.12*sin(event_clock*.53)+.07*sin(event_clock*1.17)
	g.x*=wind*(.78 if world.presentation.dark else 1.)*(1.-.52*acoustics.indoor)
	g.y*=wind
	air.pitch_scale=.95+.1*gust
	foliage.pitch_scale=.93+.15*gust
	if int(settings.ambience_volume)==0:g=Vector3.ZERO
	gain=gain.lerp(g,1.-exp(-dt*2.7))
	for i in 3:
		var ch=[air,foliage,river][i]
		var point:Vector3=tree_at if i==1 else water_at
		if i>0 and point.is_finite():
			ch.global_position=point if not ch.playing or ch.global_position.distance_squared_to(point)>1600. else ch.global_position.lerp(point,1.-exp(-dt*3.))
		if gain[i]>.0008:
			ch.volume_db=linear_to_db(maxf(.0001,gain[i]))
			if not ch.playing:ch.play(rng.randf()*ch.stream.get_length())
		elif ch.playing:ch.stop()
