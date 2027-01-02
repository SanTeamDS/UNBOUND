uniform vec3 velocity;
uniform float strength;
uniform float clock;
uniform vec4 drift = vec4(0.0);
uniform vec2 descent = vec2(0.0,14.0);
uniform sampler2D roofs : hint_default_black, filter_linear, repeat_disable;

void vertex(){
	vec3 seed = INSTANCE_CUSTOM.xyz;
	float variation = 0.8+0.4*INSTANCE_CUSTOM.w;
	vec3 wind = vec3(2.6,-14.0,1.1) * variation;
	vec3 travel = wind*clock;
	if (drift.z > 0.0) {
		wind.xz = drift.zw*variation;
		travel.xz = drift.xy*variation;
		wind.y = -descent.y*variation;
		travel.y = -descent.x*variation;
	}
	float near_layer = step(0.52,INSTANCE_CUSTOM.w);
	vec3 box = mix(vec3(22.0,12.0,22.0),vec3(12.0,7.0,12.0),near_layer);
	vec3 offset = mod(seed * box + travel - CAMERA_POSITION_WORLD,box)-box*0.5;
	vec3 pos = mat3(VIEW_MATRIX)*offset;
	float d = length(offset);
	float radius = box.x*0.5;
	MODELVIEW_MATRIX = mat4(1.0);
	// Both smoothstep limits are per streak. Collapse only fully transparent
	// quads before projecting the motion or sampling the roof map.
	if (-pos.z <= 1.1 || d >= radius) {
		VERTEX = pos;
		COLOR.a = 0.0;
	} else {
		vec3 motion = mat3(VIEW_MATRIX)*(wind-velocity);
		vec2 axis = motion.xy + motion.z*pos.xy/max(1.0,-pos.z);
		vec2 side = normalize(vec2(axis.y,-axis.x)+vec2(0.00001));
		float width = max(0.0035,d*0.00135)*mix(.72,1.0,smoothstep(6.0,14.0,descent.y));
		float exposure = (0.005+0.006*seed.y)*(1.0-0.42*near_layer);
		exposure = min(exposure,0.049*d/max(1.0,length(axis)));
		VERTEX = pos + vec3(side*VERTEX.x*width + axis*VERTEX.y*exposure,0.0);
		vec3 world = CAMERA_POSITION_WORLD + offset;
		float cover = textureLod(roofs, world.xz/vec2(96.,64.)+0.5, 0.0).r * 4.0;
		COLOR.a = (cover > 0.0 ? smoothstep(cover,cover+0.12,world.y) : 1.0)*strength*smoothstep(1.1,2.4,-pos.z)*(1.0-smoothstep(radius*0.7,radius,d))*(0.6+seed.x);
	}
}
