extends SceneTree
func _initialize():
	var errors=0
	var t_skin=ResourceLoader.load("res://native_assets/slice_human/skin.webp")
	if not t_skin or t_skin.get_width()!=1024 or t_skin.get_height()!=1024: errors+=1
	print("SOURCE skin ",t_skin.get_width(),"x",t_skin.get_height())
	var ct_skin0=CompressedTexture2D.new()
	if ct_skin0.load("res://.godot/imported/skin.webp-621fc61cd0a4b394ef416d09ea549ede.s3tc.ctex")!=OK or ct_skin0.get_width()!=1024: errors+=1
	print("CACHE skin 0 ", ct_skin0.get_width(),"x",ct_skin0.get_height())
	var ct_skin1=CompressedTexture2D.new()
	if ct_skin1.load("res://.godot/imported/skin.webp-621fc61cd0a4b394ef416d09ea549ede.etc2.ctex")!=OK or ct_skin1.get_width()!=1024: errors+=1
	print("CACHE skin 1 ", ct_skin1.get_width(),"x",ct_skin1.get_height())
	var t_outfit=ResourceLoader.load("res://native_assets/slice_human/outfit.webp")
	if not t_outfit or t_outfit.get_width()!=1024 or t_outfit.get_height()!=1024: errors+=1
	print("SOURCE outfit ",t_outfit.get_width(),"x",t_outfit.get_height())
	var ct_outfit0=CompressedTexture2D.new()
	if ct_outfit0.load("res://.godot/imported/outfit.webp-71d3cc435df6826a6661258a96adf19c.s3tc.ctex")!=OK or ct_outfit0.get_width()!=1024: errors+=1
	print("CACHE outfit 0 ", ct_outfit0.get_width(),"x",ct_outfit0.get_height())
	var ct_outfit1=CompressedTexture2D.new()
	if ct_outfit1.load("res://.godot/imported/outfit.webp-71d3cc435df6826a6661258a96adf19c.etc2.ctex")!=OK or ct_outfit1.get_width()!=1024: errors+=1
	print("CACHE outfit 1 ", ct_outfit1.get_width(),"x",ct_outfit1.get_height())
	var t_boot=ResourceLoader.load("res://native_assets/slice_human/boot.webp")
	if not t_boot or t_boot.get_width()!=512 or t_boot.get_height()!=512: errors+=1
	print("SOURCE boot ",t_boot.get_width(),"x",t_boot.get_height())
	var ct_boot0=CompressedTexture2D.new()
	if ct_boot0.load("res://.godot/imported/boot.webp-4d8fe803c2fbad484e768b7c6f91f667.s3tc.ctex")!=OK or ct_boot0.get_width()!=512: errors+=1
	print("CACHE boot 0 ", ct_boot0.get_width(),"x",ct_boot0.get_height())
	var ct_boot1=CompressedTexture2D.new()
	if ct_boot1.load("res://.godot/imported/boot.webp-4d8fe803c2fbad484e768b7c6f91f667.etc2.ctex")!=OK or ct_boot1.get_width()!=512: errors+=1
	print("CACHE boot 1 ", ct_boot1.get_width(),"x",ct_boot1.get_height())
	quit(0 if errors==0 else 1)
