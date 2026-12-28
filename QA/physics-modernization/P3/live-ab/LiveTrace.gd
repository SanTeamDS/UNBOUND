extends Node
## Game-only logger. 60 physics Hz, fixed-width binary, batched writes outside
## the solver. No OS keyboard capture, screen, microphone, or other apps.
const DRIVER_FIELDS := ["input_tick","target_pre_pad","raw_left","raw_right","raw_key_gas","raw_key_brake","raw_key_hand","touch_mask","touch_axis","touch_active","pad_present","pad_raw_axis","pad_axis_after_deadzone","pad_raw_rt","pad_raw_lt","precise","source_mask","target_after_devices","gas_after_devices","brake_after_devices","hand_after_devices","neutral_gate","speed_blend","sent_steer","enabled","focused"]
const TRACE_FIELDS := ["reset","lock","falloff","limit_before_counter","slide","assist_unclamped","counter_gain","caster","rack_target_initial","rack_target_final","rack_rate","rack_response","rack_return_gain","steering_reserve","steering_scrub","steering_transfer","support_sum","esc_wheel","esc_yaw_limit","esc_yaw_error","esc_threshold","supported","gear_hold","axle_rad_s","axle_output_rpm","gear_ratio","request","clutch_proxy_rpm","raw_torque","after_antistall","limiter_headroom","limiter_resistance","limiter_cap","after_rev","after_reverse","before_launch","launch_limit","launch_engagement","after_launch","esc_slide","esc_moving","esc_rear_slip","after_esc","tcs_split","tcs_cap","after_tcs","engine_drag","output_torque","shift_incoming","shift_outgoing","shift_previous","final_torque","opposing","front_torque","rear_torque","front_diff","rear_diff","brake_bias","neutral_or_engine_off","hand_cut","service_cut"]
const BASE_FIELDS := ["tick","seconds","dt","scene_seq","model","drive_mode","weather","camera","ab_factor","ab_trial","ab_label","p1_active","p3_active","map_id","course_present","origin_x","origin_y","origin_z","x","y","z","forward_x","forward_y","forward_z","heading_world_rad","quat_x","quat_y","quat_z","quat_w","euler_x","euler_y","euler_z","world_vx","world_vy","world_vz","motion_heading_rad","world_omega_x","world_omega_y","world_omega_z","speed_forward","side_speed","vertical_speed","plane_speed","yaw","beta","pitch_rate","roll_rate","ax","ay","az","mass","payload","front_loaded_share","steer","throttle","brake","handbrake","drive","service","engine_demand","rpm","gear","manual","shift_time","coast_engagement","slide_hold","slide_split","front_drive","steering","steering_limit","correction","stability","esc_cut","tcs","hydro","pedal_pressure","parking_pressure","engine_running","starter","braking","differential_type"]
const AIDS := ["abs","tcs","esc","counter","speed","drift","parking","shift","start","split"]
const WHEEL_FIELDS := ["driven_share","ground","surface","profile_mu","hydro","compression","load","limit","use","slip","slip_angle","side_response","longitudinal","lateral","omega","radius","angle","Fx","Fy","axle_Nm","brake_Nm","abs_active","base_brake_Nm","tcs_brake_Nm","esc_brake_Nm","temperature_c","pressure_bar","wear"]
const CORNERS := ["FL","FR","RL","RR"]
const SURFACES := ["air","dry","wet","gravel","grass","ice","unknown"]
const MAX_BUFFER_ROWS := 240
const FLUSH_ROWS := 60
const PART_ROWS := 10800
var qa: Node
var lab: Node
var button: Button
var path := ""
var events_path := ""
var file: FileAccess
var part := 0
var written := 0
var samples := 0
var dropped := 0
var buffer := PackedByteArray()
var rows := 0
var start_ms := 0
var last_flush := 0
var last_ui := 0
var scene_seq := 0
var failed := false
var last_settings: Dictionary = {}
var fields := PackedStringArray()

