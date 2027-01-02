shader_type canvas_item;
render_mode unshaded;

// Separate the atlas land, parks, river and baked overview roads into print inks.
void fragment() {
	vec3 src = texture(TEXTURE, UV).rgb;
	float river = smoothstep(0.018, 0.045, src.b - src.g);
	float park = smoothstep(0.03, 0.075, src.g - src.r) * (1.0 - river);
	float blocks = smoothstep(0.18, 0.37, src.r);
	vec3 stock = mix(vec3(1.0,0.934,0.849),vec3(0.81,0.744,0.657),blocks);
	stock = mix(stock,vec3(0.78,0.77,0.62),park);
	float hatch = step(0.77,fract((FRAGCOORD.x + FRAGCOORD.y) / 7.0));
	stock = mix(stock,vec3(0.48,0.55,0.55) - 0.055*hatch,river);
	stock = mix(stock,vec3(0.13,0.117,0.10),smoothstep(0.37,0.78,src.r));
	float grain = fract(52.982 * fract(dot(FRAGCOORD.xy,vec2(0.06711,0.00583))));
	COLOR = vec4(stock + (grain - 0.5)*0.043,1.0);
}
