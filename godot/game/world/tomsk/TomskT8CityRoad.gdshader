shader_type spatial;
render_mode cull_disabled;
#include "weather_film.gdshaderinc"
uniform bool use_source_mask=true;
uniform int road_group=0;
uniform sampler2D asphalt_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_arm : filter_linear_mipmap, repeat_enable;
uniform sampler2D paving_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D earth_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
varying vec3 world_pos;
varying vec2 extra_mask;
void vertex(){world_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;extra_mask=UV2;}

// Triangular stochastic sampling. Adjacent triangles share the same hashed
// vertices and barycentric weights; derivatives use unshifted metric UV.
// A tile is intentionally repeated in storage, never as a visible fixed grid.
vec2 city_hash(vec2 p){
 return fract(sin(vec2(dot(p,vec2(127.1,311.7)),dot(p,vec2(269.5,183.3))))*43758.5453);
}
vec3 city_sample(sampler2D tex,vec2 p,float meters,float cell,vec2 gdx,vec2 gdy){
 vec2 v=vec2(p.x-p.y*.577350269,p.y*1.154700538)/cell;
 vec2 i=floor(v);vec2 f=fract(v);
 vec2 a=i;vec2 b=i+vec2(1.,0.);vec2 c=i+vec2(0.,1.);
 vec3 weights=vec3(1.-f.x-f.y,f.x,f.y);
 if(f.x+f.y>1.){a=i+vec2(1.);weights=vec3(f.x+f.y-1.,1.-f.y,1.-f.x);}
 weights=weights*weights*(3.-2.*weights);weights/=max(.0001,dot(weights,vec3(1.)));
 vec2 uv=p/meters;
 return textureGrad(tex,uv+city_hash(a)*43.,gdx/meters,gdy/meters).rgb*weights.x
 +textureGrad(tex,uv+city_hash(b)*43.,gdx/meters,gdy/meters).rgb*weights.y
 +textureGrad(tex,uv+city_hash(c)*43.,gdx/meters,gdy/meters).rgb*weights.z;
}
vec3 city_sample_normal(sampler2D tex,vec2 p,float meters,float cell,vec2 gdx,vec2 gdy){
 vec2 v=vec2(p.x-p.y*.577350269,p.y*1.154700538)/cell;
 vec2 i=floor(v);vec2 f=fract(v);
 vec2 a=i;vec2 b=i+vec2(1.,0.);vec2 c=i+vec2(0.,1.);
 vec3 weights=vec3(1.-f.x-f.y,f.x,f.y);
 if(f.x+f.y>1.){a=i+vec2(1.);weights=vec3(f.x+f.y-1.,1.-f.y,1.-f.x);}
 weights=weights*weights*(3.-2.*weights);weights/=max(.0001,dot(weights,vec3(1.)));
 vec2 uv=p/meters;
 return textureGrad(tex,uv+city_hash(a)*43.,gdx/meters,gdy/meters).rgb*weights.x
 +textureGrad(tex,uv+city_hash(b)*43.,gdx/meters,gdy/meters).rgb*weights.y
 +textureGrad(tex,uv+city_hash(c)*43.,gdx/meters,gdy/meters).rgb*weights.z;
}
vec3 city_sample_arm(sampler2D tex,vec2 p,float meters,float cell,vec2 gdx,vec2 gdy){
 vec2 v=vec2(p.x-p.y*.577350269,p.y*1.154700538)/cell;
 vec2 i=floor(v);vec2 f=fract(v);
 vec2 a=i;vec2 b=i+vec2(1.,0.);vec2 c=i+vec2(0.,1.);
 vec3 weights=vec3(1.-f.x-f.y,f.x,f.y);
 if(f.x+f.y>1.){a=i+vec2(1.);weights=vec3(f.x+f.y-1.,1.-f.y,1.-f.x);}
 weights=weights*weights*(3.-2.*weights);weights/=max(.0001,dot(weights,vec3(1.)));
 vec2 uv=p/meters;
 return textureGrad(tex,uv+city_hash(a)*43.,gdx/meters,gdy/meters).rgb*weights.x
 +textureGrad(tex,uv+city_hash(b)*43.,gdx/meters,gdy/meters).rgb*weights.y
 +textureGrad(tex,uv+city_hash(c)*43.,gdx/meters,gdy/meters).rgb*weights.z;
}

void fragment(){
 vec2 p=world_pos.xz;vec2 dx=dFdx(p);vec2 dy=dFdy(p);
 float footprint=max(length(dx),length(dy));
 vec4 w=use_source_mask?clamp(COLOR,vec4(0.),vec4(1.)):vec4(0.);
 vec2 e=use_source_mask?clamp(extra_mask,vec2(0.),vec2(1.)):vec2(0.);
 float sum=dot(w,vec4(1.))+e.x+e.y;
 float unknown=max(0.,1.-sum);
 vec3 c=vec3(0.);
 float aw=w.r+(road_group==0?unknown:0.);
 float gw=w.b;
 if(aw>.0001){
  vec3 asphalt=city_sample(asphalt_tex,p,2.1,8.5,dx,dy);
  c+=asphalt*w.r;
  if(road_group==0){
   float grey=dot(asphalt,vec3(.2126,.7152,.0722));
   c+=mix(vec3(grey),asphalt,.35)*unknown;
  }
 }
 if(gw>.0001 || (road_group==1 && unknown>.0001)){
  vec3 gravel=city_sample(gravel_tex,p,2.0,7.3,dx,dy);
  c+=gravel*gw;
  if(road_group==1){
   float grit=dot(gravel,vec3(.2126,.7152,.0722));
   c+=max(vec3(.18,.176,.16)+(grit-.18)*.4,vec3(.04))*unknown;
  }
 }
 if(w.g>.0001)c+=city_sample(paving_tex,p,2.4,9.1,dx,dy)*w.g;
 if(w.a>.0001)c+=city_sample(earth_tex,p,3.2,10.3,dx,dy)*w.a;
 if(e.x>.0001)c+=city_sample(concrete_tex,p,2.4,8.7,dx,dy)*e.x;
 if(e.y>.0001)c+=city_sample(grass_tex,p,2.,8.,dx,dy)*e.y;
 float macro=texture(macro_noise,p/91.).r;
 float meso=texture(macro_noise,(p+vec2(13.7,49.1))/17.).g;
 ALBEDO=c/max(1.,sum)*(.88+.19*macro+.08*meso);
 ROUGHNESS=.91;METALLIC=0.;SPECULAR=.17;
 float fine=1.-smoothstep(.015,.19,footprint);
 if(aw>.05 && fine>.001){
  vec2 n=city_sample_normal(asphalt_normal,p,2.1,8.5,dx,dy).rg*2.-1.;
  n.y=-n.y;
  NORMAL=normalize(NORMAL+(mat3(VIEW_MATRIX)*vec3(n.x,0.,n.y))*.30*fine*clamp(aw,0.,1.));
  vec3 arm=city_sample_arm(asphalt_arm,p,2.1,8.5,dx,dy);
  AO=mix(1.,arm.r,fine*clamp(aw,0.,1.)*.45);
  ROUGHNESS=mix(.91,clamp(arm.g,.65,1.),fine*clamp(aw,0.,1.));
 }
 wet_ground(mat3(VIEW_MATRIX),p,aw+w.g+e.x,.66*meso+.34*macro,footprint,ALBEDO,ROUGHNESS,SPECULAR,NORMAL);
}

