extends Resource
## Explicit T5-only patches, no modification of historical T3 base.
@export var tile_ids:PackedInt32Array
@export var patch_offsets:PackedInt32Array
@export var deck_offsets:PackedInt32Array
@export var patch_compressed:PackedByteArray
@export var deck_compressed:PackedByteArray
func unpack(data:PackedByteArray,count:int)->PackedVector3Array:
	if count<=0:return PackedVector3Array()
	var raw:=data.decompress(count*12,FileAccess.COMPRESSION_DEFLATE).to_float32_array()
	if raw.size()!=count*3:return PackedVector3Array()
	var result:=PackedVector3Array();result.resize(count)
	for i in count:result[i]=Vector3(raw[3*i],raw[3*i+1],raw[3*i+2])
	return result
