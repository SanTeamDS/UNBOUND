shader_type spatial;
render_mode cull_disabled;
uniform vec4 base_color : source_color = vec4(.7,.7,.7,1.);
uniform int road_group=0;
uniform sampler2D asphalt_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D paving_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D concrete_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 world_pos;
varying vec2 extra_mask;
void vertex(){world_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;extra_mask=UV2;}
void fragment(){
 vec4 weights=clamp(COLOR,vec4(0.),vec4(1.));
 vec2 extras=clamp(extra_mask,vec2(0.),vec2(1.));
 float sum=dot(weights,vec4(1.))+extras.x+extras.y;
 vec3 asphalt=texture(asphalt_tex,world_pos.xz/4.).rgb;
 vec3 gravel=texture(gravel_tex,world_pos.xz/2.).rgb;
 vec3 c=asphalt*weights.r
 +texture(paving_tex,world_pos.xz/2.4).rgb*weights.g
 +gravel*weights.b
 +texture(earth_tex,world_pos.xz/3.2).rgb*weights.a
 +texture(concrete_tex,world_pos.xz/2.4).rgb*extras.x
 +texture(grass_tex,world_pos.xz/2.2).rgb*extras.y;
 // Unknown surfaces receive neutral aggregate shading, deliberately NOT a material class.
 float aggregate=dot(asphalt,vec3(.2126,.7152,.0722));
 float grit=dot(gravel,vec3(.2126,.7152,.0722));
 vec3 unknown=road_group==0 ? vec3(.115,.118,.112)+(aggregate-.072)*.85 : vec3(.20,.195,.18)+(grit-.182)*.28;
 ALBEDO=(c+max(unknown,vec3(.025))*max(0.,1.-sum))/max(1.,sum);
 ROUGHNESS=mix(1.,.88,clamp(weights.r+weights.g,0.,1.));METALLIC=0.;
}

