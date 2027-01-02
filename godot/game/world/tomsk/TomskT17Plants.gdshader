shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
global uniform float riverside_wind;
global uniform float riverside_gust;
global uniform vec4 weather_surface;
uniform float atlas_dimension=2048.0;
uniform sampler2D botanical_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
void vertex() {
	// Bend around each planted root in world space even for rotated instances.
	float flex = smoothstep(.05,5.0,VERTEX.y);
	if (flex > 0.0 && weather_surface.w > 0.0) {
		vec3 root = MODEL_MATRIX[3].xyz;
		float along = dot(root.xz,vec2(.94,.34));
		float wave = sin(TAU*fract(riverside_wind*73.0)-along*.27+root.z*.09);
		float flutter = sin(TAU*fract(riverside_wind*178.0)-along*.57+VERTEX.y*.6);
		vec3 offset = vec3(.94,0.,.34)*flex*(.03+.14*riverside_gust)*(.75*wave+.25*flutter);
		VERTEX += (offset * mat3(MODEL_MATRIX)) / max(.01,dot(MODEL_MATRIX[0].xyz,MODEL_MATRIX[0].xyz));
	}
}
void fragment() {
	vec4 tex = texture(botanical_atlas, UV);
	ALBEDO=tex.rgb*COLOR.rgb*(1.0-.17*weather_surface.x);
	ROUGHNESS=.93-.31*weather_surface.x;
	SPECULAR=.13+.13*weather_surface.x;
	ALPHA=tex.a;
	// Coarse mip levels preserve the porous silhouette of thin needles without
	// making grass blobs or broad square shadows. Texture margin stays alpha=0.
	float tile=floor(UV.y*4.0)*4.0+floor(UV.x*4.0);
	float texel=max(fwidth(UV).x,fwidth(UV).y)*atlas_dimension;
	float coarse=smoothstep(14.0,90.0,texel);
	ALPHA_SCISSOR_THRESHOLD=0.40-(tile==3.0||tile==4.0?0.17:((tile<=6.0)?0.10:0.0))*coarse;
}
