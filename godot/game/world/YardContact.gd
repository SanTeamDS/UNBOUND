extends RefCounted
## Static near-field occlusion from the actual footprints of the course.
## One R8 map, shared by dry/wet paving and the two concrete runways.
const SIZE := 512
const SCALE := SIZE / 40.0
var mask: ImageTexture

func bake(batch: Dictionary, targets: Array, street: Array[Rect2]) -> void:
	if mask: return
	var footprints := street.duplicate()
	for key in ["vault","mantle","climb","reject","concrete","frame"]:
		for pose: Transform3D in batch.get(key,[]):
			var size := pose.basis.get_scale()
			if pose.origin.y-size.y*0.5 > 0.03 or size.y < 0.12: continue
			var span := Vector2(size.x,size.z)
			footprints.append(Rect2(Vector2(pose.origin.x,pose.origin.z)-span*0.5,span))
	for target: Node3D in targets:
		var center := Vector2(target.position.x,target.position.z)
		footprints.append(Rect2(center-Vector2(0.275,0.225),Vector2(0.55,0.45)))
	footprints.append(Rect2(-12,-10,4,4)) # Inclined practice ramp.
	mask = rasterize(footprints,Vector2i(SIZE,SIZE),SCALE)

static func rasterize(footprints: Array[Rect2], size: Vector2i, scale_px: float) -> ImageTexture:
	var image := Image.create_empty(size.x,size.y,false,Image.FORMAT_R8)
	var center := Vector2(size)*0.5
	# Draw wide, weak bands first, so adjoining stairs cannot erase one another.
	for ring in range(12,-1,-1):
		var radius := ring / scale_px
		var strength := 0.53*exp(-radius*9.0)+0.47*exp(-radius*3.1)
		var ink := Color(strength,0,0)
		for foot in footprints:
			var start := foot.position*scale_px+center
			var end := foot.end*scale_px+center
			var bounds := Rect2i(Vector2i(start.round()),Vector2i(end.round()-start.round()))
			# Three overlapping spans soften the square corners.
			for ratio in [0.0,0.70,1.0]:
				var dx := roundi(ring*ratio)
				var dy := roundi(sqrt(float(ring*ring-dx*dx)))
				image.fill_rect(bounds.grow_individual(dx,dy,dx,dy),ink)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
