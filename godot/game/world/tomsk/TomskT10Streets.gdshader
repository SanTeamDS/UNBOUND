shader_type spatial;
render_mode cull_back;
#include "weather_film.gdshaderinc"
uniform vec4 tint:source_color=vec4(0.55,0.54,0.50,1.0);
uniform int finish=0;
varying vec2 world_xz;
void vertex(){world_xz=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz;}
float hash21(vec2 a){vec3 p=fract(vec3(a.xyx)*0.1031);p+=dot(p,p.yzx+33.33);return fract((p.x+p.y)*p.z);}
float noise2(vec2 a){vec2 i=floor(a),t=fract(a);t=t*t*(3.0-2.0*t);
return mix(mix(hash21(i),hash21(i+vec2(1.,0.)),t.x),mix(hash21(i+vec2(0.,1.)),hash21(i+1.),t.x),t.y);}
void fragment(){
 vec2 p=world_xz;float px=max(length(dFdx(p)),length(dFdy(p)));
 float subtle=(noise2(p*0.68)-.5)*.10+(noise2(p*12.3)-.5)*.09*(1.0-smoothstep(.03,.14,px));
 // Simple fine aggregate. No speculative bright paving grid across streets.
 float aggregate=(noise2(p*(finish==0?37.:72.))-.5)*(1.0-smoothstep(.007,.03,px))*(finish==0?.23:.12);
 ALBEDO=tint.rgb*(1.+subtle+aggregate);ROUGHNESS=.96;
 SPECULAR=0.;
 wet_ground(mat3(VIEW_MATRIX),p,.79,.5+subtle*4.,px,ALBEDO,ROUGHNESS,SPECULAR,NORMAL);
}