func begin(owner: Node) -> void:
	qa=owner
	process_mode=PROCESS_MODE_ALWAYS
	start_ms=Time.get_ticks_msec()
	last_flush=start_ms
	var rng:=RandomNumberGenerator.new()
	rng.randomize()
	var token: String=Time.get_datetime_string_from_system().replace("-","").replace(":","").replace("T","")
	path="user://physics_live/"+token+"-"+str(rng.randi())
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))!=OK:
		failed=true
		return
	events_path=path+"/events.jsonl"
	fields.append_array(PackedStringArray(BASE_FIELDS))
	for a in AIDS:
		fields.append("aid_"+a+"_choice")
		fields.append("aid_"+a+"_enabled")
		fields.append("aid_"+a+"_strength")
	fields.append_array(PackedStringArray(DRIVER_FIELDS))
	fields.append_array(PackedStringArray(TRACE_FIELDS))
	for w in CORNERS:
		for f in WHEEL_FIELDS:
			fields.append(w+"_"+f)
	var meta:=FileAccess.open(path+"/schema.json",FileAccess.WRITE)
	if not meta:
		failed=true
		return
	meta.store_string(JSON.stringify({"format":"float32 little endian consecutive fixed-width rows","fields":fields,"missing":"NaN = not evaluated this tick","surface_codes":SURFACES,"drive_modes":{"0":"Comfort","1":"Sport","2":"Drift","3":"Normal"},"device_mask":{"1":"digital keyboard in-game","2":"touch","4":"pad steering","8":"pad pedal/button"},"ab_label":{"-1":"not assigned","0":"A","1":"B"},"solver":"Godot/Jolt 60Hz, sample taken after force commands; velocity/pose from state at beginning of that same tick","map":{"0":"DrivingLab fixed world origin, metres; no floating origin/rebase; course_present distinguishes course; origin fields are spawn, not rebase"},"heading_convention":"forward is -basis.z; heading=atan2(forward.x,-forward.z), motion heading from world linear velocity; quaternion x/y/z/w; Euler Godot basis get_euler; reset flag marks teleport","units":"angles radians, angular velocities rad/s, positions metres, velocities m/s, forces N, torque Nm, RPM rev/min","row_bytes":fields.size()*4,"session":token,"combined_patch":owner.PATCH_SHA}))
	meta.close()
	_event({"event":"session_started","engine":Engine.get_version_info().string,"hz":Engine.physics_ticks_per_second,"default_stock":not owner.experimental_tires and not owner.experimental_counter})
	_open_part()
	print("QA_LIVE_RECORDING ",path," fields=",fields.size())

func attach(scene: Node) -> void:
	lab=scene
	scene_seq+=1
	button=scene.hud._button("REC ●",105,"Отметить момент (также F8). Игровая телеметрия 60 Гц",mark)
	scene.hud._layout()
	last_settings={}
	_event({"event":"scene","scene":scene_seq,"model":scene.vehicle_id,"scene_path":scene.scene_file_path})

func mark() -> void:
	_event({"event":"player_marker","scene":scene_seq,"tick":Engine.get_physics_frames(),"mode":lab.car.drive_mode if is_instance_valid(lab) and is_instance_valid(lab.car) else -1})
	if is_instance_valid(button):
		button.text="REC ✓"
		last_ui=Time.get_ticks_msec()

func _event(data: Dictionary) -> void:
	if events_path.is_empty(): return
	var f:=FileAccess.open(events_path,FileAccess.READ_WRITE if FileAccess.file_exists(events_path) else FileAccess.WRITE)
	if not f:return
	f.seek_end()
	data["seconds"]=(Time.get_ticks_msec()-start_ms)*0.001
	data["tick"]=Engine.get_physics_frames()
	f.store_line(JSON.stringify(data))
	f.close()

func _open_part() -> void:
	var volume := DirAccess.open(path)
	if not volume or volume.get_space_left()<512*1024*1024:
		failed=true
		_event({"event":"disk_low_stop","dropped":dropped})
		return
	part+=1
	written=0
	file=FileAccess.open("%s/part_%04d.f32" % [path,part],FileAccess.WRITE)
	if not file:
		failed=true
		return
	_event({"event":"part_open","part":part,"samples_before":samples,"dropped":dropped})

func _flush(force:=false) -> void:
	if failed or not file or rows==0:return
	if not force and rows<FLUSH_ROWS and Time.get_ticks_msec()-last_flush<1000:return
	if not file.store_buffer(buffer):
		dropped+=rows
		failed=true
		rows=0
		buffer.clear()
		_event({"event":"write_error","part":part,"dropped":dropped})
		return
	written+=rows
	rows=0
	buffer.clear()
	file.flush()
	last_flush=Time.get_ticks_msec()
	if file.get_error()!=OK:
		failed=true
		_event({"event":"flush_error","part":part,"dropped":dropped})
		return
	if written>=PART_ROWS and not force:
		_event({"event":"part_close","part":part,"rows":written,"dropped":dropped})
		file.close()
		file=null
		_open_part()

