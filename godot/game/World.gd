extends Node3D
## Integration host. The original DrivingLab remains a separate scene.
const PLAYER = preload("res://game/player/player_controller.gd")
const RIG = preload("res://game/player/native_humanoid.gd")
const DISTRICT = preload("res://game/world/native_test_world.gd")
const CONTROLS = preload("res://game/ui/mobile_controls.gd")

var player: CharacterBody3D
var world: Node3D
var controls: Control
var session: Node3D
var parking: Node3D
var presentation: Node3D
var graphics_panel: Control
var resetting := false
var modal := false
var show_stats := false
var _ui_elapsed := 0.0
var _context_elapsed := 0.0
var _notice_elapsed := 0.0
var _fps_label: Label
var _status_label: Label
var _hint_label: Label
var _speed_label: Label
var _settings_summary := "MOBILE"
var _last_state := "foot"
var car: RigidBody3D
var view: Node
var headlights := false
var _weather_dark_prev := false
var road_lights: Node
var vehicle_audio: Node
var mirrors: Node
var tire_effects: Node3D
var drive_arm: Node3D
var rig := preload("res://lab/camera/DriveCamera.gd").new()
var camera_mode := 0
var camera: Camera3D
var orbit := Vector2.ZERO
var _camera_blend := 0.0
var _camera_start := Transform3D.IDENTITY
var _camera_snap := true
var _lamp_bits := -1
var _last_gear := -99
var _last_brake := false
var _drive_telemetry: Dictionary = {}
@onready var sun: DirectionalLight3D = $Sun
@onready var world_environment: WorldEnvironment = $World

func _ready() -> void:
    world = DISTRICT.new()
    world.name = "Riverside"
    add_child(world)
    player = PLAYER.new()
    player.name = "Player"
    player.position = DISTRICT.SPAWN
    add_child(player)
    world.setup(player)
    var rig: Node3D = RIG.new()
    rig.name = "Humanoid"
    player.setup(rig)
    player.parkour_rejected.connect(func(reason: String): _notice(reason.replace("_"," ")))
    _make_hud()
    _setup_services()
    _setup_vehicle()
    if OS.get_cmdline_user_args().has("--merge-smoke"):
        _smoke_test.call_deferred()

func _setup_services() -> void:
    if ResourceLoader.exists("res://game/services/WorldPresentation.gd"):
        presentation = load("res://game/services/WorldPresentation.gd").new()
        presentation.name = "WorldPresentation"
        add_child(presentation)
        presentation.setup(world, world_environment, sun, player.get_camera())
        presentation.load_settings()
        presentation.weather_changed.connect(_on_weather_changed)
        if is_instance_valid(graphics_panel):
            graphics_panel.bind_service(presentation)

func _setup_vehicle() -> void:
    if not ResourceLoader.exists("res://game/interaction/VehicleSession.gd"):return
    session=load("res://game/interaction/VehicleSession.gd").new()
    session.name="VehicleSession"
    add_child(session)
    # User-approved experimental integration: actual Sport door and full seat
    # state machine enabled. Transition fit is incomplete; see QA report.
    var profile:RefCounted=preload("res://game/interaction/SportSeatProfile.gd").new()
    profile.allow_unvalidated=true
    session.setup(self,player,controls,world,profile)
    parking = preload("res://game/interaction/RiversideParking.gd").new()
    parking.name = "RiversideParking"
    add_child(parking)
    parking.setup()
    car=session.body
    view=session.view
    camera=player.get_camera()
    if is_instance_valid(presentation):
        presentation.set_vehicle(car,view)
        headlights=presentation.dark
        _weather_dark_prev=headlights
    road_lights=preload("res://lab/lights/RoadLights.gd").new()
    road_lights.name="RoadLights"
    add_child(road_lights)
    road_lights.bind(self)
    vehicle_audio=preload("res://vehicles/unbound/audio/VehicleAudio.gd").new()
    vehicle_audio.name="VehicleAudio"
    add_child(vehicle_audio)
    vehicle_audio.bind_vehicle(car)
    if is_instance_valid(presentation):
        presentation.settings_changed.connect(_sync_vehicle_audio)
        _sync_vehicle_audio(presentation.settings_snapshot())
    tire_effects=preload("res://vehicles/unbound/view/effects/TireEffects.gd").new()
    tire_effects.name="TireEffects"
    add_child(tire_effects)
    tire_effects.bind_vehicle(car)
    if is_instance_valid(presentation):_sync_vehicle_audio(presentation.settings_snapshot())
    drive_arm=Node3D.new()
    drive_arm.name="DriveCameraReference"
    add_child(drive_arm)
    rig.sweep.collision_mask=1|8|16
    rig.sweep.exclude=[car.get_rid(),player.get_rid()]
    rig.bind_glass(car.get_node_or_null("VisualBody/Shell"))
    mirrors=preload("res://lab/camera/Mirrors.gd").new()
    mirrors.name="Mirrors"
    add_child(mirrors)
    mirrors.bind(self)
    mirrors.set_quality(0)
    session.camera_external=true
    session.state_changed.connect(_on_vehicle_state)
    session.camera_handoff.connect(_camera_handoff)
    _update_car_lamps(true)

