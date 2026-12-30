extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func run() -> void:
	var pad := preload("res://game/ui/mobile_controls.gd").new()
	root.add_child(pad)
	for width in [1280,1600]:
		pad.size = Vector2(width,720)
		await process_frame
		pad.set_weapon_mode(1)
		for key in ["attack","aim","jump","weapon"]:
			check(pad._pick_button(pad.buttons[key]) == key, "%d target %s" % [width,key])
		var center := pad.joy_origin
		pad.handle_touch(0,center,true)
		pad.handle_drag(0,center+Vector2.UP*3,Vector2.UP*3)
		check(pad.joy_value.is_zero_approx(), "Dead zone")
		pad.handle_drag(0,center+Vector2.UP*95,Vector2.UP*92)
		pad.handle_touch(1,pad.buttons.jump,true)
		check(pad.jump_edge and pad.get_sprint_arc().visible and pad.joy_value == Vector2.UP, "Sprint and jump")
		pad.handle_touch(1,pad.buttons.jump,false)
		check(pad.joystick_id == 0, "Jump release preserves stick")
		pad.handle_touch(0,center,false,true)
		check(pad.joy_origin == center and pad.joy_value.is_zero_approx(), "Canceled stick resets")
		pad.handle_touch(2,pad.buttons.weapon,true)
		pad.handle_drag(2,pad.buttons.weapon+Vector2.RIGHT*30,Vector2.RIGHT*30)
		pad._process(0.5)
		pad.handle_touch(2,pad.buttons.weapon,false)
		check(not pad.picker_open and pad.weapon_mode == 1, "Drag cancels hold")
		pad.handle_touch(3,pad.buttons.weapon,true)
		pad._process(0.5)
		check(pad.picker_open and pad.roles.is_empty(), "Hold opens equipment and releases pointers")
		pad.release_all()
	for factor in [0.7,1.3]:
		pad.configure_touch(factor,0.55,true)
		check(pad.buttons.jump.x<pad.size.x*.5 and pad.joy_origin.x>pad.size.x*.5,"Left hand swaps sides")
		check(pad._pick_button(pad.buttons.jump+Vector2.RIGHT*50*factor)=="jump","Scaled target")
		pad.handle_touch(4,pad.joy_origin,true)
		check(pad.joystick_id==4,"Mirrored stick accepts touch")
		pad.handle_touch(4,pad.joy_origin,false)
	pad.queue_free()
	await process_frame
	quit(1 if failures else 0)
