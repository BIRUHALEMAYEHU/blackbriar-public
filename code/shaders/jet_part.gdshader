shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
#include "res://shaders/pbr.gdshaderinc"
// Everything on a jet that is not its painted skin: wheels, missiles, cockpit, engine metal.
// The vertex colour is the paint, and its alpha is how polished it is. Above a half it is bare metal.
varying vec3 way;
varying vec3 look;

void vertex() {
	way = mat3(MODEL_MATRIX) * NORMAL;
	look = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
}

void fragment() {
	float metal = smoothstep(0.40, 0.52, COLOR.a);
	ALBEDO = surface(COLOR.rgb * (1.0 + metal * 3.5), normalize(way), normalize(look), mix(0.80, 0.30, clamp(COLOR.a * 1.8, 0.0, 1.0)), metal, 1.0);
}
