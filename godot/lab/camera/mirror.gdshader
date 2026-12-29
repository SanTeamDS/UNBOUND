shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

uniform sampler2D reflection : source_color, filter_linear, repeat_disable;
uniform bool convex;
uniform float rain = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 uv = UV;
	float glint = 0.0;
	if (convex) {
		// Compress the periphery without sampling beyond the image.
		uv -= 0.035 * p * (1.0 - p * p);
		if (rain > 0.0) {
			vec2 grid = UV * vec2(16.0, 10.0);
			vec3 h = fract(floor(grid).xyx * vec3(0.1031, 0.1030, 0.0973));
			h += dot(h, h.yzx + 33.33);
			h = fract((h.xxy + h.yzz) * h.zyx);
			vec2 d = fract(grid) - 0.25 - 0.5 * h.xy;
			float bead = rain * smoothstep(0.52, 0.95, h.z) * (1.0 - smoothstep(0.055, 0.18, length(d)));
			uv += d * bead * 0.14;
			glint = bead * max(0.0, -d.y);
		}
	}
	vec3 tint = vec3(0.89, 0.94, 0.98) * (1.0 - 0.055 * dot(p, p));
	ALBEDO = texture(reflection, uv).rgb * tint + vec3(glint);
}
