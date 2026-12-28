shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, skip_vertex_transform;

uniform float clock;
uniform bool economy;
uniform bool tall;
uniform bool compact;
uniform sampler3D turbulence : repeat_enable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform mat4 world_to_car;
uniform vec3 car_flow;
uniform float yaw_rate;
uniform vec3 rear_light;
uniform vec3 sky_rgb = vec3(0.35,0.40,0.48);
uniform vec3 sun_rgb = vec3(1.7,1.6,1.5);
uniform vec3 sun_dir = vec3(0.0,1.0,0.0);

varying flat vec3 center;
varying flat vec3 road_up;
varying flat vec4 cloud; // radius, height over road, optical density, age
varying flat vec4 pigment; // tint and noise phase

void vertex() {
	bool dust = INSTANCE_CUSTOM.y > 1.5;
	bool grass = INSTANCE_CUSTOM.y > 2.5;
	float duration = grass ? 0.48 : (dust ? 0.78 : 0.96);
	float t = clamp((clock-INSTANCE_CUSTOM.x)/duration,0.0,1.0);
	float seed = INSTANCE_CUSTOM.w;
	float rise = grass ? 1.25*t*(1.0-t) : (dust ? 0.73 : 1.10)*t;
	road_up = MODEL_MATRIX[1].xyz;
	center = MODEL_MATRIX[3].xyz + MODEL_MATRIX[0].xyz*t*(2.0-t) + road_up*rise;
	float radius = (0.32 + 1.48*t)*seed + 0.42*length(MODEL_MATRIX[2].xyz);
	// Hot gas initially follows the tire before detaching into the wake.
	float entrained = min(t*12.0,0.68)*(1.0-smoothstep(0.06,0.35,t));
	center -= MODEL_MATRIX[2].xyz*entrained;
	if (grass) radius *= 0.55;

	// Displace clouds around the nearest flank or bumper in the moving body frame.
	vec3 local = (world_to_car*vec4(center,1.0)).xyz;
	vec2 half_size = tall ? vec2(1.08,2.18) : (compact ? vec2(0.88,1.81) : vec2(0.95,2.09));
	vec2 clearance = abs(local.xz)-half_size;
	vec2 outward = sign(local.xz)*smoothstep(vec2(-0.15),vec2(0.15),clearance-clearance.yx);
	float speed = length(car_flow.xz);
	float wake = smoothstep(0.0,17.0,speed);
	float reach = 1.0-smoothstep(0.0,1.35,max(clearance.x,clearance.y));
	vec2 flow = car_flow.xz + yaw_rate*vec2(local.z,-local.x);
	float pressure = clamp(dot(flow,outward)*0.036,0.0,0.68);
	float coupled = smoothstep(0.018,0.22,t);
	vec2 push = outward*reach*coupled*(min(0.28,max(0.0,-max(clearance.x,clearance.y)))+pressure*0.44);
	// A counter-rotating pair rolls up behind the rear wheels.
	float roll = t*(7.0+abs(yaw_rate))+seed*4.0;
	float swirl = wake*smoothstep(0.0,0.25,t)*(dust ? 0.12 : 0.34);
	push.x += sign(local.x)*swirl*sin(roll);
	push += flow*reach*t*0.095;
	vec3 offset = vec3(push.x,swirl*(1.0-cos(roll))*0.55,push.y)*mat3(world_to_car);
	center += offset;
	float fade = smoothstep(0.0,0.009,t)*(1.0-smoothstep(0.19,1.0,t));
	float range = distance(center,INV_VIEW_MATRIX[3].xyz);
	fade *= smoothstep(0.18,1.1,range)*(1.0-smoothstep(24.0,45.0,range));
	cloud = vec4(radius,0.052+rise+dot(offset,road_up),INSTANCE_CUSTOM.z*fade*(dust ? 1.1 : 1.92),t);
	pigment = vec4(grass ? vec3(0.38,0.31,0.08) : (dust ? vec3(0.65,0.36,0.16) : vec3(0.49,0.53,0.58)),seed*7.0);

	// Conservative view-space projection of a sphere. The quad only bounds rays.
	vec3 eye = (VIEW_MATRIX*vec4(center,1.0)).xyz;
	vec2 edge = eye.xy + (UV*2.0-1.0)*radius;
	vec2 depth = max(vec2(0.01),-eye.z-sign(edge*(UV-0.5))*radius);
	VERTEX = vec3(clamp(edge/depth,vec2(-4.0),vec2(4.0)),-1.0);
	if (t >= 1.0 || eye.z > radius || cloud.z <= 0.001) VERTEX = vec3(0.0,0.0,1.0);
}

