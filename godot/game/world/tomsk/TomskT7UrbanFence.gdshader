shader_type spatial;
render_mode cull_disabled;
void fragment(){
 vec2 d=fwidth(UV);
 float bars=1.0-smoothstep(.04,.04+min(d.x*2.0,.12),abs(fract(UV.x/0.18)-.5));
 float rails=max(1.0-smoothstep(.025,.025+min(d.y*2.0,.08),abs(UV.y-.10)),1.0-smoothstep(.035,.035+min(d.y*2.0,.08),abs(UV.y-.9)));
 ALPHA=max(bars,rails);ALPHA_SCISSOR_THRESHOLD=.45;
 ALBEDO=vec3(.22,.24,.22);ROUGHNESS=.88;METALLIC=.15;
}
