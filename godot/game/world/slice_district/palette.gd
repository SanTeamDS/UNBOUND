extends RefCounted
const TEX="res://game/world/slice_district/textures/"
static func photo(key:String,tint:Color,repeat:float,ns:float)->StandardMaterial3D:
	var m:=StandardMaterial3D.new();m.resource_name=key;m.albedo_color=tint
	m.albedo_texture=load(TEX+key+"_color.jpg")
	m.normal_texture=load(TEX+key+"_normal.jpg");m.normal_enabled=true;m.normal_scale=ns
	m.roughness_texture=load(TEX+key+"_roughness.jpg");m.roughness_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_RED;m.roughness=.92
	m.uv1_triplanar=true;m.uv1_world_triplanar=true;m.uv1_scale=Vector3.ONE*repeat
	m.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m
