extends RefCounted
## Temporary functional transfer. Avatar is concealed in the unvalidated
## cabin; physical driver ownership and actual player transform are retained.
var p: CharacterBody3D
var car: Node3D
var base: Dictionary={}
var exit_floor_world:=Vector3.INF
func setup(actor:CharacterBody3D,v:Node3D)->void:
 p=actor;car=v
func begin()->void:
 var gait=preload("res://game/player/native_gait.gd").new()
 gait.configure(p.rig.skeleton,p.rig.GROUND_BANK)
 base=gait.sample(0.,Vector3.ZERO)
 exit_floor_world=Vector3.INF
func set_validated_exit_floor(feet:Vector3)->void:exit_floor_world=feet
func door(_t:float)->float:return 0.
func apply(_t:float,_exiting:bool)->void:
 p.global_transform=car.get_anchor("seat_driver")
 p.rig.hide()
