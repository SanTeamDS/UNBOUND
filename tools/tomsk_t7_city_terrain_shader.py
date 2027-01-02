from pathlib import Path
R=Path(__file__).resolve().parents[1]
res=R/'build/tomsk_t7_patch_world/project/game/world/tomsk'
O=R/'build/tomsk_t7_city_materials'
source=(res/'Relief.gdshader').read_text('utf8')
helper=(R/'tools/tomsk_t7_city_material_helper.gdshaderinc').read_text('utf-8-sig')
uniforms='''uniform sampler2D city_landcover : filter_linear, repeat_disable;
uniform sampler2D city_grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_grass_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_grass_arm : filter_linear_mipmap, repeat_enable;
uniform sampler2D city_sparse : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_sparse_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_sparse_arm : filter_linear_mipmap, repeat_enable;
'''
old='varying float altitude;';assert source.count(old)==1
source=source.replace(old,uniforms+old)
old='void fragment() {';assert source.count(old)==1
source=source.replace(old,helper+'\n'+old+'\n\tvec2 city_dx=dFdx(world_xz);vec2 city_dy=dFdy(world_xz);')
idx=source.rfind('\n\t}\n}');assert idx>0
addition='''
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
						gn+=(city_sample(city_grass_normal,world_xz,2.,8.,city_dx,city_dy).rg*2.-1.)*grass;
						arm+=city_sample(city_grass_arm,world_xz,2.,8.,city_dx,city_dy)*grass;
					}
					if(sparse>.001){
						gn+=(city_sample(city_sparse_normal,world_xz,2.,9.2,city_dx,city_dy).rg*2.-1.)*sparse;
						arm+=city_sample(city_sparse_arm,world_xz,2.,9.2,city_dx,city_dy)*sparse;
					}
					gn/=max(.001,grass+sparse);gn.y=-gn.y;arm/=max(.001,grass+sparse);
					NORMAL=normalize(NORMAL+(mat3(VIEW_MATRIX)*vec3(gn.x,0.,gn.y))*.19*g_fade*amount);
					AO=mix(1.,arm.r,g_fade*amount*.45);
					ROUGHNESS=mix(ROUGHNESS,clamp(arm.g,.65,1.),g_fade*amount);
				}
			}
		}'''
source=source[:idx]+addition+source[idx:]
(O/'TomskT7CityRelief.gdshader').write_text(source,encoding='utf8')

