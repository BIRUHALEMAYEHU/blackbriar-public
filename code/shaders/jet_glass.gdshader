shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, blend_mix;
#include "res://shaders/light.gdshaderinc"
#include "res://shaders/pbr.gdshaderinc"
uniform vec3 tint = vec3(0.05, 0.045, 0.03);
varying vec3 way;
varying vec3 look;

void vertex() {
	way = mat3(MODEL_MATRIX) * NORMAL;
	look = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
}

void fragment() {
	vec3 n = normalize(way);
	vec3 eye = normalize(look);
	float edge = pow(1.0 - clamp(-dot(eye, n), 0.0, 1.0), 2.0);
	ALBEDO = surface(tint, n, eye, 0.09, 0.0, 1.0) + sky_seen(reflect(eye, n), 0.05) * 0.06;
	ALPHA = mix(0.45, 0.92, edge);
}
