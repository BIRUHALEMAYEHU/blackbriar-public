shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
#include "res://shaders/pbr.gdshaderinc"
// The pilot's own clothes, seen from inside the jet. The colour's alpha: 0 cloth, 0.05 leather, 0.1 straps, more is plastic or metal.
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
varying vec3 way;
varying vec3 look;
varying vec3 own;
varying vec3 own_n;

void vertex() {
	own = VERTEX;
	own_n = NORMAL;
	way = mat3(MODEL_MATRIX) * NORMAL;
	look = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
}

void fragment() {
	vec3 b = abs(own_n);
	vec2 at = b.y > 0.7 ? own.xz : (b.x > 0.6 ? own.zy : own.xy);
	float big = texture(noise_map, at * 1.9).r;
	float fold_a = texture(noise_map, at * vec2(3.0, 6.5) + 0.2).r;
	float fold_b = texture(noise_map, at * vec2(3.0, 6.5) + vec2(0.225, 0.24)).r;
	float fine = texture(noise_map, at * 34.0).r;
	float polish = COLOR.a;
	float cloth = 1.0 - smoothstep(0.01, 0.03, polish);
	float strap = smoothstep(0.075, 0.09, polish) * (1.0 - smoothstep(0.11, 0.13, polish));
	vec3 col = COLOR.rgb * (0.72 + fine * 0.30 + big * 0.26);
	float weave = sin(at.x * 1900.0) * sin(at.y * 1900.0);
	col *= 1.0 + weave * 0.09 * cloth;
	col *= 1.0 - strap * 0.30 * step(0.5, fract((own.z + own.y) * 210.0));
	vec3 n = normalize(way);
	n = normalize(n + vec3(fold_a - fold_b, (fold_b - fold_a) * 0.6, big - 0.5) * (cloth * 2.8 + 0.25) + (vec3(fine, big, fine) - 0.5) * 0.16);
	col *= mix(1.0, 0.72 + fold_a * 0.55, cloth);
	float metal = smoothstep(0.40, 0.52, polish);
	float open = mix(0.45, 1.0, smoothstep(-0.7, 0.6, n.y));
	ALBEDO = surface(col * (1.0 + metal * 3.0), n, normalize(look), mix(0.92, 0.32, clamp(polish * 1.7, 0.0, 1.0)), metal, 1.0) * open;
}
