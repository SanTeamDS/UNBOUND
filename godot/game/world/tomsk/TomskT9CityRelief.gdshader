shader_type spatial;
render_mode cull_back, diffuse_burley;
global uniform vec4 weather_surface;
uniform sampler2D elevation : filter_nearest, repeat_disable;
uniform sampler2D ground_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool baked = false;
uniform bool qa_hypsometry = false;
uniform bool physical_normals = false;
uniform bool shore_damp = false;
uniform bool bank_damp = false;
uniform float coast_level = 5.0;
uniform float datum = 60.0;
uniform sampler2D city_landcover : filter_linear, repeat_disable;
uniform sampler2D city_t9_green : filter_linear, repeat_disable;
uniform sampler2D city_t9_verge : filter_linear, repeat_disable;
uniform sampler2D city_surface_mask : filter_linear, repeat_disable;
uniform sampler2D city_surface_hard : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_surface_loose : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_grass_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_grass_arm : filter_linear_mipmap, repeat_enable;
uniform sampler2D city_sparse : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_sparse_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_sparse_arm : filter_linear_mipmap, repeat_enable;
varying float altitude;
varying vec2 world_xz;
varying vec2 grade;

const vec2 EXTENT = vec2(19827.137455,21293.931121);
const vec2 LAST = vec2(1280.0,1376.0);
const vec2 LAST_TILE = vec2(39.0,42.0);
const float SIDE = 32.0;

float h(vec2 grid) {
	// Exact float32 texels, with explicit interpolation for clipped vertices.
	// Does not require linear filtering of R32F on an Android Vulkan GPU.
	vec2 q=clamp(grid,vec2(0),LAST);
	if (!baked) { return texelFetch(elevation,ivec2(round(q)),0).r; }
	ivec2 a=ivec2(floor(q));
	ivec2 b=min(a+ivec2(1),ivec2(LAST));
	vec2 f=fract(q);
	float lower=mix(texelFetch(elevation,a,0).r,texelFetch(elevation,ivec2(b.x,a.y),0).r,f.x);
	float upper=mix(texelFetch(elevation,ivec2(a.x,b.y),0).r,texelFetch(elevation,b,0).r,f.x);
	return mix(lower,upper,f.y);
}
vec2 metric_node(vec2 grid) {
	vec2 g=clamp(grid,vec2(0),LAST);
	vec2 t=min(floor(g/SIDE),LAST_TILE);
	vec2 span=min(vec2(500.0),EXTENT-t*500.0);
	return t*500.0+(g-t*SIDE)*span/SIDE;
}
void vertex() {
	if (physical_normals) {
		altitude=VERTEX.y+datum;
		world_xz=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz;
		grade=-NORMAL.xz/max(0.05,NORMAL.y);
	} else {
		vec2 tile = round(INSTANCE_CUSTOM.xy * 255.0);
		vec2 uv = UV;
		if (baked) {
			tile=clamp(floor((VERTEX.xz+EXTENT*0.5)/500.0),vec2(0),LAST_TILE);
		}
		vec2 span=min(vec2(500.0),EXTENT-tile*500.0);
		if (baked) { uv=clamp((VERTEX.xz+EXTENT*0.5-tile*500.0)/span,vec2(0),vec2(1)); }
		vec2 node=tile*SIDE+uv*SIDE;
		if (baked) { altitude=VERTEX.y+datum; }
		else {
			altitude=h(node);
			VERTEX.xz=uv*span;
			VERTEX.y=altitude-datum;
		}
		world_xz=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz;
		// Physical neighbor distances (including the partial last sector). Fractional
		// clipped vertices and shared full/far sector edges use one continuous field.
		float dx=max(0.001,(metric_node(node+vec2(1,0))-metric_node(node-vec2(1,0))).x);
		float dz=max(0.001,(metric_node(node+vec2(0,1))-metric_node(node-vec2(0,1))).y);
		grade=vec2((h(node+vec2(1,0))-h(node-vec2(1,0)))/dx,
		           (h(node+vec2(0,1))-h(node-vec2(0,1)))/dz);
		NORMAL=normalize(vec3(-grade.x,1.0,-grade.y));
	}
}


