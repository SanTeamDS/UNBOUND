uniform int surface_detail = 1;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

// Object-space cells with a soft border and a projected-size cutoff.
float fleck(vec3 p, float footprint) {
	vec3 h = fract(floor(p) * vec3(0.1031, 0.11369, 0.13787));
	h += dot(h, h.yzx + 19.19);
	vec3 d = fract(p) - 0.5;
	return (fract((h.x + h.y) * h.z) - 0.5) *
		(1.0 - smoothstep(0.015, 0.25, dot(d,d))) *
		(1.0 - smoothstep(0.12, 0.48, footprint));
}

// Interpolate adjacent samples in body space. Unlike isolated metal flakes,
// a dust film is continuous across cell borders and panel seams.
vec4 dust_slice(vec3 cell) {
	vec4 h = fract((dot(cell, vec3(1.0, 57.0, 113.0)) + vec4(0.0,1.0,57.0,58.0))*0.1031);
	h *= h + 33.33;
	return fract(h*(h+h));
}

float dust_variation(vec3 point, float pixel) {
	vec3 p = point * vec3(34.0,22.0,31.0);
	vec3 cell = floor(p);
	vec3 t = smoothstep(vec3(0.0),vec3(1.0),fract(p));
	vec4 xy = mix(dust_slice(cell), dust_slice(cell+vec3(0.0,0.0,1.0)), t.z);
	vec2 row = mix(xy.xz,xy.yw,t.x);
	return (mix(row.x,row.y,t.y)-0.5)*0.46*(1.0-smoothstep(0.004,0.015,pixel));
}

float scuffs(vec3 p, float pixel) {
	float across = dot(p, vec3(0.23, 0.91, -0.34));
	float along = dot(p, vec3(0.85, -0.12, 0.51));
	float phase = across * 73.0 + 0.12 * sin(along * 29.0);
	float line = 1.0 - smoothstep(0.01, 0.065, abs(fract(phase) - 0.5));
	return line * smoothstep(0.45, 0.96, sin(along * 71.0 + floor(phase) * 13.7))
		* (1.0 - smoothstep(0.00025, 0.0012, pixel));
}

// The Sport and Hatch panels have no UV tangent stream. Project the local
// longitudinal axis onto the surface and switch axes near its poles.
vec3 panel_tangent(vec3 normal) {
	vec3 axis = abs(normal.z) < 0.96 ? vec3(0.,0.,1.) : vec3(1.,0.,0.);
	return normalize(axis - normal*dot(axis,normal));
}
