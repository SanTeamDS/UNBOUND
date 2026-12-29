shader_type spatial;
render_mode unshaded, shadows_disabled;
global uniform vec4 riverside_sun;
uniform sampler2D windows : repeat_enable, filter_linear_mipmap;
uniform vec3 cycle; // twilight, moon, rain
uniform bool lamps;
varying flat vec3 wall;
varying flat vec3 glass;
varying flat float windowed;
varying flat float lit;

void vertex() {
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	vec3 n = normalize(mat3(MODEL_MATRIX)*NORMAL);
	float style = INSTANCE_CUSTOM.a;
	float dusk = cycle.x;
	float night = cycle.y;
	float rain = cycle.z;
	float warmth = dusk*(1.0-rain);
	float plane = 0.73+0.27*abs(n.z);
	float direct = max(0.0,dot(n,riverside_sun.xyz))*(1.0-rain);
	vec3 sky = mix(vec3(0.42,0.52,0.68),vec3(0.37,0.21,0.24),warmth);
	vec3 key = mix(vec3(0.82,0.76,0.66),vec3(1.0,0.39,0.14),warmth);
	wall = INSTANCE_CUSTOM.rgb*(plane*sky+key*direct)*(1.0-0.42*rain);
	wall = mix(wall,INSTANCE_CUSTOM.rgb*vec3(0.026,0.043,0.079),night);
	glass = mix(vec3(0.054,0.112,0.172),vec3(0.144,0.064,0.067),warmth);
	glass *= (0.50+direct*0.70)*(1.0-0.94*night)*(1.0-0.5*rain);
	windowed = (style>0.5 && style<2.5 && abs(n.y)<0.1) ? 1.0 : 0.0;
	lit = lamps ? clamp(0.27*dusk+night,0.0,1.0) : 0.0;
	if (style>2.5) wall += vec3(1.5,0.06,0.015)*lit;
	float width = mix(size.x,size.z,abs(NORMAL.x));
	vec2 cells = max(vec2(1.0),round(vec2(width/(style>1.5 ? 1.65 : 2.45),size.y/3.05)));
	// BoxMesh uses a 3 by 2 sheet. Project in facade metres so every side starts on a full floor.
	vec2 local = vec2(mix(VERTEX.x,VERTEX.z,abs(NORMAL.x)),-VERTEX.y)+0.5;
	UV = (local*cells+floor(MODEL_MATRIX[3].xz))/vec2(32.0,16.0);
}

void fragment() {
	vec3 pane = texture(windows,UV).rgb * windowed;
	vec3 light = pane.g*vec3(1.04,0.59,0.24)+pane.b*vec3(0.47,0.72,0.88);
	ALBEDO = mix(wall,glass,pane.r) + lit*light*0.76;
}
