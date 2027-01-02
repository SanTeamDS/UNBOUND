shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D roofs : hint_default_black, filter_linear, repeat_disable;
uniform float clock;
uniform float strength;
global uniform vec4 weather_flash;
varying float age;
varying float visibility;

void vertex() {
	vec3 start = MODEL_MATRIX[3].xyz;
	float roof = textureLod(roofs,start.xz/vec2(96.,64.)+.5,0.).r*4.;
	// A ballistic arc with random takeoff speed and a fixed downward acceleration.
	float speed = .61+.49*INSTANCE_CUSTOM.y;
	age = clamp((clock-INSTANCE_CUSTOM.x)*4.905/speed,0.,1.);
	float height = .204*speed*speed*age*(1.-age);
	float width = mix(.053,.121,INSTANCE_CUSTOM.z)*(.12+age);
	visibility = (1.-age)*strength*step(roof,start.y+.08);
	MODELVIEW_MATRIX = mat4(1.);
	MODELVIEW_MATRIX[3] = VIEW_MATRIX*vec4(start+vec3(0.,height+.009,0.),1.);
	vec2 p = vec2(VERTEX.x*width,VERTEX.y*(.018+height*.78));
	VERTEX = vec3(p*step(.001,visibility),0.);
}

void fragment() {
	vec2 p = UV*2.-1.;
	vec2 rim = vec2((abs(p.x)-.68)*3.9,p.y*1.3);
	vec2 bead = vec2((p.x+.12)*6.,(p.y+.42)*2.1);
	float mask = 1.-smoothstep(.08,1.,min(dot(rim,rim),dot(bead,bead)));
	ALBEDO = vec3(.73,.84,1.)*(1.+weather_flash.w);
	ALPHA = mask*visibility;
}
