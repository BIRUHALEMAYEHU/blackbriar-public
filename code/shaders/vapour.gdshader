shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled, blend_mix;
// Mist squeezed out of damp air by a hard turn or by nearing the speed of sound.
// A ray walks through a box around the jet and adds up the mist it meets.
uniform sampler2D deep : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 half_box = vec3(5.6, 2.8, 6.0);
uniform vec3 jet_size = vec3(1.0);     // compared with the F-16
uniform float wing_y = 0.0;
uniform float pull = 0.0;              // 0 to 1, mist over the wings
uniform float shock = 0.0;             // 0 to 1, the cone near the speed of sound
uniform vec3 lit = vec3(0.95);
varying vec3 at;
varying vec3 eye;

void vertex() {
	at = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float mist(vec3 p) {
	p /= jet_size;
	float n = textureLod(noise_map, vec2(p.x * 0.10 + p.y * 0.07, p.z * 0.045 - TIME * 1.7), 0.0).r;
	float m = textureLod(noise_map, vec2(p.x * 0.31, p.z * 0.13 + p.y * 0.2 - TIME * 3.1), 0.0).r;
	float rough = smoothstep(0.30, 0.68, n * 0.6 + m * 0.4);
	float x = abs(p.x);
	float y = p.y - wing_y / jet_size.y;
	float back = clamp((p.z + 0.8 - x * 0.55) / 5.0, 0.0, 1.0);       // follows the swept wing
	float sheet = smoothstep(0.0, 0.12, back) * (1.0 - smoothstep(0.45, 1.0, back)) * smoothstep(0.5, 1.2, x) * (1.0 - smoothstep(3.6, 4.8, x));
	float rise = 0.30 + back * 0.55;
	sheet *= exp(-pow((y - rise) / (0.28 + back * 0.4), 2.0)) * (0.35 + rough) * pull * 1.6;
	float r = length(vec2(p.x * 0.9, p.y * 1.5));
	float edge = p.z - 1.0 - r * 0.42;
	float cone = smoothstep(0.9, 1.7, r) * (1.0 - smoothstep(2.6, 4.2, r)) * smoothstep(0.35, 0.0, edge) * smoothstep(-2.4, -0.1, edge) * (0.6 + rough * 0.6) * shock * 0.9;
	return sheet + cone;
}

void fragment() {
	vec3 d = normalize(at - eye);
	vec3 a = (-half_box - eye) / d;
	vec3 b = (half_box - eye) / d;
	vec3 lo = min(a, b);
	vec3 hi = max(a, b);
	float from = max(max(lo.x, max(lo.y, lo.z)), 0.0);
	float to = min(hi.x, min(hi.y, hi.z));
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(deep, SCREEN_UV, 0.0).r * 2.0 - 1.0, 1.0);
	to = min(to, length(v.xyz / v.w));          // stops at the jet or the ground
	float len = max(to - from, 0.0) / 12.0;
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float sum = 0.0;
	for (int i = 0; i < 12; i++) {
		sum += mist(eye + d * (from + len * (float(i) + jitter)));
	}
	ALBEDO = lit;
	ALPHA = (1.0 - exp(-sum * len * 0.75)) * 0.9;
}
