shader_type spatial;
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color;
uniform float water;
uniform bool relief_enabled = true;
varying vec3 local;
varying vec3 half_size;
varying vec3 world_pos;
varying flat vec3 axis;

void vertex() {
	half_size = 0.5*vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	local = VERTEX * (2.0*half_size);
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	axis = abs(NORMAL);
	// The course is axis aligned. Keep the concrete grain at one physical scale.
	TANGENT = axis.x > 0.5 ? vec3(0.,0.,1.) : vec3(1.,0.,0.);
	BINORMAL = axis.y > 0.5 ? vec3(0.,0.,1.) : vec3(0.,-1.,0.);
	UV = vec2(dot(world_pos,TANGENT),dot(world_pos,BINORMAL))*0.58;
}
void fragment() {
	vec3 stone_color = texture(stone,UV).rgb;
	float rough = texture(finish,UV).r;
	vec3 margin = half_size-abs(local);
	float edge = mix(margin.x,margin.z,axis.x);
	float upright = 1.0-axis.y;
	float chip = upright*(1.0-smoothstep(0.0,0.012+0.036*rough,edge));
	float y = max(0.0,world_pos.y);
	float grime = upright*(1.0-smoothstep(0.0,0.19+0.42*rough,y));
	float base = upright*exp(-y*5.0);
	vec3 paint = mix(tint,vec3(0.54,0.55,0.50),chip*0.42);
	ALBEDO = stone_color*paint*mix(vec3(1.0),vec3(0.63,0.56,0.46),grime);
	ALBEDO *= (1.0-0.31*base)*(1.0-water*(0.14+0.18*grime));
	AO = 1.0-0.58*base;
	ROUGHNESS = rough*mix(0.92,0.61,water);
	if (relief_enabled) {
		NORMAL_MAP = texture(relief,UV).rgb;
		NORMAL_MAP_DEPTH = 0.57;
	}
}
