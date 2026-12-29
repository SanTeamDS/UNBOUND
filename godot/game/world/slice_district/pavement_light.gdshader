shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
#include "street_map.gdshaderinc"
uniform sampler2D tiles : source_color, filter_linear_mipmap, repeat_enable;
void vertex() {
	UV = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
}
void fragment() {
	ALBEDO = street_light(UV) * (0.065 + texture(tiles, UV*0.5).rgb * 0.48);
	ALPHA = 1.0 - smoothstep(32.0,58.0,length(VERTEX));
}
