#include "res://game/sky/cloud_plane.gdshaderinc"
global uniform float riverside_wind;
global uniform float riverside_gust;

// Integer cycles per wind period keep the wrap continuous. Evaluate at
// world positions so neighboring leaf cards and branches move together.
vec3 bend(vec3 p, float tip) {
	float along = dot(p.xz, WIND_XZ);
	float wave = sin(TAU * fract(riverside_wind * 178.0) - along * 0.57);
	float gust = sin(TAU * fract(riverside_wind * 73.0) - along * 0.27 + p.z * 0.09);
	float flex = smoothstep(1.7, 6.7, p.y) * (1.0 + 1.45 * riverside_gust);
	float drift = flex * (0.047 + 0.055 * wave + 0.043 * gust);
	float tip_motion = tip * flex * 0.024 * sin(TAU * fract(riverside_wind * 981.0) - along * 3.2 + p.y);
	p.xz += WIND_XZ * (drift + tip_motion);
	p.y += tip_motion - drift * drift * 0.10;
	return p;
}