// Opaque panels and wheel arches are clipped by scene_depth. Only exclude
// the passenger space behind transparent windows, tapering towards the roof.
float outside_body(vec3 p) {
	vec3 seat = tall ? vec3(0.0,1.69,0.49) : (compact ? vec3(0.0,1.11,0.36) : vec3(0.0,0.95,0.35));
	vec3 extent = tall ? vec3(0.95,0.75,1.49) : (compact ? vec3(0.71,0.49,1.08) : vec3(0.72,0.46,0.99));
	vec3 d = abs(p-seat)-extent;
	d.xz += smoothstep(0.0,extent.y,p.y-seat.y)*vec2(0.12,0.23);
	return smoothstep(-0.09,0.01,max(max(d.x,d.z),d.y));
}

void fragment() {
	vec3 ray = mat3(INV_VIEW_MATRIX)*normalize(VERTEX);
	vec3 rel = center-INV_VIEW_MATRIX[3].xyz;
	float mid = dot(rel,ray);
	vec3 closest = ray*mid-rel;
	float rr = cloud.x*cloud.x-dot(closest,closest);
	if (rr <= 0.0) discard;
	float chord = sqrt(rr);
	float depth = textureLod(scene_depth,SCREEN_UV,0.0).r;
	vec4 scene = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.0-1.0,mix(CLIP_SPACE_FAR,1.0,depth),1.0);
	float stop = min(mid+chord,length(scene.xyz)/max(scene.w,0.00001));
	float start = max(0.12,mid-chord);
	if (stop <= start) discard;

	vec3 origin = (world_to_car*vec4(center,1.0)).xyz;
	vec3 local_ray = mat3(world_to_car)*ray;
	vec3 local_start = origin+mat3(world_to_car)*closest;
	int count = economy ? 3 : 8;
	float ds = (stop-start)/float(count);
	float total = 0.0;
	vec3 light = vec3(0.0);
	float phase = pow(max(0.0,-dot(ray,sun_dir)),4.0);
	for (int i=0; i<count; i++) {
		float along = start+(float(i)+0.5)*ds-mid;
		vec3 delta = closest+ray*along;
		vec3 pos = local_start+local_ray*along;
		float y = cloud.y+dot(delta,road_up);
		float mask = outside_body(pos)*smoothstep(0.0,0.056,y);
		vec3 p = delta/cloud.x;
		vec3 uvw = p*0.30+vec3(pigment.a,cloud.w*0.34,pigment.a*0.57);
		float n = textureLod(turbulence,uvw,0.0).r;
		if (!economy) n = 0.73*n+0.27*textureLod(turbulence,uvw*2.85+vec3(0.0,0.0,cloud.w*0.52),0.0).r;
		float density = mask*smoothstep(0.0,0.52,1.0-dot(p,p))*smoothstep(0.24,0.78,n);
		float sun = clamp(0.52+0.40*dot(p,sun_dir)-0.25*n,0.08,1.0);
		vec3 lamp = vec3(abs(pos.x)-0.59,pos.y-0.88,pos.z-2.08);
		if (tall) lamp = vec3(abs(pos.x)-0.88,pos.y-1.51,pos.z-2.16);
		vec3 glow = rear_light*0.39/(0.32+dot(lamp,lamp));
		light += density*(sky_rgb*0.70+sun_rgb*sun*(0.43+phase*0.42)+glow);
		total += density;
	}
	ALBEDO = pigment.rgb*light/max(0.0001,total);
	ALPHA = 1.0-exp(-cloud.z*total*ds/cloud.x);
}
