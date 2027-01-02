extends SceneTree
const Index=preload("res://game/world/tomsk/TomskT8AnchorIndex.gd")
func _initialize()->void:
	var i:=Index.new()
	if not i.load_registry("res://game/world/tomsk/TomskT8ModelAnchors.json.gz"):
		printerr("Registry load failed");quit(1);return
	var ids:Dictionary={};var mapped:=0;var proposal:=0;var failures:=0
	for sector:String in i.sectors:
		for row:Dictionary in i.anchors_for_sector(int(sector)):
			if ids.has(row.id) or int(row.sector)!=int(sector):failures+=1
			ids[row.id]=true
			if row.confidence=="procedural_candidate":
				proposal+=1
				if row.placement_status!="anchor_only" or i.anchor_position(row)==null:failures+=1
			else:mapped+=1
			if row.source_id=="" or row.source=="" or row.kind=="":failures+=1
		for row:Dictionary in i.anchors_for_sector(int(sector),"",false):
			if row.confidence=="procedural_candidate":failures+=1
	print("T8 ANCHORS mapped=",mapped," proposed=",proposal," sectors=",i.sectors.size()," failures=",failures)
	quit(0 if failures==0 and mapped>0 and proposal>0 else 1)

