extends Resource
## Generated offline from OSM hydrography + revised T2. No external runtime IO.
@export var flags: PackedByteArray
@export var modified_tiles: PackedByteArray
@export var dry_offsets: PackedInt32Array
@export var dry_compressed: PackedByteArray
@export var coast_offsets: PackedInt32Array
@export var coast_compressed: PackedByteArray
@export var water_offsets: PackedInt32Array
@export var water_compressed: PackedByteArray
@export var bank_offsets: PackedInt32Array
@export var bank_compressed: PackedByteArray
@export var wet_tile_offsets: PackedInt32Array
@export var wet_ring_offsets: PackedInt32Array
@export var wet_roles: PackedByteArray
@export var wet_points: PackedVector2Array
@export var wet_probes: PackedVector2Array
@export var shore_ring: PackedVector2Array

func unpack(blob: PackedByteArray,count: int) -> PackedVector3Array:
	if count==0:return PackedVector3Array()
	var raw:=blob.decompress(count*12,FileAccess.COMPRESSION_DEFLATE).to_float32_array()
	var points:=PackedVector3Array()
	points.resize(count)
	for i in count:
		points[i]=Vector3(raw[i*3],raw[i*3+1],raw[i*3+2])
	return points

