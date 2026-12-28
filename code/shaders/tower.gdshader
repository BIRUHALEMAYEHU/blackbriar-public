shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
#include "res://shaders/pbr.gdshaderinc"
// City towers. The facade is worked out here: floors, window bays, blinds and lights after sunset.
// UV.x: 0 wall, 1 roof, 2 machinery. INSTANCE_CUSTOM: style, tint, seed.
varying vec3 at;
varying vec3 face;
varying vec3 way;
varying vec3 look;
varying flat vec4 own;

void vertex() {
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	at = VERTEX * size;
	face = NORMAL;
	way = normalize(mat3(MODEL_MATRIX) * (NORMAL / (size * size)));
	look = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	own = INSTANCE_CUSTOM;
}

float pick(vec2 c, float k) {
	return fract(sin(dot(c, vec2(127.1, 311.7)) + k * 74.7) * 43758.5453);
}

void fragment() {
	bool wide_x = abs(face.x) > abs(face.z);
	float side = wide_x ? at.z : at.x;
	vec2 g = vec2(side / 2.4, at.y / 3.7);
	vec2 cell = floor(g) + (wide_x ? 50.0 : 0.0) + sign(face.x + face.z) * 20.0;
	vec2 f = abs(fract(g) - 0.5);
	vec2 aa = fwidth(g) + 0.001;
	vec3 stone = own.y < 0.35 ? vec3(0.34, 0.32, 0.285) : (own.y < 0.7 ? vec3(0.225, 0.23, 0.235) : vec3(0.25, 0.155, 0.115));
	// all glass, bands of windows, or single windows in stone
	vec2 open = own.x < 0.40 ? vec2(0.465, 0.44) : (own.x < 0.70 ? vec2(0.49, 0.27) : vec2(0.27, 0.32));
	vec2 fit = 1.0 - smoothstep(open - aa * 0.5, open + aa * 0.5, f);
	float far = clamp(max(aa.x, aa.y) * 1.2 - 0.3, 0.0, 1.0);
	float glass = mix(fit.x * fit.y, open.x * open.y * 4.0, far) * (1.0 - step(0.5, UV.x));
	float blind = mix(step(0.62, pick(cell, own.z)) * step(0.5 - pick(cell, 3.0) * 0.6, fract(g.y)), 0.2, far);
	vec3 pane = mix(vec3(0.012, 0.020, 0.026), vec3(0.16, 0.155, 0.14), blind * 0.6);
	vec3 col = mix(stone * (0.82 + own.z * 0.35), pane, glass);
	col = mix(col, UV.x > 1.5 ? vec3(0.21, 0.213, 0.216) : vec3(0.15, 0.148, 0.145), step(0.5, UV.x));
	col *= mix(0.55, 1.0, smoothstep(0.0, 9.0, at.y));
	// near by: metal frames around the panes, and a joint at every floor
	float close = (1.0 - smoothstep(60.0, 220.0, length(look))) * (1.0 - step(0.5, UV.x));
	vec2 rim = smoothstep(open - vec2(0.030, 0.022) - aa * 0.5, open - vec2(0.030, 0.022) + aa * 0.5, f);
	float bar = max(max(rim.x, rim.y) * glass, (1.0 - smoothstep(0.012, 0.012 + aa.x, abs(fract(g.x) - 0.5))) * glass * step(open.x, 0.48));
	col = mix(col, vec3(0.16, 0.165, 0.17), bar * close);
	glass *= 1.0 - bar * close;
	col *= 1.0 - 0.35 * close * (1.0 - glass) * smoothstep(0.485, 0.497, f.y);
	vec3 n = normalize(way);
	n += vec3(pick(cell, 5.0) - 0.5, 0.0, pick(cell, 6.0) - 0.5) * 0.018 * glass * (1.0 - far);      // no two panes hang quite straight
	vec3 lit = surface(col, normalize(n), normalize(look), mix(0.75, 0.10, glass), 0.0, 1.0);
	lit += sky_seen(reflect(normalize(look), normalize(n)), 0.06) * mix(vec3(0.16, 0.20, 0.22), vec3(0.20, 0.17, 0.13), step(0.6, own.z)) * glass;      // the coating on office glass
	// people switch the lights on when the sun is low
	float evening = 1.0 - smoothstep(0.18, 0.40, to_sun.y);
	float on = mix(step(0.52, pick(cell, own.z + 9.0)), 0.45, far);
	lit += vec3(1.25, 0.82, 0.42) * on * glass * evening * (0.45 + 0.6 * pick(cell, 8.0));
	ALBEDO = lit;
}
