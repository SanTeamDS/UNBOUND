extends SceneTree
# Run with Godot --headless --path godot --script ../tools/bake_surface_detail.gd
# Deterministic, periodic height fields. No external images or runtime baking.
func _initialize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42089
	for kind in ["skin", "flannel", "jersey"]:
		var size := 1024 if kind == "skin" else 256
		var height := Image.create_empty(size,size,false,Image.FORMAT_RF)
		var normals := Image.create_empty(size,size,false,Image.FORMAT_RGB8)
		var finish := Image.create_empty(size,size,false,Image.FORMAT_L8)
		for y in size:
			for x in size:
				var u := TAU * x / size
				var v := TAU * y / size
				var noise := rng.randf() - 0.5
				var h := 0.0
				match kind:
					"skin":
						h = noise * 0.38 - 0.36 * pow(rng.randf(), 18.0)
					"flannel":
						# Align the weave to the 42 repeats in the Check albedo.
						h = 0.33 * sin(42*u) * sin(42*v) + noise * 0.09
					"jersey":
						h = 0.21 * sin(52*u + 0.62*sin(36*v)) + 0.13*cos(36*v) + noise * 0.07
				height.set_pixel(x,y,Color(h,0,0))
				finish.set_pixel(x,y,Color(clampf(0.85 - h * 0.32,0,1),0,0))
		for y in size:
			for x in size:
				var dx := height.get_pixel((x+1)%size,y).r - height.get_pixel((x+size-1)%size,y).r
				var dy := height.get_pixel(x,(y+1)%size).r - height.get_pixel(x,(y+size-1)%size).r
				var n := Vector3(-dx,dy,1).normalized() * 0.5 + Vector3.ONE * 0.5
				normals.set_pixel(x,y,Color(n.x,n.y,n.z))
		var path: String = "res://game/services/detail/" + kind
		if normals.save_png(path+"_normal.png") != OK or finish.save_png(path+"_roughness.png") != OK:
			quit(1)
			return
	quit()
