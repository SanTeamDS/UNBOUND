shader_type fog;
uniform float moisture;
uniform float ground;
global uniform float riverside_wind;

void fog() {
	// Street spray is densest at bumper height. Taper at the district
	// boundary and above the lamps, keeping the skyline clear.
	vec2 edge = abs(UVW.xz * 2.0 - 1.0);
	float boundary = 1.0 - smoothstep(0.78, 1.0, max(edge.x, edge.y));
	// World-locked lobes pass through each other. Integer phase counts keep
	// the field continuous when the shared cloud clock wraps around.
	vec2 p = WORLD_POSITION.xz;
	float t = riverside_wind * TAU;
	float mass = sin(dot(p,vec2(.24,.09))-19.0*t);
	float eddy = sin(dot(p,vec2(.13,-.29))-6.0*t+mass);
	float pockets = smoothstep(-1.35,1.35,mass+.65*eddy);
	float height = max(WORLD_POSITION.y - ground - .25 - .85*pockets,0.0);
	float layer = exp(-.52 * height) * (1.0 - smoothstep(4.0,8.0,height));
	DENSITY = moisture * boundary * layer * (.36+1.21*pockets);
	ALBEDO = vec3(0.81, 0.88, 0.98);
}
