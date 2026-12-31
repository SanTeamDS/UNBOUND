extends Resource
## Offline AABB lookup for exact T3 water/coast/bank triangles. Unlike the 500m
## streaming ownership buckets, every overlapped 62.5m cell references a face.
@export var coast_offsets: PackedByteArray
@export var coast_refs: PackedByteArray
@export var water_offsets: PackedByteArray
@export var water_refs: PackedByteArray
@export var bank_offsets: PackedByteArray
@export var bank_refs: PackedByteArray

func unpack_offsets(data:PackedByteArray,count:int)->PackedInt32Array:
	return data.decompress(count*4,FileAccess.COMPRESSION_DEFLATE).to_int32_array()

func unpack_refs(data:PackedByteArray,count:int)->PackedInt32Array:
	if count==0:return PackedInt32Array()
	return data.decompress(count*4,FileAccess.COMPRESSION_DEFLATE).to_int32_array()

