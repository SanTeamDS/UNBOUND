uniform sampler2D street_map : filter_linear, repeat_disable;
uniform vec2 street_scale;

vec3 street_light(vec2 pos) {
	return texture(street_map, pos * street_scale + 0.5).rgb;
}
