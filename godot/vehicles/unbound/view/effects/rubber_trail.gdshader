shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform float clock;
uniform float lifetime;
uniform int capacity;
uniform int oldest = -1;
varying float strength;
varying vec2 tread;
varying flat vec3 pigment;
varying flat float loose;

void vertex() {
	// Adjacent quads use the exact same cross-section, including on banked roads.
	float t = UV.y;
	vec3 span = mix(MODEL_MATRIX[0].xyz, MODEL_MATRIX[1].xyz, t);
	vec3 motion = MODEL_MATRIX[2].xyz;
	vec3 world = MODEL_MATRIX[3].xyz + motion*t + span*(UV.x*2.0-1.0);
	VERTEX = (VIEW_MATRIX * vec4(world,1.0)).xyz;
	float surface = floor(INSTANCE_CUSTOM.w/32.0);
	loose = step(1.5,surface);
	pigment = surface < 0.5 ? vec3(0.019,0.017,0.016) : (surface < 1.5 ?
		vec3(0.035,0.064,0.084) : (surface < 2.5 ? vec3(0.095,0.050,0.025) : vec3(0.026,0.068,0.013)));
	float duration = surface == 1.0 ? 1.6 : mix(lifetime,5.0,loose);
	float age = clock - INSTANCE_CUSTOM.z;
	float fade = 1.0-smoothstep(duration*0.52,duration,age);
	// At continuous four-wheel lockup the ring can wrap before age alone fades it.
	if (oldest >= 0) {
		int slot = (INSTANCE_ID - oldest + capacity) % capacity;
		fade *= smoothstep(0.0,0.12,float(slot)/float(capacity));
	}
	strength = mix(INSTANCE_CUSTOM.x,INSTANCE_CUSTOM.y,t)*fade;
	tread = vec2(UV.x,mod(INSTANCE_CUSTOM.w,32.0)+t*length(motion));
	if (age >= duration) VERTEX = vec3(0.0,0.0,1.0);
}

float grain(vec2 cell) {
	vec3 p = fract(vec3(cell.xyx)*vec3(0.1031,0.1030,0.0973));
	p += dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}

void fragment() {
	float x = abs(tread.x-0.5);
	float aa = max(fwidth(tread.x),0.002);
	float rib = min(abs(x-0.108),abs(x-0.31));
	float groove = (1.0-smoothstep(0.012,0.029+aa,rib))*min(1.0,0.028/aa);
	float scratch = grain(floor(tread*vec2(57.0,3.0)));
	float grit = grain(floor(tread*vec2(21.0,46.0)));
	float detail = (0.20*(scratch-0.5)+0.29*(grit-0.5))*(1.0-smoothstep(0.015,0.13,aa));
	float shoulder = 1.0-smoothstep(0.37+loose*detail*0.42,0.50+aa,x);
	ALBEDO = pigment;
	ALPHA = strength*shoulder*clamp(0.89+detail*(1.0+loose)-mix(0.51,0.15,loose)*groove,0.0,1.0);
}
