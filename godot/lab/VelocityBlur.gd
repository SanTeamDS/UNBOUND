extends CompositorEffect

# Sample the renderer's motion vectors before tonemapping. The HUD is drawn
# later, and cabin geometry moving with the camera has near-zero velocity.
const SOURCE := """
#version 450
layout(local_size_x=8,local_size_y=8) in;
layout(set=0,binding=0,rgba16f) uniform readonly image2D src;
layout(set=0,binding=1,rgba16f) uniform writeonly image2D dst;
layout(set=0,binding=2) uniform sampler2D motion;
layout(set=0,binding=3) uniform sampler2D depth;
layout(push_constant,std430) uniform Params { vec4 settings; };
void main() {
	ivec2 p=ivec2(gl_GlobalInvocationID.xy);
	ivec2 size=imageSize(src);
	if(any(greaterThanEqual(p,size))) return;
	vec4 base=imageLoad(src,p);
	if(settings.x==0.0){ imageStore(dst,p,base); return; }
	vec2 v=texelFetch(motion,p,0).xy*vec2(size);
	float speed=length(v);
	if(!(speed>1.0) || speed>float(size.x)*0.28){ imageStore(dst,p,base); return; }
	vec2 span=v*min(settings.x,14.0/speed);
	float z=texelFetch(depth,p,0).x;
	vec3 acc=base.rgb;
	float sum=1.0;
	for(int i=-4;i<=4;++i){
		if(i==0) continue;
		ivec2 q=clamp(ivec2(round(vec2(p)+span*(float(i)/8.0))),ivec2(0),size-1);
		float dz=abs(texelFetch(depth,q,0).x-z);
		float w=(1.0-smoothstep(0.02,0.12,dz/max(z,0.00001)))*(1.0-0.09*abs(float(i)));
		acc+=imageLoad(src,q).rgb*w;
		sum+=w;
	}
	imageStore(dst,p,vec4(acc/sum,base.a));
}
"""
var rd: RenderingDevice
var shader: RID
var pipeline: RID
var point: RID
var last_us := 0
var strength := 0.5

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = true
	access_resolved_color = true
	access_resolved_depth = true

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and rd:
		if shader.is_valid(): rd.free_rid(shader)
		if point.is_valid(): rd.free_rid(point)

func _prepare() -> void:
	rd = RenderingServer.get_rendering_device()
	var source := RDShaderSource.new()
	source.source_compute = SOURCE
	var spirv := rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error(spirv.compile_error_compute)
		return
	shader = rd.shader_create_from_spirv(spirv)
	pipeline = rd.compute_pipeline_create(shader)
	var sampler := RDSamplerState.new()
	sampler.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	point = rd.sampler_create(sampler)

func _binding(slot: int, texture: RID) -> RDUniform:
	var u := RDUniform.new()
	u.binding = slot
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE if slot < 2 else RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	if slot >= 2: u.add_id(point)
	u.add_id(texture)
	return u

func _render_callback(_type: int, data: RenderData) -> void:
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers: return
	if not rd: _prepare()
	if not pipeline.is_valid(): return
	var size := buffers.get_internal_size()
	var now := Time.get_ticks_usec()
	var dt := (now-last_us)*0.000001
	last_us = now
	if dt > 0.1 or size.x < 1 or size.y < 1: return
	var context := &"unbound_blur"
	if not buffers.has_texture(context,&"scratch"):
		buffers.create_texture(context,&"scratch",RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,RenderingDevice.TEXTURE_SAMPLES_1,size,1,1,true,false)
	var scratch := buffers.get_texture_slice(context,&"scratch",0,0,1,1)
	for eye in buffers.get_view_count():
		var color := buffers.get_color_layer(eye)
		var velocity := buffers.get_velocity_layer(eye)
		var depth := buffers.get_depth_layer(eye)
		if not velocity.is_valid() or not depth.is_valid(): continue
		var m := _binding(2,velocity)
		var d := _binding(3,depth)
		var copy := UniformSetCacheRD.get_cache(shader,0,[_binding(0,color),_binding(1,scratch),m,d])
		var blur := UniformSetCacheRD.get_cache(shader,0,[_binding(0,scratch),_binding(1,color),m,d])
		var cmd := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(cmd,pipeline)
		for stage in 2:
			if stage: rd.compute_list_add_barrier(cmd)
			rd.compute_list_bind_uniform_set(cmd,blur if stage else copy,0)
			var shutter := clampf(0.006/maxf(dt,0.001),0.15,1.0) if stage else 0.0
			shutter *= strength
			rd.compute_list_set_push_constant(cmd,PackedFloat32Array([shutter,0,0,0]).to_byte_array(),16)
			rd.compute_list_dispatch(cmd,ceili(size.x/8.0),ceili(size.y/8.0),1)
		rd.compute_list_end()

