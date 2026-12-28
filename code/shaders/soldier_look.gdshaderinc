// What a soldier is made of: shared by the living (soldier.gdshader) and the fallen (fallen.gdshader).
#include "res://shaders/pbr.gdshaderinc"
#include "res://shaders/cloth.gdshaderinc"
varying vec3 own;                      // where on the body, at rest
varying vec3 own_n;
varying vec3 way;
varying vec3 look;
varying float lit;
varying flat float who;                // his own number
varying flat float kind;               // 0 ours, 0.5 pilot, 1 enemy
varying flat float thing;
varying flat float part;

vec3 soldier_colour(vec3 view_to) {
	int c = int(thing + 0.5);
	int limb = int(part + 0.5);
	bool foe = kind > 0.75;
	bool pilot = kind > 0.35 && kind < 0.75;
	vec3 b = abs(own_n);
	vec2 at = b.y > 0.7 ? own.xz : (b.x > 0.6 ? own.zy : own.xy);
	float blot = texture(noise_map, at * 2.3 + who * 3.0).r;
	float fine = texture(noise_map, at * 9.0).r;
	float tiny = texture(noise_map, at * 37.0).r;
	// folds: long wrinkles, more of them behind knees, at elbows and where cloth is gathered
	float fold_a = texture(noise_map, vec2(at.x * 1.6 + who, at.y * 7.5)).r;
	float fold_b = texture(noise_map, vec2(at.x * 1.6 + who + 0.012, at.y * 7.5 + 0.05)).r;
	vec3 n = normalize(way);
	float rough = 0.95;
	float metal = 0.0;
	float shade = 1.0;
	vec3 pattern = camo(own + who * 3.7, foe ? 1.0 : 0.0, blot, fine);
	if (pilot) pattern = vec3(0.105, 0.112, 0.062) * (0.8 + blot * 0.4);
	vec3 col;
	if (c == 0) {
		col = mix(vec3(0.250, 0.165, 0.120), vec3(0.090, 0.056, 0.038), fract(who * 7.3));
		col *= 0.86 + tiny * 0.28;
		col = mix(col, col * vec3(0.55, 0.52, 0.50), smoothstep(1.625, 1.585, own.y) * step(-0.2, -own.z) * step(0.4, fract(who * 3.1)) * 0.7);      // stubble
		col = mix(col, col * vec3(0.92, 0.66, 0.62), smoothstep(0.016, 0.0, abs(own.y - 1.592)) * step(own.z, -0.085));
		if (foe && limb == 6 && (own.y < 1.632 || own.y > 1.672)) {      // face cover
			col = vec3(0.028, 0.029, 0.031) * (0.8 + fine * 0.5);
			shade = 0.85 + 0.3 * fold_a;
		} else {
			rough = 0.62;
		}
	} else if (c == 1 || c == 4) {
		col = pattern;
		float weave = sin(at.x * 1500.0) * sin(at.y * 1500.0);
		col *= 0.94 + weave * 0.06 * (1.0 - smoothstep(2.0, 5.0, length(look)));
		if (c == 1) n = normalize(n + (vec3(fold_b - fold_a, (fold_a - fold_b) * 1.5, blot - 0.5)) * vec3(4.0, 5.0, 0.35));
		else col *= 0.92;
	} else if (c == 2) {
		col = foe ? vec3(0.030, 0.031, 0.033) : (pilot ? vec3(0.090, 0.085, 0.050) : mix(vec3(0.135, 0.118, 0.078), pattern, 0.35));
		if (pilot && limb == 0) col = vec3(0.075, 0.080, 0.045);
		float row = fract(own.y / 0.038);                                     // rows of webbing sewn on
		float strap = smoothstep(0.08, 0.16, row) * smoothstep(0.72, 0.64, row);
		float stitch = step(0.90, fract(at.x / 0.038));
		float close = 1.0 - smoothstep(6.0, 16.0, length(look));
		col *= mix(1.0, mix(0.66, 1.10, strap) * mix(1.0, 0.72, stitch * strap), close);
		col *= 0.80 + fine * 0.40;
	} else if (c == 3) {
		col = foe ? vec3(0.018, 0.018, 0.019) : (limb == 1 || limb == 2 ? vec3(0.085, 0.060, 0.036) : vec3(0.050, 0.046, 0.034));
		col *= 0.70 + fine * 0.60;
		rough = 0.70;
	} else if (c == 5) {
		col = vec3(0.022, 0.023, 0.025) * (0.75 + blot * 0.5);
		if (limb == 10 && !foe && (own.z < -0.482 || own.z > -0.20) && own.y < 1.42) col = vec3(0.120, 0.098, 0.062) * (0.8 + blot * 0.4);
		rough = 0.45;
		metal = 0.25;
	} else {
		col = vec3(0.012, 0.013, 0.016);
		rough = 0.12;
	}
	if (pilot && c == 4) { col = vec3(0.30, 0.30, 0.29); rough = 0.35; }
	if (c == 4 && limb == 0) col = foe ? vec3(0.12, 0.014, 0.010) : vec3(0.040, 0.055, 0.105);      // the patch on the chest
	if (foe && (limb == 5 || limb == 8) && own.y > 1.285 && own.y < 1.330 && c == 1) col = vec3(0.150, 0.018, 0.013) * (0.8 + fine * 0.4);      // red band on both arms
	// dust from the ground, on boots and knees most
	col = mix(col, vec3(0.135, 0.108, 0.070), smoothstep(0.55, 0.0, own.y + (blot - 0.5) * 0.3) * 0.55 * step(float(limb), 2.5) * step(0.5, float(limb)));
	n = normalize(n + (vec3(fine, tiny, blot) - 0.5) * (c == 5 || c == 6 ? 0.05 : 0.22));
	// hollows between arms, legs and body get less sky
	float open = smoothstep(-0.8, 0.6, n.y) * 0.42 + 0.60;
	if (limb == 1 || limb == 2) open *= mix(0.55, 1.0, smoothstep(0.02, 0.10, abs(own.x) + (0.94 - own.y) * 0.12));
	if (limb == 6 && c == 0) open *= mix(0.62, 1.0, smoothstep(1.69, 1.62, own.y));                      // under the helmet
	if (limb == 0) open *= mix(0.70, 1.0, smoothstep(0.10, 0.19, max(abs(own.x), abs(own.z))));
	return surface(col * shade, n, view_to, rough, metal, lit) * open;
}
