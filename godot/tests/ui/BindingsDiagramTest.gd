extends SceneTree

var failed := 0

func _initialize() -> void:
    run.call_deferred()

func check(ok:bool, title:String) -> void:
    print("PASS " if ok else "FAIL ",title)
    if not ok: failed += 1

func snap(label:String) -> void:
    for i in 14: await process_frame
    if DisplayServer.get_name() != "headless":
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png("user://"+label+".png")

func pad(code:int) -> void:
    var e := InputEventJoypadButton.new()
    e.button_index = code
    e.pressed = true
    root.push_input(e,true)
    e.pressed = false
    root.push_input(e,true)

func button(code:int, down:bool) -> void:
    var e := InputEventJoypadButton.new()
    e.button_index = code
    e.pressed = down
    root.push_input(e,true)

func axis(code:int,value:float) -> void:
    var e := InputEventJoypadMotion.new()
    e.axis = code
    e.axis_value = value
    root.push_input(e,true)

func arrow(code:Key) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = true
    root.push_input(event,true)
    event.pressed = false
    root.push_input(event,true)

func device_row(m) -> void:
    var page:int = m.section_index
    var current_tab:Button = m.tabs.get_child(page)
    var first:Control = m.controls.sens
    for i in m.device_buttons.size():
        var device:Button = m.device_buttons[i]
        device.grab_focus()
        pad(JOY_BUTTON_DPAD_DOWN)
        check(first.has_focus(),"D-pad down to camera from "+device.text)
        pad(JOY_BUTTON_DPAD_UP)
        check(device.has_focus(),"D-pad up restores "+device.text)
        device.grab_focus()
        arrow(KEY_UP)
        check(current_tab.has_focus() and m.section_index==page,"Up reaches active tab from "+device.text)
        arrow(KEY_DOWN)
        check(device.has_focus(),"Down returns from tab to "+device.text)
        device.grab_focus()
        axis(JOY_AXIS_LEFT_Y,.9)
        axis(JOY_AXIS_LEFT_Y,0)
        check(first.has_focus(),"Stick down to camera from "+device.text)
        axis(JOY_AXIS_LEFT_Y,-.9)
        axis(JOY_AXIS_LEFT_Y,0)
        check(device.has_focus(),"Stick up restores "+device.text)
    m.device_buttons[0].grab_focus()
    arrow(KEY_LEFT)
    check(m.device_buttons[0].has_focus(),"Left stays at first device")
    for i in range(1,4):
        pad(JOY_BUTTON_DPAD_RIGHT)
        check(m.device_buttons[i].has_focus(),"Horizontal device navigation %d" % i)
    pad(JOY_BUTTON_DPAD_RIGHT)
    check(m.device_buttons[3].has_focus(),"Right stays at last device")
    arrow(KEY_LEFT)
    arrow(KEY_DOWN)
    check(first.has_focus(),"Keyboard down reaches camera")
    arrow(KEY_UP)
    check(m.device_buttons[2].has_focus(),"Keyboard up restores controller")

