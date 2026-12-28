shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
#include "res://shaders/pbr.gdshaderinc"
// A jet's painted skin: camouflage, panel lines, wear, soot, badges and a number.
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 top_colour = vec3(0.115, 0.130, 0.150);
uniform vec3 side_colour = vec3(0.215, 0.235, 0.260);
uniform vec3 spot_colour = vec3(0.115, 0.130, 0.150);
uniform vec3 nose_colour = vec3(0.10, 0.11, 0.12);
uniform float paint_shine = 1.0;       // stealth paint is duller
uniform float all_over = 0.0;         // 1 paints the pattern below as well as above
uniform vec3 badge_ring = vec3(0.70, 0.72, 0.75);
uniform vec3 badge_core = vec3(0.02, 0.05, 0.22);
uniform vec3 wing_mark;               // x, z, radius
uniform vec3 body_mark;               // z, y, radius
uniform vec3 tail_mark;               // z, y, height of the number
uniform vec2 ends = vec2(-8.6, 6.4);  // where the nose and tail are
uniform vec4 seat = vec4(0.0, 0.0, 0.0, -1.0);     // around the pilot's eye nothing is drawn while sitting inside; w turns it on
uniform int digit_a = 0;
uniform int digit_b = 0;
varying vec3 v;
varying vec3 vn;
varying vec3 look;

void vertex() {
	v = VERTEX;
	vn = NORMAL;
	look = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
}

float seam(float x, float every) {
	float d = abs(fract(x / every) - 0.5) * every;
	float w = fwidth(x) + 0.006;
	return (1.0 - smoothstep(w * 0.4, w, d)) * clamp(0.022 / w, 0.0, 1.0);
}

// which way the metal bends down into a seam, and the row of rivets on each side of it
float dent(float x, float every, float along, inout float rivets) {
	float d = (fract(x / every) - 0.5) * every;
	float close = 1.0 - smoothstep(0.004, 0.014, fwidth(x) + fwidth(along) * 0.5);
	vec2 r = vec2(abs(d) - 0.055, (fract(along / 0.10) - 0.5) * 0.10);
	rivets = max(rivets, (1.0 - smoothstep(0.008, 0.016, length(r))) * close);
	return sign(d) * (1.0 - smoothstep(0.004, 0.030 + fwidth(x), abs(d))) * clamp(0.03 / (fwidth(x) + 0.006), 0.0, 1.0);
}

// 0 outside, 1 on the ring, 2 on the core
float badge(vec2 p, float r) {
	float d = length(p) / r;
	return step(d, 1.0) + step(d, 0.66);
}

float digit(int shape, vec2 p) {
	ivec2 cell = ivec2(floor(p * vec2(3.0, 5.0)));
	bool inside = p.x >= 0.0 && p.x < 1.0 && p.y >= 0.0 && p.y < 1.0;
	return inside ? float((shape >> (cell.y * 3 + 2 - cell.x)) & 1) : 0.0;
}

void fragment() {
	if (seat.w > 0.0 && COLOR.a > 0.5 && abs(v.x) < 0.62 && abs(v.z - seat.z) < 1.05 && v.y > seat.y - 1.1) {
		discard;
	}
	float n = texture(noise_map, v.xz * 0.045 + v.y * 0.05).r;
	float fine = texture(noise_map, v.xz * 0.31 + v.y * 0.23).r;
	float streak = texture(noise_map, vec2(v.x * 0.9 + v.y * 0.7, v.z * 0.05)).r;
	float up = max(smoothstep(0.10, 0.45, vn.y + (fine - 0.5) * 0.3), all_over);
	vec3 col = mix(side_colour, mix(top_colour, spot_colour, smoothstep(0.49, 0.53, n)), up);
	col = mix(col, nose_colour, 1.0 - step(ends.x + 1.75, v.z));
	// badges and number
	float side = sign(vn.x);
	float flat_top = step(0.6, abs(vn.y));
	float upright = step(0.6, abs(vn.x));
	float b = badge(vec2(abs(v.x) - wing_mark.x, v.z - wing_mark.y), wing_mark.z) * flat_top;
	b = max(b, badge(vec2(v.z - body_mark.x, v.y - body_mark.y), body_mark.z) * upright) * COLOR.a;
	col = mix(col, badge_ring, min(b, 1.0));
	col = mix(col, badge_core, max(b - 1.0, 0.0));
	vec2 t = vec2(-side * (v.z - tail_mark.x), v.y - tail_mark.y) / tail_mark.z;
	float number = max(digit(digit_a, (t + vec2(0.72, 0.5)) / vec2(0.6, 1.0)), digit(digit_b, (t + vec2(-0.12, 0.5)) / vec2(0.6, 1.0)));
	col = mix(col, vec3(0.03), number * upright * COLOR.a * 0.85);
	// wear, panel lines, soot near the engine
	col *= 0.80 + streak * 0.26 + fine * 0.16;
	float lines = max(seam(v.z + 0.31, 1.13), seam(abs(v.x) + 0.2, 0.92) * step(0.5, abs(vn.y)));
	lines = max(lines, seam(v.y + 0.12, 0.71) * step(0.7, abs(vn.x)) * 0.8);
	col *= 1.0 - lines * 0.45;
	col *= 1.0 - smoothstep(ends.y - 2.6, ends.y + 0.4, v.z) * (0.25 + streak * 0.45);
	float rivets = 0.0;
	vec3 bend = vec3(0.0);
	float flat_side = step(0.5, abs(vn.y));
	bend.z = dent(v.z + 0.31, 1.13, v.x + v.y, rivets);
	bend.x = dent(abs(v.x) + 0.2, 0.92, v.z, rivets) * flat_side * sign(v.x);
	bend.y = dent(v.y + 0.12, 0.71, v.z, rivets) * step(0.7, abs(vn.x));
	col *= 1.0 - rivets * 0.30;
	// thin sheet metal is never perfectly flat
	bend += vec3(fine - 0.5, 0.0, n - 0.5) * 0.10;
	vec3 nrm = normalize(mat3(MODEL_MATRIX) * (normalize(vn) + bend * 0.30));
	float rough = clamp(0.40 + (streak - 0.5) * 0.35 + (fine - 0.5) * 0.25 + lines * 0.3 + (1.0 - paint_shine) * 0.25, 0.22, 0.9);
	ALBEDO = surface(col, nrm, normalize(look), rough, 0.12, 1.0);
}
