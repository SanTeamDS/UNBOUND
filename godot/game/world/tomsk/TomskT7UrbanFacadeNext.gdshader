shader_type spatial;
render_mode cull_back;
varying vec3 world_pos;
varying vec3 world_normal;
varying vec2 facade_uv;
varying flat float facade_style;
varying flat float seed;
// Vertex palette is encoded by PIL hex RGB (sRGB). Godot Forward+/Mobile
// ALBEDO is linear. Expose a separate A/B switch; avoid decoding twice.
uniform bool palette_is_srgb = true;
void vertex(){
 world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 world_normal=normalize(MODEL_NORMAL_MATRIX*NORMAL);
 facade_uv=UV;facade_style=UV2.x;seed=UV2.y;
}
vec3 to_linear(vec3 srgb){
 vec3 v=clamp(srgb,vec3(0.),vec3(1.));
 return mix(v/12.92,pow((v+vec3(.055))/1.055,vec3(2.4)),step(vec3(.04045),v));
}
float box_mask(vec2 q,vec2 size,vec2 aa){
 vec2 edge=abs(q)-size;
 return (1.0-smoothstep(-aa.x,aa.x,edge.x))*(1.0-smoothstep(-aa.y,aa.y,edge.y));
}
float hash2(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
void fragment(){
 vec3 wall=COLOR.rgb;
 if(palette_is_srgb && !OUTPUT_IS_SRGB){wall=to_linear(wall);}
 float style=facade_style;
 float detail=hash2(floor(world_pos.xz*4.0)+floor(world_pos.y*4.0));
 vec3 base=wall*(.975+.05*detail);
 float rough=.94;
 bool roof=abs(style-7.0)<.4 || world_normal.y>.65;
 bool generic_low=abs(style-8.0)<.4;
 bool generic_mid=abs(style-9.0)<.4;
 bool generic_shell=abs(style-10.0)<.4;
 bool ordinary_windows=style>.5 && style<5.5 && abs(style-3.0)>.4;
 if(roof){
  vec2 tile=fract(facade_uv);
  vec2 aa=clamp(fwidth(facade_uv),vec2(.01),vec2(.2));
  float seamx=1.0-smoothstep(.02-aa.x,.025+aa.x,min(tile.x,1.0-tile.x));
  float seamy=1.0-smoothstep(.012-aa.y,.018+aa.y,min(tile.y,1.0-tile.y));
  // Flat or pitched surfaces use the same roof material; no survey of tile layout.
  base=wall*(.88+.09*detail-.035*max(seamx,seamy));rough=.87;
 }else if(world_normal.y<-.65){
  base=wall*.85;
 }else if(ordinary_windows || generic_low || generic_mid){
  vec2 q=fract(facade_uv)-vec2(.5,.53);
  vec2 aa=clamp(fwidth(facade_uv),vec2(.008),vec2(.15));
  float wide=generic_low?.19:(generic_mid?.25:(style>3.5?.34:(style>1.5?.24:.28)));
  float high=generic_low?.23:(generic_mid?.26:(style>3.5?.29:.25));
  float outer=box_mask(q,vec2(wide+.035,high+.035),aa);
  float glass=box_mask(q,vec2(wide-.015,high-.015),aa);
  float mullion=1.0-smoothstep(.012,.035,abs(q.x));
  float transom=style>3.5 && !generic_low && !generic_mid?1.0-smoothstep(.018,.04,abs(q.y-.10)):0.;
  float tint=hash2(floor(facade_uv)+vec2(seed*97.0,seed*43.0));
  vec3 frame=wall*.54+vec3(.035);
  vec3 pane=mix(vec3(.035,.055,.07),vec3(.10,.145,.18),tint);
  base=mix(base,wall*.52,outer);
  base=mix(base,pane,glass);
  base=mix(base,frame,max(mullion,transom)*glass*.85);
  float ledge=box_mask(q-vec2(0.,-.30),vec2(wide+.055,.017),aa);
  base=mix(base,wall*.72,ledge);
  float floorband=1.0-smoothstep(.012,.045,abs(fract(facade_uv.y)-.06));
  base=mix(base,wall*.81,floorband*(generic_low?.30:.55));rough=mix(.92,.56,glass*.8);
 }else if(generic_shell){
  // Windowless generic facade. Low-contrast panels are decoration, not a building-use claim.
  vec2 q=fract(facade_uv);
  vec2 aa=clamp(fwidth(facade_uv),vec2(.012),vec2(.2));
  float seamx=1.0-smoothstep(.012-aa.x,.025+aa.x,min(q.x,1.-q.x));
  float seamy=1.0-smoothstep(.01-aa.y,.025+aa.y,min(q.y,1.-q.y));
  base=wall*(.94+.08*detail-.045*max(seamx,seamy));
 }else if(style>2.5 && style<3.5){
  float seam=1.0-smoothstep(.012,.04,min(fract(world_pos.x*2.0+world_pos.z*2.0),1.0-fract(world_pos.x*2.0+world_pos.z*2.0)));
  base=wall*(.93+.06*detail-.045*seam);
 }else if(style>5.5 && style<6.5){
  float joint=1.0-smoothstep(.015,.04,abs(fract(world_pos.y/3.2)-.08));
  base=wall*(.93+.045*detail-.13*joint);
 }
 ALBEDO=base;ROUGHNESS=rough;METALLIC=0.0;
}