func _sync_vehicle_audio(state:Dictionary)->void:
    if is_instance_valid(vehicle_audio):
        vehicle_audio.set_levels(0.85,float(state.road_volume),0.80)
    if is_instance_valid(tire_effects):
        tire_effects.set_quality(2 if bool(state.effects) else 0)

func _on_weather_changed(night:bool,_rain:float,wet:float)->void:
    if is_instance_valid(parking):
        parking.set_wetness(wet)
    if night!=_weather_dark_prev:
        headlights=night
        _weather_dark_prev=night
    _update_car_lamps(true)

func _on_vehicle_tool(action:String)->void:
    if not is_instance_valid(session) or session.state!="drive" or modal:return
    match action:
        "CAM":
            camera_mode=(camera_mode+1)%4
            _camera_start=camera.global_transform
            _camera_blend=.28
            _camera_snap=true
            orbit=Vector2.ZERO
            var inside:=camera_mode==3
            rig.set_cabin(inside)
            if is_instance_valid(presentation):presentation.set_cabin_view(inside)
            if is_instance_valid(vehicle_audio):vehicle_audio.set_cabin(inside)
            if is_instance_valid(mirrors):mirrors.set_quality(1 if inside else 0)
            # When the camera is inside the driver's head volume, hide the
            # full skin from this view only until head-only visibility is fitted.
            player.rig.visible=not inside
            _notice(["Close","Distant","Hood","Cabin"][camera_mode])
        "LIGHT":lights()
        "MODE":
            car.set_drive_mode((car.drive_mode+1)%4)
            _notice(["Comfort","Sport","Drift","Realism"][car.drive_mode])

func lights()->void:
    headlights=not headlights
    _update_car_lamps(true)

func _update_car_lamps(force:=false)->void:
    if not is_instance_valid(car) or not is_instance_valid(view):return
    if not force and _last_brake==car.braking and _last_gear==car.gear:return
    _last_brake=car.braking;_last_gear=car.gear
    car.write_dashboard(_drive_telemetry)
    _drive_telemetry["headlights"]=headlights
    _drive_telemetry["wipers"]=presentation.state.wipers if is_instance_valid(presentation) else 0
    if is_instance_valid(road_lights):
        _drive_telemetry["high"]=road_lights.high
        _drive_telemetry["blink"]=road_lights.blink
        _drive_telemetry["signal_mode"]=road_lights.signal_mode
    view.update_lamps(_drive_telemetry,headlights)

func _on_vehicle_state(value:String)->void:
    _last_state=value
    world.set_stream_focus(session.stream_focus())
    _speed_label.visible=value=="drive"
    if value!="drive":
        camera_mode=0
        player.rig.show()
        if is_instance_valid(mirrors):mirrors.set_quality(0)
        rig.set_cabin(false)
        if is_instance_valid(presentation):presentation.set_cabin_view(false)
        if is_instance_valid(vehicle_audio):vehicle_audio.set_cabin(false)

