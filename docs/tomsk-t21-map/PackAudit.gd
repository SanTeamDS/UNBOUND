extends SceneTree
func _initialize()->void:
	var name:=String(ProjectSettings.get_setting("application/config/name"))
	if not name.contains("T21"):quit(7);return
	var base:="res://game/ui/tomsk_navigation/"
	var size_dict:={}
	var ok:=true
	for item in ["Streets.t21","District.t21","NOTICE.txt"]:
		var f:=FileAccess.open(base+item,FileAccess.READ)
		ok=ok and f!=null
		if f:size_dict[item]=f.get_length()
	var textures:={}
	for item in ["Ground","GroundMobile","Overview","OverviewMobile"]:
		var tex:=load(base+item+".png") as Texture2D
		ok=ok and tex!=null
		if tex:textures[item]=str(tex.get_size())
	var db=load(base+"Atlas.gd").new()
	ok=ok and db.start() and db.district_offsets.size()==1721
	var id:int=db.pick(Vector3(-2369.8536,50.,37.3295),Vector2.UP,0) if ok else 0
	ok=ok and db.names[id]=="проспект Ленина"
	print("T21_NATIVE_PACK ",JSON.stringify({"files":size_dict,"textures":textures,"names":db.names.size()-1,"ok":ok}))
	quit(0 if ok else 1)

