const vec2 WIND_XZ = vec2(0.94, 0.34);
// Intersect a view ray with a horizontal cloud plane, translate it in
// world XZ, then reproject into the HDR hemisphere. Multiplying through
// by ray.y avoids a division at the horizon.
vec2 cloud_uv(vec3 ray, float travel) {
	vec2 xz = ray.xz - WIND_XZ * (travel * max(ray.y, 0.0));
	float u = 0.7255 + atan(xz.x, xz.y + 1e-7) / TAU;
	float cosine = clamp(ray.y * inversesqrt(dot(xz,xz) + ray.y*ray.y), 0.0, 1.0);
	// sin(2*acos(c)) = 2*c*sqrt(1-c*c). No extra trig for either wind phase.
	float elevation = acos(cosine);
	float latitude = elevation * (2.0 / PI) - 0.11 * cosine * sqrt(max(0.0,1.0-cosine*cosine));
	return vec2(u, clamp(latitude, 0.002, 0.998));
}
