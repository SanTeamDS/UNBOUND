extends "res://game/interaction/vehicle_seat_pose.gd"
## Runs the exact unpromoted local shoe correction in the real World.
## This does not substitute a vehicle, avatar, door, camera, or collision.
var surface_candidate:=preload("res://tests/integration/NativeSeatSoleR4SurfaceCandidate.gd").new()
func setup(actor:CharacterBody3D,v:Node3D)->void:
	super(actor,v)
	surface_candidate.setup(rig)
func begin()->void:
	super()
	surface_candidate.begin(p)
func apply(t:float,exiting:bool)->void:
	super(t,exiting)
	surface_candidate.correct(self,t,exiting)