// Triangular stochastic sampling. Adjacent triangles share the same hashed
// vertices and barycentric weights; derivatives use unshifted metric UV.
// A tile is intentionally repeated in storage, never as a visible fixed grid.
vec2 city_hash(vec2 p){
 return fract(sin(vec2(dot(p,vec2(127.1,311.7)),dot(p,vec2(269.5,183.3))))*43758.5453);
}
vec3 city_sample(sampler2D tex,vec2 p,float meters,float cell,vec2 gdx,vec2 gdy){
 vec2 v=vec2(p.x-p.y*.577350269,p.y*1.154700538)/cell;
 vec2 i=floor(v);vec2 f=fract(v);
 vec2 a=i;vec2 b=i+vec2(1.,0.);vec2 c=i+vec2(0.,1.);
 vec3 weights=vec3(1.-f.x-f.y,f.x,f.y);
 if(f.x+f.y>1.){a=i+vec2(1.);weights=vec3(f.x+f.y-1.,1.-f.y,1.-f.x);}
 weights=weights*weights*(3.-2.*weights);weights/=max(.0001,dot(weights,vec3(1.)));
 vec2 uv=p/meters;
 return textureGrad(tex,uv+city_hash(a)*43.,gdx/meters,gdy/meters).rgb*weights.x
 +textureGrad(tex,uv+city_hash(b)*43.,gdx/meters,gdy/meters).rgb*weights.y
 +textureGrad(tex,uv+city_hash(c)*43.,gdx/meters,gdy/meters).rgb*weights.z;
}
vec3 city_sample_normal(sampler2D tex,vec2 p,float meters,float cell,vec2 gdx,vec2 gdy){
 vec2 v=vec2(p.x-p.y*.577350269,p.y*1.154700538)/cell;
 vec2 i=floor(v);vec2 f=fract(v);
 vec2 a=i;vec2 b=i+vec2(1.,0.);vec2 c=i+vec2(0.,1.);
 vec3 weights=vec3(1.-f.x-f.y,f.x,f.y);
 if(f.x+f.y>1.){a=i+vec2(1.);weights=vec3(f.x+f.y-1.,1.-f.y,1.-f.x);}
 weights=weights*weights*(3.-2.*weights);weights/=max(.0001,dot(weights,vec3(1.)));
 vec2 uv=p/meters;
 return textureGrad(tex,uv+city_hash(a)*43.,gdx/meters,gdy/meters).rgb*weights.x
 +textureGrad(tex,uv+city_hash(b)*43.,gdx/meters,gdy/meters).rgb*weights.y
 +textureGrad(tex,uv+city_hash(c)*43.,gdx/meters,gdy/meters).rgb*weights.z;
}
vec3 city_sample_arm(sampler2D tex,vec2 p,float meters,float cell,vec2 gdx,vec2 gdy){
 vec2 v=vec2(p.x-p.y*.577350269,p.y*1.154700538)/cell;
 vec2 i=floor(v);vec2 f=fract(v);
 vec2 a=i;vec2 b=i+vec2(1.,0.);vec2 c=i+vec2(0.,1.);
 vec3 weights=vec3(1.-f.x-f.y,f.x,f.y);
 if(f.x+f.y>1.){a=i+vec2(1.);weights=vec3(f.x+f.y-1.,1.-f.y,1.-f.x);}
 weights=weights*weights*(3.-2.*weights);weights/=max(.0001,dot(weights,vec3(1.)));
 vec2 uv=p/meters;
 return textureGrad(tex,uv+city_hash(a)*43.,gdx/meters,gdy/meters).rgb*weights.x
 +textureGrad(tex,uv+city_hash(b)*43.,gdx/meters,gdy/meters).rgb*weights.y
 +textureGrad(tex,uv+city_hash(c)*43.,gdx/meters,gdy/meters).rgb*weights.z;
}


