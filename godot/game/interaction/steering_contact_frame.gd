extends RefCounted
## Pure presentation math in the vehicle's local frame (-Z forward, +Y up).
## Inputs are two points on the rotating Sport97 rim, not driving commands.
const TILT := preload("res://game/interaction/SportSeatProfile.gd").WHEEL_TILT
const HALF_SPAN := 0.158
const UP_OFFSET := 0.022

static func sample(left:Vector3,right:Vector3)->PackedVector3Array:
	var plane:=Basis(Vector3.RIGHT,TILT)
	var n:=plane.z
	var up:=plane.y
	var chord:Vector3=(right-left).slide(n)
	var span:=chord.length()
	var axis:=chord/span if span>.00001 else Vector3.RIGHT
	var radial_up:=n.cross(axis)
	var scale:=span/(2.0*HALF_SPAN)
	var center:Vector3=(left+right)*.5-radial_up*UP_OFFSET*scale
	var wheel_angle:=atan2(axis.dot(up),axis.dot(Vector3.RIGHT))
	# Follow the actual marks at modest steering angles; farther round,
	# slide/regrip along the SAME circular rim instead of crossing forearms.
	# Signed periodic result is continuous even at the +/- PI boundary.
	var exchange:=smoothstep(deg_to_rad(36.),deg_to_rad(82.),absf(wheel_angle))
	var angle:=lerpf(wheel_angle,deg_to_rad(64.)*sin(wheel_angle),exchange)
	var basis:=Basis(n,angle)
	var rim_up:=basis*up*UP_OFFSET*scale
	var rim_right:=basis*Vector3.RIGHT*span*.5
	var wrist:=Basis(n,angle*.65)
	return PackedVector3Array([center+rim_up-rim_right,center+rim_up+rim_right,
		wrist*Vector3(.1,-.42,-.9).normalized(),wrist*Vector3(-.05,-.36,-.92).normalized()])
