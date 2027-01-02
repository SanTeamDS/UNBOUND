// x: physical surface film, y: precipitation, z: suspended moisture, w: FX level.
global uniform vec4 weather_surface;

// Visual film only. Do not invent deep basins or additional tyre contacts.
void wet_ground(mat3 view, vec2 metres, float hard, float grain, float footprint,
		inout vec3 colour, inout float rough, inout float spec, inout vec3 normal) {
	float wet = weather_surface.x;
	if (wet > 0.0) {
		float seal = clamp(hard,0.,1.);
		float sheen = wet*mix(.19,1.,seal);
		float pool = smoothstep(.54,.91,wet*.61+.48*grain)*sheen;
		colour *= 1.-wet*(.21+.19*seal)-pool*.09;
		rough = mix(mix(rough,.32,sheen),.10,pool);
		spec = mix(spec,.42,sheen);
		float rain = weather_surface.y;
		if (rain > .01 && weather_surface.w > 0. && footprint < .045 && seal > .3) {
			// Phase and centre are stable per cell. Fade before sub-pixel aliasing.
			vec2 uv = metres*1.72;
			vec3 seed = fract(floor(uv).xyx * vec3(.1031,.11369,.13787));
			seed += dot(seed,seed.yzx+19.19);
			seed = fract((seed.xxy+seed.yzz)*seed.zyx);
			float age = fract(TIME*1.91+seed.z);
			vec2 delta = fract(uv)-.5+(seed.xy-.5)*.24;
			float radius = length(delta);
			float ring = (radius-.31*age)*102.;
			float amplitude = (1.-smoothstep(.007,.045,footprint))*rain*sheen;
			float tilt = sin(ring)*(1.-smoothstep(0.,6.,abs(ring)))*(1.-age);
			normal = normalize(normal + view*vec3(delta.x,0.,delta.y)
					*tilt*(.044+.10*pool)*amplitude/max(.015,radius));
		}
	}
}