void fragment() {
	vec2 city_dx=dFdx(world_xz);vec2 city_dy=dFdy(world_xz);
	// Optional topographic QA only; gameplay never enables this material view.
	if (qa_hypsometry) {
		float t=clamp((altitude-68.0)/139.37,0.0,1.0);
		vec3 low=vec3(0.10,0.26,0.24);
		vec3 middle=vec3(0.40,0.39,0.22);
		vec3 high=vec3(0.70,0.47,0.27);
		ALBEDO=t<0.44 ? mix(low,middle,t/0.44) : mix(middle,high,(t-0.44)/0.56);
		ROUGHNESS=1.0;
		SPECULAR=0.0;
	} else {

		// Generic photogrammetric fine soil (CC0), not a vegetation/land-use
		// classification. Macro breakup is seeded numerical noise measured in meters.
		mat2 skew=mat2(vec2(0.81,0.58),vec2(-0.58,0.81));
		vec2 rot=skew*world_xz;
		vec3 broad=texture(ground_noise,rot/2200.0).rgb;
		vec3 local=texture(ground_noise,(world_xz+vec2(33.8,-74.0))/142.0).rgb;
		vec3 soil=texture(ground_noise,rot/11.0).rgb;
		vec2 uv_a=world_xz/1.3;
		vec2 uv_b=(rot+vec2(23.4,-5.7))/1.3;
		float blend=smoothstep(0.20,0.80,soil.r);
		vec3 scan=mix(texture(soil_color,uv_a).rgb,texture(soil_color,uv_b).rgb,blend);
		float height_mix=smoothstep(72.0,195.0,altitude);
		float slope=length(grade);
		vec3 tone=mix(vec3(0.86,0.81,0.75),vec3(0.98,0.94,0.86),height_mix*0.68);
		tone=mix(tone,vec3(0.82,0.80,0.76),smoothstep(0.09,0.38,slope)*0.43);
		float mottling=(broad.r-0.5)*0.31+(local.r-0.5)*0.22+(local.g-0.5)*0.14;
		float grain=(soil.g-0.5)*0.18;
		ALBEDO=scan*tone*(1.0+mottling+grain);
		float damp=shore_damp?(1.0-smoothstep(0.1,2.1,altitude-datum-coast_level)):0.0;
		if (bank_damp) { damp=0.68; }
		ALBEDO*=mix(1.0,0.60,damp);
		// At scale, coarse terrain and collision remain the DEM. Normal-map detail
		// merely gives the mineral grains a physically plausible shading response.
		float footprint=max(length(dFdx(world_xz)),length(dFdy(world_xz)));
		float fade=1.0-smoothstep(0.02,0.17,footprint);
		ROUGHNESS=mix(0.93,0.58,damp);
		SPECULAR=0.18;
		if (fade>0.001) {
			vec2 na=texture(soil_normal,uv_a).rg*2.0-1.0;
			vec2 nb=texture(soil_normal,uv_b).rg*2.0-1.0;
			na.y=-na.y; nb.y=-nb.y;
			vec2 perturb=mix(na,transpose(skew)*nb,blend)*0.40*fade;
			NORMAL=normalize(NORMAL + (mat3(VIEW_MATRIX)*vec3(perturb.x,0.0,perturb.y)));
			vec3 arm=mix(texture(soil_arm,uv_a).rgb,texture(soil_arm,uv_b).rgb,blend);
			AO=mix(1.0,arm.r,fade*0.68);
			AO_LIGHT_AFFECT=0.20;
			ROUGHNESS=mix(mix(0.93,clamp(arm.g,0.65,1.0),fade),0.58,damp);
		}
		// Global OSM visual landcover. No vertices or physical surfaces are altered.
		// R is grass/meadow; G wood/scrub; B park/garden mixed, never claimed lawn.
		vec2 city_uv=(world_xz+EXTENT*.5)/EXTENT;
		if(!bank_damp && all(greaterThanEqual(city_uv,vec2(0.))) && all(lessThanEqual(city_uv,vec2(1.)))){
			vec3 lc=texture(city_landcover,city_uv).rgb;
			float grass=clamp(lc.r,0.,1.);
			float sparse=clamp(lc.g*.70+lc.b*.38,0.,1.)*(1.-grass);
			float amount=clamp(grass+sparse,0.,1.)*(1.-damp);
			if(amount>.002){
				vec3 tint=vec3(0.);
				if(grass>.001)tint+=city_sample(city_grass,world_xz,2.,8.,city_dx,city_dy)*grass;
				if(sparse>.001)tint+=city_sample(city_sparse,world_xz,2.,9.2,city_dx,city_dy)*sparse;
				tint/=max(.001,grass+sparse);
				float macro=texture(ground_noise,(world_xz+vec2(83.,19.))/71.).r;
				float meso=texture(ground_noise,rot/17.).g;
				ALBEDO=mix(ALBEDO,tint*(.85+.22*macro+.12*meso),amount);
				ROUGHNESS=mix(ROUGHNESS,.91,amount);
				float g_fade=1.-smoothstep(.018,.19,footprint);
				if(g_fade>.001){
					vec2 gn=vec2(0.);vec3 arm=vec3(0.);
					if(grass>.001){
						gn+=(city_sample_normal(city_grass_normal,world_xz,2.,8.,city_dx,city_dy).rg*2.-1.)*grass;
						arm+=city_sample_arm(city_grass_arm,world_xz,2.,8.,city_dx,city_dy)*grass;
					}
					if(sparse>.001){
						gn+=(city_sample_normal(city_sparse_normal,world_xz,2.,9.2,city_dx,city_dy).rg*2.-1.)*sparse;
						arm+=city_sample_arm(city_sparse_arm,world_xz,2.,9.2,city_dx,city_dy)*sparse;
					}
					gn/=max(.001,grass+sparse);gn.y=-gn.y;arm/=max(.001,grass+sparse);
					NORMAL=normalize(NORMAL+(mat3(VIEW_MATRIX)*vec3(gn.x,0.,gn.y))*.19*g_fade*amount);
					AO=mix(1.,arm.r,g_fade*amount*.45);
					ROUGHNESS=mix(ROUGHNESS,clamp(arm.g,.65,1.),g_fade*amount);
				}
			}
            // T9 additional cover (ESA WorldCover, Meta/WRI canopy, proposed verges), never collidable.
            float g9=max(texture(city_t9_green,city_uv).r,texture(city_t9_verge,city_uv).r)*(1.-damp);
            if(g9>.002){
                vec3 grass9=city_sample(city_grass,world_xz,2.,8.,city_dx,city_dy);
                grass9=mix(grass9,grass9*vec3(.62,1.08,.54),.84);
                ALBEDO=mix(ALBEDO,grass9,clamp(g9,0.,1.));
                ROUGHNESS=mix(ROUGHNESS,.92,g9);
            }
            // Confirmed source area material only; no duplicate support polygon.
            vec3 sm=texture(city_surface_mask,city_uv).rgb;
            float hard=clamp(sm.r,0.,1.);float loose=clamp(sm.g,0.,1.)*(1.-hard);float unknown=clamp(sm.b,0.,1.)*(1.-hard-loose);
            float surf_amount=clamp(hard+loose+unknown,0.,1.)*(1.-damp);
            if(surf_amount>.002){
                vec3 paving=city_sample(city_surface_hard,world_xz,3.8,12.,city_dx,city_dy);
                vec3 aggregate=city_sample(city_surface_loose,world_xz,2.4,8.,city_dx,city_dy);
                vec3 neutral=mix(paving,aggregate,.55);
                vec3 surface_rgb=(paving*hard+aggregate*loose+neutral*unknown)/max(.001,hard+loose+unknown);
                ALBEDO=mix(ALBEDO,surface_rgb,surf_amount);
                ROUGHNESS=mix(ROUGHNESS,.91,surf_amount);
                AO=mix(AO,1.,surf_amount);
            }
			float film = weather_surface.x;
			ALBEDO *= 1.0-film*(.17+.18*hard);
			ROUGHNESS = mix(ROUGHNESS,.35,film*(.21+.79*hard));
			SPECULAR += film*(.04+.17*hard);
		}
	}
}
