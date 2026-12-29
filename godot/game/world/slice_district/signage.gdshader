shader_type spatial;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform bool lights_on;
varying flat vec2 tile;
varying flat float power;

void vertex() {
	float id = INSTANCE_CUSTOM.r;
	tile = vec2(mod(id, 2.0), floor(id * 0.5));
	// Traffic and district markers are painted, not illuminated shop signs.
	power = lights_on && id != 7.0 && id != 8.0 && id != 9.0 && id != 15.0
		? 0.65 + 0.25 * INSTANCE_CUSTOM.g : 0.0;
}

void fragment() {
	vec2 uv = tile + mix(vec2(0.004, 0.012), vec2(0.996, 0.988), UV);
	vec3 paint = texture(atlas, uv * vec2(0.5, 0.125)).rgb;
	ALBEDO = paint;
	ROUGHNESS = 0.66;
	float wash = 1.0 - 0.65 * UV.y;
	EMISSION = paint * vec3(1.0, 0.85, 0.66) * power * wash;
}
