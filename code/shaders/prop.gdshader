shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
// Painted things: airfield buildings, vehicles, ships. The vertex colour is the paint.
uniform vec3 paint = vec3(1.0);
uniform float glow = 0.0;
varying vec3 way;

void vertex() {
	way = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 col = COLOR.rgb * paint;
	ALBEDO = shine(col, normalize(way), 1.0) + col * glow;
}
