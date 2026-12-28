extends SceneTree
func _initialize():
	var img=Image.create_empty(2,2,true,Image.FORMAT_R8)
	img.fill(Color(.24,0,0))
	print("format via resource-saver: ",img.get("data"))
	quit()