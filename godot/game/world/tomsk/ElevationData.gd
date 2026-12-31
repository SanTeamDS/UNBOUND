extends Resource
## Pre-baked EGM2008 elevations, little-endian float32 in north-to-south rows.
@export var width: int
@export var height: int
@export var compressed: PackedByteArray
func unpack() -> PackedFloat32Array:
	return compressed.decompress(width * height * 4, FileAccess.COMPRESSION_DEFLATE).to_float32_array()
