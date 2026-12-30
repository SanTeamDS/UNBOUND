shader_type canvas_item;
render_mode unshaded;

uniform vec2 canvas;
uniform float margin;
uniform float reveal = 0.0;
varying float poster_scale;

void vertex() {
	// Slow camera push on the printed artwork only. Keep the title and UI still.
	poster_scale = 1.0 - 0.013 * (1.0 - cos(TIME * 0.72));
}

void fragment() {
	vec2 p = UV * canvas;
	vec2 source = vec2(1586.0, 992.0);
	// Tile the unprinted paper between the masthead and the sample lettering.
	vec2 paper = vec2(12., 218.) + abs(fract(p / vec2(790., 96.)) * 2. - 1.) * vec2(395., 48.);
	vec3 base = texture(TEXTURE, paper / source).rgb;
	float s = canvas.y / 791.;
	vec2 q = vec2(1585. - (canvas.x - p.x) / s, p.y / s);
	q = mix(vec2(1150., 335.), q, poster_scale);
	vec3 poster = texture(TEXTURE, clamp(q / source, vec2(0.), vec2(1.))).rgb;
	float cut = max(margin + 75. - p.y * 0.18, margin - 5.);
	float mask = smoothstep(cut - 56., cut + 62., p.x);
	// Exclude the original title and sample buttons, preserving the top brush strokes.
	float left = q.y < 214. && q.y > 55. ? 865. : 478.;
	mask *= smoothstep(left, left + 14., q.x);
	mask *= smoothstep(0., 0.17, reveal - (1. - UV.x) * 0.8);
	COLOR = vec4(mix(base, poster, mask), 1.);
}
