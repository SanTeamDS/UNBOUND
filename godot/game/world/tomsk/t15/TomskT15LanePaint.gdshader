shader_type spatial;
render_mode cull_disabled;
#include "../weather_film.gdshaderinc"
varying vec3 world_pos;
uniform sampler2D macro_noise : filter_linear_mipmap,repeat_enable;
void vertex(){world_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
void fragment(){
 vec2 p=world_pos.xz;
 float f=max(length(dFdx(p)),length(dFdy(p)));
 float detail=1.-smoothstep(.009,.10,f);
 float flakes=texture(macro_noise,p/.43).b;
 float fade=texture(macro_noise,p/19.).g;
 // No alpha holes or aliasing. Worn light paint over the underlying roadway.
 ALBEDO=vec3(.65,.64,.59)*(.91+.15*fade-.17*detail*smoothstep(.13,.5,flakes));
 ROUGHNESS=.89;SPECULAR=.14;
 wet_ground(mat3(VIEW_MATRIX),p,1.,fade,f,ALBEDO,ROUGHNESS,SPECULAR,NORMAL);
}