func _camera_handoff(driving:bool,active_camera:Camera3D)->void:
    if is_instance_valid(presentation):presentation.set_camera(active_camera)
    if driving:
        _camera_start=active_camera.global_transform
        _camera_blend=0.36
        _camera_snap=true
        orbit=Vector2.ZERO

func _drive_camera(dt:float,look:Vector2)->void:
    if session.state!="drive":return
    orbit.x=clampf(orbit.x-look.x*.004,-PI,PI)
    orbit.y=clampf(orbit.y-look.y*.003,-.50,.65)
    if look.length_squared()<.001 and car.linear_velocity.length()>2.0:
        orbit=orbit.lerp(Vector2.ZERO,1.0-exp(-1.5*dt))
    var pose:Transform3D=car.get_global_transform_interpolated()
    rig.update(camera,drive_arm,pose,car.linear_velocity,car.angular_velocity.y,camera_mode,car.drive_mode==2,orbit,58.0,1.0,dt,_camera_snap)
    _camera_snap=false
    var transform_goal:=drive_arm.global_transform
    if _camera_blend>0.0:
        _camera_blend=maxf(0.0,_camera_blend-dt)
        transform_goal=_camera_start.interpolate_with(transform_goal,1.-smoothstep(0.,.36,_camera_blend))
    camera.global_transform=transform_goal


func _make_hud() -> void:
    var canvas := CanvasLayer.new()
    canvas.name = "HUD"
    add_child(canvas)
    controls = CONTROLS.new()
    controls.name = "MobileControls"
    canvas.add_child(controls)
    controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    controls.reset_requested.connect(reset_player)
    controls.metrics_requested.connect(_toggle_stats)
    controls.quality_requested.connect(_open_graphics)
    controls.vehicle_tool.connect(_on_vehicle_tool)
    controls.lab_requested.connect(_open_lab)
    controls.modal_changed.connect(_modal_changed)
    var panel := PanelContainer.new()
    panel.position = Vector2(16, 16)
    panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var style := StyleBoxFlat.new()
    style.bg_color=Color(0.027,0.047,0.06,0.84)
    style.set_border_width_all(1)
    style.border_color=Color(.26,.40,.44,.7)
    style.set_corner_radius_all(14)
    style.content_margin_left=12
    style.content_margin_right=12
    style.content_margin_top=8
    style.content_margin_bottom=8
    panel.add_theme_stylebox_override("panel",style)
    canvas.add_child(panel)
    var col := VBoxContainer.new()
    col.mouse_filter=Control.MOUSE_FILTER_IGNORE
    panel.add_child(col)
    var title := Label.new()
    title.text="UNBOUND / RIVERSIDE"
    title.add_theme_font_size_override("font_size",15)
    col.add_child(title)
    _fps_label=Label.new()
    _fps_label.modulate=Color(.56,.95,.79)
    col.add_child(_fps_label)
    _speed_label=Label.new()
    _speed_label.add_theme_font_size_override("font_size",22)
    _speed_label.hide()
    col.add_child(_speed_label)
    _status_label=Label.new()
    _status_label.hide()
    col.add_child(_status_label)
    _hint_label=Label.new()
    _hint_label.text="Jump near a ledge to climb"
    _hint_label.modulate=Color(.88,.90,.70)
    _notice_elapsed=4.0
    col.add_child(_hint_label)
    for n in col.get_children():
        n.mouse_filter=Control.MOUSE_FILTER_IGNORE
    if ResourceLoader.exists("res://game/ui/WorldSettings.gd"):
        graphics_panel=load("res://game/ui/WorldSettings.gd").new()
        canvas.add_child(graphics_panel)
        graphics_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        graphics_panel.hide()
        controls.graphics_overlay=graphics_panel

func _toggle_stats() -> void:
    show_stats=not show_stats
    _status_label.visible=show_stats
    controls.set_menu_status(_settings_summary,show_stats)

func _open_lab() -> void:
    get_tree().paused=false
    get_tree().change_scene_to_file("res://game/LabBridge.tscn")

func _open_graphics() -> void:
    if is_instance_valid(graphics_panel):
        graphics_panel.open_menu()
    else:
        _notice("Settings module is not installed yet")

