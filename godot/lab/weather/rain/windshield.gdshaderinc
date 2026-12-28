// Coordinates in metres across and up the curved Sport windshield.
const float PARK = 0.145;
const float ARC = 1.56;
const float INNER = 0.074;
const float OUTER = 0.62;
// Cycle phase, swept cycles (capped at one), seconds parked, seconds per cycle.
uniform vec4 wipe;

vec2 blade_axis() {
	float angle = PARK + ARC * (0.5 - 0.5 * cos(TAU * wipe.x));
	return vec2(cos(angle), sin(angle));
}

vec2 pivot(float passenger) {
	return vec2(-0.50 + passenger * 0.578, -0.006);
}

vec3 windshield(vec2 p) {
	float bow = p.x * p.x;
	return vec3(p.x, 1.092 + p.y * (0.565 - 0.110 * p.y) - 0.028 * bow,
		-0.681 + p.y * (0.84 + 0.082 * p.y) + 0.23 * bow);
}
