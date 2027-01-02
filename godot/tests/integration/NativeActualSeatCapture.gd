extends SceneTree
# Diagnostic capture of the REAL World.tscn / Sport.tscn / live player camera.
# No map modifications, placeholder geometry, or physical keyboard/mouse.
const WORLD=preload("res://game/World.tscn")
var vp:SubViewport
var h:Node3D
var out:=""
var frame:=0
var rows:Array=[]
var r4_candidate:=false
var cabin_r4:=false
var detail:Camera3D
var detail_frames:=0

func _initialize()->void:
	call_deferred("run")

func render_frame()->bool:
	await process_frame
	RenderingServer.force_draw(false,0.)
	var im:=vp.get_texture().get_image()
	if im==null or im.is_empty():
		push_error("actual viewport returned no image")
		return false
	if frame==0:
		var min_v:=1.
		var max_v:=0.
		for y in range(0,im.get_height(),18):
			for x in range(0,im.get_width(),18):
				var color:=im.get_pixel(x,y)
				min_v=minf(min_v,color.get_luminance());max_v=maxf(max_v,color.get_luminance())
		if max_v-min_v<.08:
			push_error("hidden viewport is blank/flat; abort instead of delivering fake footage")
			return false
	if im.save_jpg(out.path_join("frame_%05d.jpg"%frame),.93)!=OK:return false
	var s:Node3D=h.session
	var cam:=vp.get_camera_3d()
	rows.append({"frame":frame,"state":s.state,"phase":s.phase,"door_ratio":s.car.get_door_ratio(),
		"car":h.car.scene_file_path,"camera":String(cam.get_path()) if cam!=null else "",
		"camera_mode":h.camera_mode,"avatar_visible":h.player.rig.visible,"occupied":s.car.is_occupied()})
	frame+=1
	if s.state=="enter" and s.phase>=.72 and s.phase<=.92 and s.car.get_door_ratio()>.45:
		take_detail(s,cam)
	return true

## Render another true view in the SAME world/tick with the real open door.
## The camera sits wholly outside the shell; occlusion and glass remain.
## Immediately restore the actual game camera and HUD.
func take_detail(s:Node3D,actual:Camera3D)->void:
	if actual==null:return
	var newly_created:=detail==null
	if newly_created:
		detail=Camera3D.new();detail.name="QAOutsideDoorDetail";detail.fov=43.;vp.add_child(detail)
	var eye:Vector3=s.car.to_global(Vector3(-2.20,1.42,.84))
	var focus:Vector3=s.car.get_anchor("seat_driver").origin+Vector3.UP*.30
	# Snapshot within this same tick, without blending from the spawn origin.
	detail.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	detail.look_at_from_position(eye,focus)
	detail.force_update_transform()
	detail.make_current()
	RenderingServer.camera_set_transform(detail.get_camera_rid(),detail.global_transform)
	var hv:bool=h.hud.visible;var cv:bool=h.controls.visible
	h.hud.hide();h.controls.hide()
	RenderingServer.force_draw(false,0.)
	if newly_created:RenderingServer.force_draw(false,0.)
	var im:=vp.get_texture().get_image()
	if im!=null and not im.is_empty():
		if im.save_jpg(out.path_join("detail_%05d.jpg"%detail_frames),.93)==OK:detail_frames+=1
	h.hud.visible=hv;h.controls.visible=cv
	actual.make_current()

func frames(n:int)->bool:
	for i in n:
		if not await render_frame():return false
	return true

func fail(reason:String)->void:
	push_error(reason)
	if h!=null:h.vehicle_audio.bind_vehicle(null)
	quit(1)

