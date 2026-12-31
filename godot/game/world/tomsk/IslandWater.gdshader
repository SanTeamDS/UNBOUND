shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_burley;
uniform bool ocean=true;
uniform bool night=false;
uniform float rain=0.0;
uniform sampler2D shore_distance : filter_linear, repeat_disable;
uniform sampler2D wave_noise : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 world_xz;

void vertex() {
	world_xz=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz;
}

void fragment() {
	vec2 xz=world_xz;
	// Distance to the fictional shore is an optical palette cue, NOT bathymetry.
	vec2 uv=(xz+vec2(12000.0))/24000.0;
	float distance01=1.0;
	if (ocean && all(greaterThanEqual(uv,vec2(0.0))) && all(lessThanEqual(uv,vec2(1.0)))) {
		distance01=texture(shore_distance,uv).r;
	}
	vec3 deep=vec3(0.014,0.052,0.074);
	vec3 shallow=vec3(0.045,0.110,0.105);
	vec3 river=vec3(0.025,0.083,0.092);
	vec3 pigment=ocean?mix(shallow,deep,smoothstep(0.0,0.80,distance01)):river;
	// Analytic world-metre ripples, averaged out at distance. No geometry waves or
	// collision changes. A lightweight opaque path also works in Mobile Vulkan.
	float footprint=max(length(dFdx(xz)),length(dFdy(xz)));
	float f1=(1.0-smoothstep(0.10,0.65,footprint));
	float f2=(1.0-smoothstep(0.55,2.4,footprint));
	float t=TIME;
	// Slow spatial phase modulation breaks repeating parallel sine stripes.
	// Noise is a project-owned seamless texture, all scales are world metres.
	vec2 broad=texture(wave_noise,(xz+vec2(t*0.18,-t*0.09))/46.0).rg-0.5;
	vec2 detail=texture(wave_noise,(xz+vec2(-t*0.12,t*0.26))/12.0).gb-0.5;
	float a=dot(xz,vec2(0.63,0.78))*2.35+t*1.72+broad.x*5.2+detail.y*1.8;
	float b=dot(xz,vec2(-0.88,0.47))*4.8-t*2.7+broad.y*4.8+detail.x*2.7;
	float c=dot(xz,vec2(0.93,0.35))*0.74+t*0.83+broad.y*6.8+detail.x*1.1;
	float d=dot(xz,vec2(-0.30,0.95))*1.13-t*0.65+broad.x*6.5+detail.y*2.0;
	vec2 tilt=(vec2(0.63,0.78)*cos(a)*0.051+vec2(-0.88,0.47)*cos(b)*0.029)*f1;
	tilt+=(vec2(0.93,0.35)*cos(c)*0.069+vec2(-0.30,0.95)*cos(d)*0.044)*f2;
	tilt*=1.0+rain*0.8;
	NORMAL=normalize(NORMAL + (mat3(VIEW_MATRIX)*vec3(tilt.x,0.0,tilt.y)));
	float fresnel=pow(1.0-clamp(dot(normalize(NORMAL),normalize(VIEW)),0.0,1.0),3.7);
	vec3 sky_tint=night?vec3(0.012,0.022,0.041):vec3(0.15,0.25,0.34);
	vec3 color=mix(pigment,sky_tint,fresnel*0.42);
	float texture_wave=(sin(a)*sin(b)*f1+sin(c)*sin(d)*f2)*0.005;
	ALBEDO=max(vec3(0.004),color+texture_wave);
	ROUGHNESS=mix(0.21,0.31,rain);
	SPECULAR=0.44;
	METALLIC=0.0;
}

