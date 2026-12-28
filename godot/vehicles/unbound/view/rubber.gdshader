shader_type spatial;
varying vec3 wheel;
void vertex() { wheel = VERTEX; }
void fragment() {
	// Sidewall moulding stays concentric on both sides of the axle.
	float r = length(wheel.yz);
	float pixel = max(fwidth(r),0.0001);
	float bead = min(abs(r-0.372),abs(r-0.402));
	float ring = (1.0-smoothstep(0.001,0.002+pixel,bead))*min(1.0,0.003/pixel);
	float tread = smoothstep(0.414,0.431,r);
	ALBEDO = vec3(0.012,0.013,0.015)*(0.86+0.65*ring+0.26*tread);
	SPECULAR = 0.29;
	ROUGHNESS = 0.59+0.19*tread-0.13*ring;
}