func _process(_dt:float) -> void:
	_flush()
	if is_instance_valid(lab) and lab.is_inside_tree() and is_instance_valid(lab.car):
		var current:Dictionary={"model":lab.vehicle_id,"mode":lab.car.drive_mode,"weather":lab.menu.state.weather,"case":qa.factor,"trial":qa.trial,"label":qa.label,"settings":lab.menu.state.duplicate(),"camera":lab.camera_mode}
		if current!=last_settings:
			_event({"event":"settings","scene":scene_seq,"state":current})
			last_settings=current
	if is_instance_valid(button) and button.is_inside_tree() and Time.get_ticks_msec()-last_ui>1000:
		last_ui=Time.get_ticks_msec()
		button.text="REC ●" if not failed else "REC !"

func capture(c,state:PhysicsDirectBodyState3D,trace:Dictionary) -> void:
	if not is_instance_valid(lab) or not lab.is_inside_tree() or lab.car!=c:
		return
	samples+=1
	if failed or not file or rows>=MAX_BUFFER_ROWS:
		dropped+=1
		return
	var v:Vector3=state.transform.basis.inverse()*state.linear_velocity
	var w:Vector3=state.transform.basis.inverse()*state.angular_velocity
	var p:Vector3=state.transform.origin
	var f:Vector3=-state.transform.basis.z
	var q:Quaternion=state.transform.basis.get_rotation_quaternion()
	var e:Vector3=state.transform.basis.get_euler()
	var gv:Vector3=state.linear_velocity
	var gw:Vector3=state.angular_velocity
	var spawn:Vector3=lab._vehicle_spawn().origin
	var row:=PackedFloat32Array([Engine.get_physics_frames(),(Time.get_ticks_msec()-start_ms)*.001,state.step,scene_seq,lab.vehicle_id,c.drive_mode,lab.menu.state.weather,lab.camera_mode,qa.factor,qa.trial,qa.label,int(c.wheels[0]._p1_curve!=null),int(c.p3_counter_strength),0,int(lab.has_node("TestCourse")),spawn.x,spawn.y,spawn.z,p.x,p.y,p.z,f.x,f.y,f.z,atan2(f.x,-f.z),q.x,q.y,q.z,q.w,e.x,e.y,e.z,gv.x,gv.y,gv.z,atan2(gv.x,-gv.z) if Vector2(gv.x,gv.z).length()>.01 else NAN,gw.x,gw.y,gw.z,-v.z,v.x,v.y,Vector2(v.x,v.z).length(),w.y,atan2(v.x,maxf(1,absf(v.z))),w.x,w.z,c.acceleration.x,c.acceleration.y,c.acceleration.z,c.mass,c.payload_kg,c.loaded_front_share,c.steer,c.throttle,c.brake,c.handbrake,c.drive,c.service,c.engine_demand,c.rpm,c.gear,int(c.manual),c.shift_time,c._coast_engagement,c._slide_hold,c._slide_split,c._front_drive,c.steering,c.steering_limit,c.correction,c.stability,c.esc_torque_cut,int(c.traction_control),c.hydro,c.brake_system.pressure,c.brake_system.parking,int(c.engine_running),c.starter,int(c.braking),c.spec.differential_type])
	for a in AIDS:
		var strength:float=c.get_assist_strength(a)
		row.append(float(c.assist_choices.get("aid_"+a,0)))
		row.append(float(strength>0.0))
		row.append(strength)
	var input:Dictionary=lab.driver.qa_input if is_instance_valid(lab.driver) else {}
	for k in DRIVER_FIELDS: row.append(float(input.get(k,NAN)))
	for k in TRACE_FIELDS: row.append(float(trace.get(k,NAN)))
	for i in 4:
		var t=c.wheels[i]
		var prefix: String=CORNERS[i]
		row.append_array(PackedFloat32Array([c._front_drive if i<2 else 1.0-c._front_drive,int(t.grounded),SURFACES.find(t.surface),t.profile.x,t.hydro,t.compression,t.load_n,t.limit_n,t.force.length()/maxf(1.0,t.limit_n),t.slip,t.slip_angle,t.side_response,t.longitudinal,t.lateral,t.omega,t.rest.y,t.angle,t.force.x,t.force.y,t.axle_torque_nm,t.brake_request_nm,int(t.abs_active),trace.get(prefix+"_base",NAN),trace.get(prefix+"_tcs",NAN),trace.get(prefix+"_esc",NAN),t.condition.temperature_c,t.condition.pressure_bar,t.condition.wear]))
	if row.size()!=fields.size():
		dropped+=1
		failed=true
		push_error("Live logger row/schema mismatch %d/%d" % [row.size(),fields.size()])
		return
	buffer.append_array(row.to_byte_array())
	rows+=1

func _exit_tree() -> void:
	_flush(true)
	if file:
		_event({"event":"session_end","part":part,"rows":written,"samples":samples,"dropped":dropped,"failed":failed})
		file.close()
