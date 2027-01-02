shader_type spatial;
render_mode cull_disabled;
uniform vec4 base_color : source_color = vec4(0.7,0.7,0.7,1.0);
uniform sampler2D asphalt_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D paving_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D concrete_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 world_pos;
varying vec2 extra_mask;
void vertex(){world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;extra_mask=UV2;}
void fragment(){
 vec4 weights=clamp(COLOR,vec4(0.0),vec4(1.0));
 vec2 extras=clamp(extra_mask,vec2(0.0),vec2(1.0));
 float sum=dot(weights,vec4(1.0))+extras.x+extras.y;
 vec3 c=texture(asphalt_tex,world_pos.xz/4.0).rgb*weights.r
 +texture(paving_tex,world_pos.xz/2.4).rgb*weights.g
 +texture(gravel_tex,world_pos.xz/2.0).rgb*weights.b
 +texture(earth_tex,world_pos.xz/3.2).rgb*weights.a
 +texture(concrete_tex,world_pos.xz/2.4).rgb*extras.x
 +texture(grass_tex,world_pos.xz/2.2).rgb*extras.y;
 ALBEDO=(c+base_color.rgb*max(0.0,1.0-sum))/max(1.0,sum);
 ROUGHNESS=mix(1.0,0.88,clamp(weights.r+weights.g,0.0,1.0));METALLIC=0.0;
}
