extends SceneTree
var fails:Array[String]=[]
var checks:=0
func check(ok:bool,label:String)->void:
 checks+=1
 if not ok:fails.append(label);printerr("FAIL ",label)
func _initialize()->void: run.call_deferred()
func run()->void:
 var zsrc=load("res://game/world/tomsk/TomskT22Zones.gd")
 var wsrc=load("res://game/world/tomsk/t23/TomskT23WalkFramework.gd")
 check(zsrc!=null and wsrc!=null,"both query modules available")
 if zsrc==null or wsrc==null:quit(1);return
 var zones=zsrc.new();var walk=wsrc.new()
 check(zones.open_zones(),"T22 pack opens");check(walk.open(),"T23 pack opens")
 var fixture:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/t23/TomskT23WalkFixture.json"))
 var cats:Dictionary={};var outside:int=0;var samples:int=0;var roads:int=0
 for site:Dictionary in fixture.sites:
  for p:Array in site.points:
   var at:=Vector2(float(p[0]),float(p[2]));var sector:int=walk.sector_at(at);var zone:Dictionary=zones.zone_at(at);var near:Dictionary=walk.nearest(at,2.,"all")
   samples+=1
   check(not near.is_empty() and float(near.distance_m)<0.25,"source point resolves to graph: "+str(site.id))
   check(not zone.is_empty() and zone.has("category"),"zone query resolves: "+str(site.id))
   if zone.get("category","")=="outside_city":outside+=1;check(int(zone.get("sector",-9))==-1,"outside sector contract");continue
   check(int(zone.get("sector",-1))==sector,"shared 500m owner grid "+str(site.id))
   check(zone.has("zone_id") and zone.has("source_id") and zone.has("confidence"),"zone provenance available")
   check(zone.has("surface_hint") and zone.has("material_category") and zone.has("surface_hint_basis"),"future surface/material contract")
   var cat:=str(zone.category);cats[cat]=int(cats.get(cat,0))+1
   if "road" in cat or "walk" in cat or "pavement" in cat:roads+=1
   var again:Dictionary=zones.zone_at(at);check(str(again.get("zone_id",""))==str(zone.get("zone_id","?")),"repeat query stable zone")
 var far:=Vector2(-1000000.,-1000000.);var outside_zone:Dictionary=zones.zone_at(far)
 check(outside_zone.get("category","")=="outside_city" and int(outside_zone.get("sector",-9))==-1,"clear out of city result")
 check(walk.sector_at(far)==-1 and walk.nearest(far,12.,"all").is_empty(),"outside graph empty")
 print("T22_T23_JOIN ",JSON.stringify({"checks":checks,"failed":fails,"samples":samples,"inside":samples-outside,"outside":outside,"zone_categories":cats,"road_like":roads,"note":"co-location and query compatibility only; no topology joins or invented routes"}))
 quit(0 if fails.is_empty() else 1)
