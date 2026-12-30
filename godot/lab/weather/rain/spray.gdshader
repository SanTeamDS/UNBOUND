shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform float clock;
uniform bool plume;
uniform float strength;
varying flat vec2 seed;
void vertex(){
	seed = fract(float(INSTANCE_ID)*vec2(0.618034,0.414214))*37.0;
	float t = clamp((clock-INSTANCE_CUSTOM.x)*2.6,0.0,1.0);
	float age = clamp((clock-INSTANCE_CUSTOM.x)/0.76,0.0,1.0);
	float trail = plume ? INSTANCE_CUSTOM.z * smoothstep(0.12,0.65,age) : 0.0;
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	center += mat3(MODELVIEW_MATRIX) * vec3(0.0, t*(1.55-t), t);
	float size = mix(0.21,1.42,t)*INSTANCE_CUSTOM.y;
	center += mat3(MODELVIEW_MATRIX) * vec3(0.,0.17*trail,1.45*trail);
	if (plume) {
		size = min(size,1.30)*(1.0+trail*0.42);
	}
	VERTEX = center + vec3(VERTEX.xy*size*vec2(1.3,1.0),0.0);
	MODELVIEW_MATRIX = mat4(1.0);
	float opacity = (1.0-t)*(1.0-t);
	if (plume) {
		float haze = trail * (1.0-age) * (0.14+0.06*INSTANCE_CUSTOM.w);
		float fade = smoothstep(0.65,2.4,-center.z);
		opacity = (opacity * 0.70 + haze) * fade;
	}
	COLOR.a = strength*opacity*INSTANCE_CUSTOM.y;
	COLOR.b = plume ? smoothstep(0.12,0.44,age) : 0.0;
}
void fragment(){
	vec2 p = UV*2.0-1.0;
	float mist = max(0.0,1.0-dot(p,p));
	// Interpolate independent samples in particle space. Fade subpixel
	// detail to its mean instead of snapping to a grid as the quad grows.
	vec2 q = UV*24.0+seed;
	vec2 w = smoothstep(vec2(0.0),vec2(1.0),fract(q));
	vec4 h = dot(floor(q),vec2(127.1,311.7))+vec4(0.,127.1,311.7,438.8);
	h = fract(h*0.1031);
	h *= h+33.33;
	h = fract(h*(h+h));
	vec2 row = mix(h.xz,h.yw,w.x);
	float grain = mix(row.x,row.y,w.y)-0.5;
	float detail = 1.0-smoothstep(0.35,1.0,max(fwidth(q).x,fwidth(q).y));
	ALBEDO = vec3(0.55,0.65,0.72);
	ALPHA = COLOR.a*mist*mist*mix(1.0+grain*detail*0.72,0.84,COLOR.b);
}
