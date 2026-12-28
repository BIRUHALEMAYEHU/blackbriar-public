shader_type spatial;
render_mode cull_back, unshaded, shadows_disabled;
#include "res://shaders/trees.gdshaderinc"
varying vec3 tint;

void vertex() {
	vec3 paint;
	vec4 t = plant(INSTANCE_CUSTOM, paint);
	tint = paint;
	tint *= 0.45 + 0.80 * UV.y;
	// leaves catch light from above
	tint = shine(tint, normalize(NORMAL + vec3(0.0, 0.7, 0.0)), sunlight(t.xz));
	VERTEX = VERTEX * t.w * step(near_r, length(t.xz - near_at)) + t.xyz;
}

void fragment() {
	ALBEDO = tint;
}
