shader_type spatial;
render_mode cull_back;
varying vec3 world_pos;
varying vec3 world_normal;
varying vec2 facade_uv;
varying flat float facade_style;
varying flat float seed;
void vertex(){
 world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 world_normal=normalize(MODEL_NORMAL_MATRIX*NORMAL);
 facade_uv=UV;facade_style=UV2.x;seed=UV2.y;
}
float box_mask(vec2 q,vec2 size,vec2 aa){
 vec2 edge=abs(q)-size;
 return (1.0-smoothstep(-aa.x,aa.x,edge.x))*(1.0-smoothstep(-aa.y,aa.y,edge.y));
}
float hash2(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
void fragment(){
 vec3 wall=COLOR.rgb;
 float style=facade_style;
 float detail=hash2(floor(world_pos.xz*4.0)+floor(world_pos.y*4.0));
 vec3 base=wall*(.975+.05*detail);
 float rough=.94;
 if(world_normal.y>.65){
  float seam=1.0-smoothstep(.02,.07,min(fract(facade_uv.x),fract(facade_uv.y)));
  base=wall*(.87+.10*detail-.055*seam);
 }else if(world_normal.y<-.65){
  base=wall*.85;
 }else if(style>.5 && style<5.5 && abs(style-3.0)>.4){
  vec2 q=fract(facade_uv)-vec2(.5,.53);
  vec2 aa=clamp(fwidth(facade_uv),vec2(.008),vec2(.15));
  float wide=style>3.5?.34:(style>1.5?.24:.28);
  float high=style>3.5?.29:.25;
  float outer=box_mask(q,vec2(wide+.035,high+.035),aa);
  float glass=box_mask(q,vec2(wide-.015,high-.015),aa);
  float mullion=1.0-smoothstep(.012,.035,abs(q.x));
  float transom=style>3.5?1.0-smoothstep(.018,.04,abs(q.y-.10)):0.;
  float tint=hash2(floor(facade_uv)+vec2(seed*97.0,seed*43.0));
  vec3 frame=wall*.52+vec3(.11);
  vec3 pane=mix(vec3(.10,.135,.16),vec3(.23,.30,.34),tint);
  base=mix(base,wall*.52,outer);
  base=mix(base,pane,glass);
  base=mix(base,frame,max(mullion,transom)*glass*.85);
  float ledge=box_mask(q-vec2(0.,-.30),vec2(wide+.055,.017),aa);
  base=mix(base,wall*.72,ledge);
  float floorband=1.0-smoothstep(.012,.045,abs(fract(facade_uv.y)-.06));
  base=mix(base,wall*.81,floorband*.55);rough=mix(.92,.56,glass*.8);
 }else if(style>2.5 && style<3.5){
  float seam=1.0-smoothstep(.012,.04,min(fract(world_pos.x*2.0+world_pos.z*2.0),1.0-fract(world_pos.x*2.0+world_pos.z*2.0)));
  base=wall*(.93+.06*detail-.045*seam);
 }else if(style>5.5 && style<6.5){
  float joint=1.0-smoothstep(.015,.04,abs(fract(world_pos.y/3.2)-.08));
  base=wall*(.93+.045*detail-.13*joint);
 }
 ALBEDO=base;ROUGHNESS=rough;METALLIC=0.0;
}
