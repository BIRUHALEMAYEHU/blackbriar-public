shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
// Flying pieces. COLOR is their paint, and above 1 it glows.
varying vec3 way;
void vertex() {
	way = normalize(mat3(MODEL_MATRIX) * NORMAL);
}
void fragment() {
	float hot = step(1.0, max(COLOR.r, COLOR.g));
	ALBEDO = mix(shine(COLOR.rgb, normalize(way), 1.0), COLOR.rgb, hot);
}
