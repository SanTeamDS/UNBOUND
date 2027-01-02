shader_type spatial;
render_mode cull_disabled;
uniform vec4 base_color : source_color = vec4(0.7,0.7,0.7,1.0);
uniform sampler2D asphalt_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D paving_tex : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 world_pos;
void vertex(){world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;}
void fragment(){
 float asphalt_weight=clamp(COLOR.r,0.0,1.0);
 float paving_weight=clamp(COLOR.g,0.0,1.0)*(1.0-asphalt_weight);
 vec3 asphalt=texture(asphalt_tex,world_pos.xz/4.0).rgb;
 vec3 paving=texture(paving_tex,world_pos.xz/2.4).rgb;
 ALBEDO=mix(mix(base_color.rgb,asphalt,asphalt_weight),paving,paving_weight);
 ROUGHNESS=mix(1.0,0.88,asphalt_weight+paving_weight);
 METALLIC=0.0;
}
