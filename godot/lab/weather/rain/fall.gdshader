shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "fall_common.gdshaderinc"
void fragment(){
	ALBEDO = vec3(0.68,0.81,0.96);
	ALPHA = COLOR.a * (1.0-abs(UV.x*2.0-1.0)) * (1.0-abs(UV.y*2.0-1.0));
}
