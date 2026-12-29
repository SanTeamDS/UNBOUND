extends RefCounted


static func add(district: Node, w: float, depth: float, h: float, typ: int, shop: int) -> void:
	# Shop 0 has a sawtooth roof. Keep the flat roofs' edges and centre lane clear.
	if shop == 0 or w <= 11.0:
		return

	# Connect to the rear of one existing HVAC cabinet. Its back is 0.58 m
	# behind its centre and the plinth extends another 0.07 m.
	var left := Vector3(-w * 0.25, h + 0.15, -depth * 0.13)
	var right := Vector3(w * 0.22, h + 0.15, -depth * 0.19)
	var unit := left if shop % 2 == 0 else right
	var stack := unit + Vector3.FORWARD * 1.28
	var height := 1.24 + 0.18 * (shop % 3)
	district.box("zinc", unit + Vector3(0, 0.51, -0.93), Vector3(0.52, 0.38, 0.70))
	district.box("iron", unit + Vector3(0, 0.51, -0.79), Vector3(0.56, 0.42, 0.06))
	district.box("base", stack + Vector3.UP * 0.36, Vector3(0.58, 0.72, 0.58))
	district.tube("zinc", stack + Vector3.UP * (0.72 + height) * 0.5, 0.36, height - 0.72)
	district.tube("zinc", stack + Vector3.UP * (height + 0.05), 0.56, 0.10)

	# Residential aerials sit behind the other cabinet, away from the grilles.
	if typ % 2 == 0:
		return
	var foot := (right if shop % 2 == 0 else left) + Vector3.FORWARD * 0.92
	var mast := 2.45 + 0.23 * (shop % 4)
	district.box("iron", foot + Vector3.UP * 0.16, Vector3(0.44, 0.32, 0.44))
	district.tube("zinc", foot + Vector3.UP * (mast + 0.32) * 0.5, 0.075, mast - 0.32)
	for i in range(3):
		var centre := foot + Vector3.UP * (mast - 0.10 - i * 0.29)
		district.box("iron", centre, Vector3(0.84 + i * 0.40, 0.045, 0.045))