func _modal_changed(open: bool) -> void:
    modal=open
    if is_instance_valid(player):
        player.clear_controls()
    if is_instance_valid(session):
        session.set_modal(open)
    else:
        player.set_physics_process(not open and not resetting)
        player.set_process(not open and not resetting)
    get_tree().paused=open

func _notice(message: String) -> void:
    if is_instance_valid(_hint_label):
        _hint_label.text=message
        _hint_label.show()
        _notice_elapsed=2.8

func reset_player() -> void:
    if resetting:
        return
    resetting=true
    controls.release_all()
    if is_instance_valid(session):
        session.reset_session()
        parking.reset_cars()
        if is_instance_valid(tire_effects):tire_effects.clear_tracks()
        if is_instance_valid(vehicle_audio):vehicle_audio.reset_audio()
    player.clear_controls()
    player.set_physics_process(false)
    world.set_stream_focus(player)
    var feet: Vector3 = world.prepare_spawn()
    await get_tree().physics_frame
    await get_tree().physics_frame
    var ray:=PhysicsRayQueryParameters3D.create(feet+Vector3.UP*2,feet+Vector3.DOWN*2,1)
    var hit:=get_world_3d().direct_space_state.intersect_ray(ray)
    var ok: bool=not hit.is_empty() and player.reset_to(feet)
    world.resume_streaming()
    player.set_physics_process(not modal)
    player.set_process(not modal)
    resetting=false
    _notice("Returned to training start" if ok else "Spawn is blocked")

func _process(delta: float) -> void:
    if not is_instance_valid(controls) or resetting:
        return
    var c: Dictionary=controls.sample_controls()
    if not modal:
        if is_instance_valid(session):
            session.submit(c)
            world.set_stream_focus(session.stream_focus())
            _drive_camera(delta,c.look_delta)
            _update_car_lamps()
        else:
            player.set_controls(c.move,c.look_delta,c.sprint,c.jump_pressed,c.parkour_pressed,c.aim,c.attack_pressed,c.weapon_mode)
    _context_elapsed+=delta
    if _context_elapsed>=0.15 and not modal:
        _context_elapsed=0
        controls.set_jump_context(player.get_jump_context())
    _ui_elapsed+=delta
    if _ui_elapsed>=0.1:
        _ui_elapsed=0
        # Drying between weather events is gradual.
        if is_instance_valid(parking) and is_instance_valid(presentation):
            parking.set_wetness(presentation.wetness)
        _fps_label.text="%d FPS  ·  %s"%[Engine.get_frames_per_second(),RenderingServer.get_current_rendering_method().to_upper()]
        if is_instance_valid(session) and session.state=="drive":
            _speed_label.text="%03d km/h   %s"%[roundi(absf(session.car.get_speed_mps()*3.6)),str(car.gear) if car.gear>0 else ("R" if car.gear<0 else "N")]
        _update_car_lamps(true)
        if show_stats:
            var s: Dictionary=player.get_status()
            var w: Dictionary=world.get_stats()
            _status_label.text="%s  %.1f m/s\nCells %s  ·  draws %d"%[str(s.action).to_upper(),s.speed,w.get("resident",w.get("resident_cells","?")),RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)]
    if _notice_elapsed>0:
        _notice_elapsed-=delta
        if _notice_elapsed<=0:
            _hint_label.hide()
    if (car.global_position.y if is_instance_valid(session) and session.state=="drive" else player.global_position.y) < -15 and not resetting:
        reset_player()

func _notification(what: int) -> void:
    if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT]:
        # Mobile controls clear held inputs themselves, retaining any open modal.
        if is_instance_valid(player):
            player.clear_controls()
        if is_instance_valid(session):
            session.clear_drive()

func _smoke_test() -> void:
    for i in 12:
        await get_tree().physics_frame
    var report: Dictionary=player.rig.get_rig_report()
    var ok: bool=is_instance_valid(world) and is_instance_valid(player) and is_instance_valid(player.get_camera()) and player.grounded and report.get("bones",report.get("bone_count",0))==55
    print("MERGE SMOKE ",ok," rig=",report," grounded=",player.grounded," world=",world.get_stats())
    get_tree().quit(0 if ok else 1)