func run()->void:
	var args:=OS.get_cmdline_user_args()
	var probe:=args.has("--capture-probe")
	r4_candidate=args.has("--seat-r4-candidate")
	cabin_r4=args.has("--seat-cabin-r4")
	var i:=args.find("--capture-out")
	if i<0 or i+1>=args.size():fail("capture-out required");return
	out=args[i+1]
	if DirAccess.make_dir_recursive_absolute(out)!=OK:fail("cannot create capture output");return
	if OS.has_feature("headless") or DisplayServer.get_name()=="headless":
		fail("requires true rendered Godot viewport, no dummy/headless");return
	# Keep the main window unfocused/hidden. UPDATE_ALWAYS subviewport does
	# the real renderer work independently of desktop visibility.
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	DisplayServer.window_set_position(Vector2i(-30000,-30000))
	vp=SubViewport.new();vp.name="NativeSeatCaptureViewport";vp.size=Vector2i(1280,720)
	vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	vp.own_world_3d=true
	root.add_child(vp)
	h=WORLD.instantiate();vp.add_child(h)
	for tick in 120:await physics_frame
	var s:Node3D=h.session
	var p:CharacterBody3D=h.player
	if not s.can_board():fail("real Sport97 profile is not active");return
	if not h.car.scene_file_path.ends_with("/Sport.tscn"):
		fail("not actual production Sport asset");return
	if cabin_r4:
		var driver=preload("res://tests/integration/NativeSeatCabinR4PoseDriver.gd").new()
		driver.setup(p,s.car);s.pose=driver
	elif r4_candidate:
		var driver=preload("res://tests/integration/NativeSeatSurfaceCaptureDriver.gd").new()
		driver.setup(p,s.car);s.pose=driver
	var away:Vector3=s.floor_feet_at(s.car.to_global(Vector3(-2.2,0,1.10)),false)
	if not away.is_finite():fail("actual approach path blocked");return
	p.reset_to(away)
	var face:Vector3=s.car.global_position-away;face.y=0.
	p.set_camera_angles(atan2(-face.x,-face.z),.14)
	for tick in 32:await physics_frame
	if not await frames(1 if probe else 10):fail("no camera render at start");return
	s.submit({"vehicle_press":true,"move":Vector2.ZERO,"look_delta":Vector2.ZERO,"sprint":false,"jump_pressed":false,
		"parkour_pressed":false,"aim":false,"attack_pressed":false,"weapon_mode":0})
	if s.state!="approach":fail("actual enter/approach input rejected");return
	var mid_saved:=false
	var seat_sample_saved:=false
	for step in 210:
		if probe:
			await process_frame
			if not mid_saved and s.state=="enter" and s.phase>=.47:
				if not await render_frame():fail("actual mid-entry probe");return
				mid_saved=true
			if not seat_sample_saved and s.state=="enter" and s.phase>=.82:
				if not await render_frame():fail("real seated open-door probe");return
				seat_sample_saved=true
		else:
			if not await render_frame():fail("capture during approach/entry");return
		if s.state=="drive":break
	if s.state!="drive":fail("actual boarding did not finish");return
	if not await frames(1 if probe else 18):fail("actual exterior driving camera unavailable");return
	h.set_view(h.rig.CABIN)
	if not await frames(1 if probe else 21):fail("actual cockpit camera unavailable");return
	h.set_view(0)
	if not await frames(1 if probe else 9):fail("switch to actual external camera unavailable");return
	s.try_exit()
	if s.state!="exit":fail("actual validated exit rejected");return
	mid_saved=false
	for step in 130:
		if probe:
			await process_frame
			if not mid_saved and s.state=="exit" and s.phase<=.43:
				if not await render_frame():fail("actual mid-exit probe");return
				mid_saved=true
		else:
			if not await render_frame():fail("capture during exit");return
		if s.state=="foot":break
	if s.state!="foot":fail("actual exit did not finish");return
	if not await frames(1 if probe else 30):fail("actual on-foot render unavailable");return
	var meta:={"rendering":RenderingServer.get_current_rendering_method(),"engine":Engine.get_version_info(),
		"resolution":[1280,720],"fps":30,"source":"res://game/World.tscn actual rendered camera; no schematic",
		"actual_scene":String(h.scene_file_path),"r4_sole_candidate":r4_candidate or cabin_r4,"r4_cabin_candidate":cabin_r4,"existing_avatar":true,"detail_frames":detail_frames,"frames":rows}
	var file:=FileAccess.open(out.path_join("capture.json"),FileAccess.WRITE)
	if file==null:fail("cannot write actual capture metadata");return
	file.store_string(JSON.stringify(meta));file.close()
	print("Actual rendered World capture saved ",frame," frames to ",out)
	h.vehicle_audio.bind_vehicle(null);vp.queue_free()
	await process_frame
	quit(0)