func run() -> void:
    var isolated = root.get_node("ControlProfile")
    isolated.storage_path = "user://qa-diagrams.cfg"
    isolated.reset_defaults(false)
    var world = preload("res://game/World.tscn").instantiate()
    world.preview_settings = true
    root.add_child(world)
    current_scene = world
    for i in 4: await process_frame
    var m = world.menu
    m._section(m.CATEGORIES.keys().find("Управление"))
    await process_frame
    device_row(m)
    world.driver.select_pad(0)
    axis(JOY_AXIS_LEFT_Y,.94)
    button(JOY_BUTTON_DPAD_DOWN,true)
    axis(JOY_AXIS_LEFT_Y,.94)
    var before_disconnect = root.gui_get_focus_owner()
    world.driver.select_pad(-1)
    m._process(.5)
    check(m.held.is_empty() and m.pad_direction==Vector2i.ZERO and before_disconnect==root.gui_get_focus_owner(),"Unplugging a held stick stops scrolling and clears D-pad")
    button(JOY_BUTTON_DPAD_DOWN,false)
    axis(JOY_AXIS_LEFT_Y,0)
    m.device_buttons[2].pressed.emit()
    var panel = m.assignments_panel
    var profile = panel.profile
    profile.diagram_family = 1
    panel._set_mode(2)
    await process_frame
    pad(JOY_BUTTON_DPAD_DOWN)
    check(panel.is_ancestor_of(root.gui_get_focus_owner()) and not panel.tabs.is_ancestor_of(root.gui_get_focus_owner()),"D-pad reaches editor")
    panel.bind_buttons.handbrake.grab_focus()
    await snap("xbox")
    check(not panel.flip.visible, "Standard Xbox has no rear controls")
    panel._choose_model()
    await snap("models")
    panel.model_grid.get_child(panel.Models.ORDER.find(5)).pressed.emit()
    panel.bind_buttons.handbrake.grab_focus()
    await snap("elite")
    pad(JOY_BUTTON_A)
    check(panel.capture_action=="handbrake","A activates focused binding")
    button(JOY_BUTTON_B,true)
    panel._connection(panel.last_device,false)
    check(panel.capture_action=="" and panel.cancel_started<0,"Disconnect cancels remapping and held cancel gesture")
    panel._capture_gamepad("handbrake")
    pad(JOY_BUTTON_B)
    check(panel.capture_action=="" and panel.visible and panel.bind_buttons.handbrake.has_focus() and profile.pad.handbrake.button==JOY_BUTTON_A,"Tap B cancels capture without losing focus")
    panel._capture_gamepad("reset")
    button(JOY_BUTTON_B,true)
    panel.cancel_started = Time.get_ticks_msec() - 650
    button(JOY_BUTTON_B,false)
    check(panel.capture_action=="" and profile.pad.reset.button==JOY_BUTTON_B,"Hold B can bind the cancel button")
    panel._capture_gamepad("brake")
    axis(JOY_AXIS_TRIGGER_RIGHT,1)
    check(panel.capture_action=="brake" and panel.help.text.contains("Газ") and profile.pad.brake.axis==JOY_AXIS_TRIGGER_LEFT,"Brake cannot silently share accelerator")
    axis(JOY_AXIS_TRIGGER_RIGHT,0)
    pad(JOY_BUTTON_B)
    check(profile.pad_conflict("aim",JOY_AXIS_TRIGGER_LEFT,1)=="" and profile.pad_conflict("steer_right",JOY_AXIS_LEFT_X,1)=="","Allow separate contexts and opposite axis directions")
    panel._capture_gamepad("handbrake")
    pad(JOY_BUTTON_PADDLE1)
    check(profile.pad.handbrake.get("button")==JOY_BUTTON_PADDLE1 and panel.rear,"Paddle preview reveals back")
    await snap("paddles")
    panel._toggle_test()
    button(JOY_BUTTON_A,true)
    check(panel.live==JOY_BUTTON_A and panel.help.text.contains("дубль"),"Duplicate signal explained")
    button(JOY_BUTTON_X,true)
    axis(JOY_AXIS_LEFT_X,-0.6)
    axis(JOY_AXIS_LEFT_Y,0.8)
    axis(JOY_AXIS_RIGHT_X,0.45)
    axis(JOY_AXIS_TRIGGER_LEFT,0.28)
    axis(JOY_AXIS_TRIGGER_RIGHT,0.81)
    check(panel.pad_view.held.size()==2 and panel.pad_view.pressure.is_equal_approx(Vector2(.28,.81)),"Simultaneous face buttons and triggers")
    check(panel.pad_view.sticks.is_equal_approx(Vector4(-.6,.8,.45,0)),"Simultaneous analog sticks")
    await snap("live")
    button(JOY_BUTTON_X,false)
    check(panel.live==JOY_BUTTON_A and not panel.pad_view._hot(JOY_BUTTON_X),"Release one of two buttons")
    button(JOY_BUTTON_A,false)
    for index in 6: axis(index,0)
    check(panel.live==-1 and panel.pad_view.held.is_empty() and panel.pad_view.pressure==Vector2.ZERO and panel.pad_view.sticks==Vector4.ZERO,"Release clears all indicators")
    check(panel.help.text.contains("отпущены"),"Released inputs clear the last button hint")
    await snap("released")
    button(JOY_BUTTON_PADDLE3,true)
    check(panel.rear and panel.live==JOY_BUTTON_PADDLE3 and profile.pad.handbrake.button==JOY_BUTTON_PADDLE1,"Probe has no binding side effects")
    button(JOY_BUTTON_PADDLE3,false)
    var key := InputEventKey.new()
    key.pressed = true
    key.physical_keycode = KEY_J
    root.push_input(key,true)
    check(panel.help.text.contains("Клавиатура") and profile.pad.handbrake.button == JOY_BUTTON_PADDLE1,"Keyboard-emulating paddle leaves assignments intact")
    pad(JOY_BUTTON_B)
    check(not panel.testing and panel.visible and panel.probe.has_focus(),"B exits probe only")
    panel._toggle_test()
    pad(JOY_BUTTON_START)
    check(not panel.testing and panel.visible,"Start exits probe")
    panel._toggle_test()
    key.physical_keycode = KEY_ESCAPE
    root.push_input(key,true)
    check(not panel.testing and panel.visible,"Esc exits probe")
    for tap in [false,true]:
        panel._toggle_test()
        var press:InputEvent = InputEventScreenTouch.new() if tap else InputEventMouseButton.new()
        if not tap: press.button_index = MOUSE_BUTTON_LEFT
        press.position = panel.probe.get_global_rect().get_center()
        press.pressed = true
        root.push_input(press,true)
        press.pressed = false
        root.push_input(press,true)
        check(not panel.testing and panel.visible,"Exit probe with " + ("touch" if tap else "mouse"))
    check(profile.diagram_family==5 and panel.Models.rear_count(panel.family)==4,"Elite selection saved")
    check(panel.bind_buttons.has_all(profile.DRIVE_KEYS.keys()),"All driving commands on controller tab")
    panel.bind_buttons.shift_up.grab_focus()
    check(panel.bind_buttons.shift_down.text=="LB" and panel.bind_buttons.shift_up.text=="RB","Manual gearbox defaults")
    await snap("manual")
    panel._capture_gamepad("shift_up")
    pad(JOY_BUTTON_PADDLE1)
    check(panel.capture_action=="shift_up" and panel.help.text.contains("Ручник"),"Occupied paddle cannot shadow handbrake")
    pad(JOY_BUTTON_PADDLE2)
    check(profile.driving_button(JOY_BUTTON_PADDLE2,true)=="shift_up" and panel.rear,"Paddle shift preview")
    await snap("gearbox")
    check(panel.scroll.get_global_rect().has_point(panel.bind_buttons.shift_up.get_global_rect().get_center()),"Remapped gear stays in view")
    panel.bind_buttons.shift_up.get_parent().get_child(2).pressed.emit()
    check(profile.driving_button(JOY_BUTTON_PADDLE2,true)=="" and profile.pad_binding("shift_up").is_empty(),"Unassigned gear stays clear")
    panel.bind_buttons.shift_up.get_parent().get_child(2).pressed.emit()
    check(profile.driving_button(JOY_BUTTON_RIGHT_SHOULDER,true)=="shift_up","Restore automatic binding")
    check(panel.Models.extra_name("Elite",JOY_BUTTON_PADDLE2)=="P3" and panel.Models.extra_name("Elite",JOY_BUTTON_PADDLE3)=="P2","SDL paddle order translated to Elite markings")
    panel._set_model(2)
    check(not panel.flip.visible and not panel.rear,"Standard PS has no rear controls")
    panel.bind_buttons.jump.grab_focus()
    check(panel.bind_buttons.jump.text=="Крест","PlayStation face names")
    await snap("ps")
    panel._set_model(6)
    check(panel.flip.visible and panel._paddle(JOY_BUTTON_PADDLE2) and not panel._paddle(JOY_BUTTON_PADDLE3),"Edge has two rear keys, excludes Fn")
    panel.bind_buttons.jump.grab_focus()
    await snap("edge")
    panel.bind_buttons.handbrake.grab_focus()
    await snap("edgeback")
    panel._set_model(7)
    panel._flip()
    await snap("switch2")
    for index in [4,8,9]:
        panel._set_model(index)
        check(panel.Models.rear_count(panel.family)=={4:0,8:2,9:4}[index],"Generic rear count %d" % index)
    check(panel.Models.detect("Xbox One Elite 2 Controller")=="Elite" and panel.Models.detect("DualSense Edge Wireless Controller")=="Edge","Specific models precede families")
    profile.set_pad_button("handbrake",JOY_BUTTON_A)
    panel._set_model(3)
    check(panel.bind_buttons.jump.text=="B","Nintendo face layout")
    await snap("switch")
    panel._set_mode(1)
    m.bindings.buttons.jump.pressed.emit()
    panel.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
    check(m.bindings.pending=="","Focus loss cancels foot key capture")
    panel._set_mode(1)
    m.bindings.buttons.jump.grab_focus()
    await snap("keyboard")
    check(panel.bind_buttons.has_all(profile.DRIVE_KEYS.keys()),"All driving commands on keyboard tab")
    check(panel.key_view._selected==KEY_SPACE and panel.key_view._labels.has(KEY_W),"Foot and driving keys on diagram")
    var previous:Dictionary = m.bindings.keys.duplicate()
    m.bindings.assign("jump",KEY_J)
    m.bindings.assign("sprint",KEY_CTRL)
    m.bindings.assign("forward",KEY_U)
    world.hud._set_device(&"keyboard_mouse")
    var hints:Array = world.hud._foot_hints()
    check(hints[0][0]=="U A S D" and hints[1][0]==OS.get_keycode_string(KEY_CTRL) and hints[2][0]=="J","Foot HUD follows remapped keys")
    m.bindings.keys = previous
    m.bindings.refresh()
    check(profile.keys.horn == KEY_G and profile.keys.view==KEY_C and profile.keys.wipers==KEY_V,"Distinct driving defaults")
    check(panel.bind_buttons.has("record_csv") and panel.key_view._labels.has(KEY_F3),"Telemetry keys exposed")
    panel._capture_key("telemetry_panel")
    key.physical_keycode = KEY_F8
    root.push_input(key,true)
    check(profile.keys.telemetry_panel==KEY_F8 and m.controls.telemetry.caption.text.contains("F8"),"Telemetry remap and hint")
    for device in [1,2,0,3]:
        panel._set_mode(device)
        await process_frame
        await process_frame
        var entries := []
        for row in panel.body.get_children():
            for child in row.get_children():
                if child is Control and child.focus_mode==Control.FOCUS_ALL:
                    entries.append(child)
                    break
        var correct := true
        for field in entries:
            pad(JOY_BUTTON_DPAD_DOWN)
            if not field.has_focus():
                correct = false
                print("Expected ",field.get_path()," got ",root.gui_get_focus_owner())
                break
        check(correct and entries.size()>1,"Linear focus device %d" % device)
    panel._set_mode(0)
    var original_jump:Dictionary = profile.touch.jump.duplicate()
    panel.touch_editors.jump.pressed.emit()
    panel.body.get_child(1).get_child(1).value = .42
    pad(JOY_BUTTON_B)
    check(panel.visible and panel.touch_editors.jump.has_focus() and profile.touch.jump == original_jump,"Back cancels one touch edit and restores the same action")
    panel.touch_editors.jump.pressed.emit()
    panel.body.get_child(1).get_child(1).value = .42
    panel.body.get_child(5).pressed.emit()
    check(panel.touch_editors.jump.has_focus() and is_equal_approx(profile.touch.jump.position.x,.42),"Apply touch edit returns to same action")
    profile.reset_defaults()
    panel.hide()
    m.hide()
    world.hud.show()
    world.telemetry.set_level(1)
    for i in 60:
        world.telemetry._physics_process(1.0/15.0)
    await snap("dynamics")
    world.telemetry.set_level(2)
    await snap("wheels")
    world.telemetry.set_level(0)
    world.hud.last_device = &"touch"
    world.controls.show()
    world.controls.set_weapon_mode(1)
    var center:Vector2 = world.controls.joy_origin
    world.controls.handle_touch(0,center,true)
    world.controls.handle_drag(0,center+Vector2(42,-90),Vector2(42,-90))
    world.controls.handle_touch(1,world.controls.buttons.jump,true)
    world.hud.queue_redraw()
    await snap("touch")
    world.controls.release_all()
    world.vehicle_audio.bind_vehicle(null)
    world.queue_free()
    paused = false
    await process_frame
    quit(1 if failed else 0)
