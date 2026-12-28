shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
#include "res://shaders/pbr.gdshaderinc"
// Houses, sheds and blocks: brick, plaster or boards, deep windows with frames, sills, curtains and
// shutters, a front door, tiled roofs, dirt. All worked out from where on the house the pixel is.
// VERTEX is a share of the house's size; UV2 and UV.y add metres, for parts that must not stretch.
// UV.x: 0 wall, 1 roof, 2 chimney, 3 door step and canopy, 4 rain pipe. INSTANCE_CUSTOM: wall, roof, shed, seed.
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
varying vec3 at;
varying vec3 face;
varying vec3 way;
varying vec3 look;                     // from the eye, in the world
varying vec3 ray;                      // the same, turned with the house
varying flat vec4 own;
varying flat vec3 room;                // bays along x, bays along z, floors
varying flat vec3 big;
varying flat float door;

void vertex() {
	big = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	own = INSTANCE_CUSTOM;
	room = vec3(max(round(big.x / 3.0), 2.0), max(round(big.z / 3.2), 2.0), max(floor((big.y * 0.66 - 0.9) / 2.65), 1.0));
	door = ((floor(room.x * 0.5) + 0.5) / room.x - 0.5) * big.x;
	int part = int(UV.x + 0.5);
	at = VERTEX * big + vec3(UV2.x, UV2.y, UV.y);
	if (part == 3) at.x += door;
	if (part >= 2 && own.z > 0.5) at = vec3(0.0);          // sheds have none of this
	if (length(MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD) >= 260.0) at = vec3(0.0);      // building_far.gdshader draws it
	VERTEX = at / big;
	face = NORMAL;
	way = normalize(mat3(MODEL_MATRIX) * (NORMAL / (big * big)));
	look = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	ray = vec3(dot(look, MODEL_MATRIX[0].xyz / big.x), dot(look, MODEL_MATRIX[1].xyz / big.y), dot(look, MODEL_MATRIX[2].xyz / big.z));
}

float pick(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7)) + own.w * 91.7) * 43758.5453);
}

// 1 inside a box of this half size, with soft edges as wide as a pixel
float box(vec2 p, vec2 half_size, vec2 aa) {
	vec2 q = smoothstep(half_size + aa, half_size - aa, abs(p));
	return q.x * q.y;
}

void fragment() {
	int part = int(UV.x + 0.5);
	bool shed = own.z > 0.5;
	bool long_x = abs(face.x) < abs(face.z);
	float side = long_x ? at.x : at.z;
	vec2 p = vec2(side, at.y);
	vec2 aa = fwidth(p) * 0.75 + 0.0005;
	float dist = length(look);
	float near = 1.0 - smoothstep(35.0, 110.0, dist);
	vec3 v = look / dist;
	vec3 n = normalize(way);
	float blot = texture(noise_map, vec2(side + own.w * 40.0, at.y) * 0.11 + face.xz * 0.3).r;
	float fine = texture(noise_map, vec2(side, at.y) * 1.3 + at.xz * 0.2).r;
	float runs = texture(noise_map, vec2(side * 0.55 + own.w * 9.0, at.y * 0.035)).r;          // rain marks run down
	float t = own.x;
	vec3 lit = vec3(0.0);
	float rough = 0.9;
	float shine_on = 0.0;
	vec3 col;
	float sun = 1.0;
	float eave = big.y * 0.66;
	if (part == 1) {                       // roof
		float down = (big.y * 1.02 - at.y);
		float run = down * length(vec2(0.56 * big.z, 0.38 * big.y)) / (0.38 * big.y);     // metres down the slope
		col = mix(vec3(0.155, 0.080, 0.060), vec3(0.085, 0.084, 0.090), step(0.6, own.y));
		if (shed) {
			col = vec3(0.23, 0.235, 0.23);
			float wave = sin(at.x * 26.0);
			col *= 1.0 + wave * 0.16 * near;
			col = mix(col, vec3(0.20, 0.095, 0.05), smoothstep(0.52, 0.70, blot) * 0.75);        // rust
		} else {
			float row = run / 0.32;
			float shift = mod(floor(row), 2.0) * 0.5;
			vec2 tile = vec2(at.x / 0.26 + shift, row);
			float each = pick(floor(tile));
			float lap = fract(row);                                   // each row lies on the one below
			float gap = smoothstep(0.0, 0.10, abs(fract(tile.x) - 0.5) * -1.0 + 0.5);
			float clear_tiles = near * (1.0 - smoothstep(0.25, 0.6, aa.y * 4.0));
			col *= mix(1.0, (0.72 + each * 0.5) * mix(0.72, 1.08, smoothstep(0.0, 0.30, lap)) * mix(0.6, 1.0, gap), clear_tiles);
			n = normalize(n + vec3(0.0, 0.35, 0.0) * (lap - 0.4) * clear_tiles);
			col = mix(col, vec3(0.085, 0.095, 0.045), smoothstep(0.56, 0.72, blot) * 0.55);      // moss
			col *= mix(1.0, 0.75, 1.0 - smoothstep(0.0, 0.18, down));      // ridge
		}
		col *= 0.75 + fine * 0.5;
		if (face.y < -0.1) col = vec3(0.10, 0.09, 0.075);
	} else if (part >= 2) {
		col = part == 2 ? vec3(0.19, 0.10, 0.075) : (part == 3 ? vec3(0.26, 0.255, 0.24) : vec3(0.12, 0.125, 0.13));
		if (part == 2) {
			vec2 b = vec2((at.x + at.z) / 0.23 + mod(floor(at.y / 0.08), 2.0) * 0.5, at.y / 0.08);
			vec2 m = abs(fract(b) - 0.5);
			col = mix(col, vec3(0.25, 0.23, 0.20), max(step(0.44, m.x), step(0.38, m.y)) * near);
			col *= mix(1.0, 0.25, step(0.99, face.y));
		}
		col *= 0.7 + fine * 0.6;
	} else {
		// what the wall is made of
		float brick = shed ? 0.0 : step(0.30, t) * step(t, 0.58);
		float boards = shed ? 0.0 : step(0.80, t);
		col = mix(mix(vec3(0.36, 0.32, 0.25), vec3(0.40, 0.385, 0.35), step(0.58, t)), vec3(0.180, 0.105, 0.080), brick);
		col = mix(col, own.w < 0.35 ? vec3(0.36, 0.37, 0.36) : (own.w < 0.7 ? vec3(0.125, 0.17, 0.20) : vec3(0.165, 0.060, 0.048)), boards);
		if (shed) col = mix(vec3(0.20, 0.22, 0.22), vec3(0.24, 0.07, 0.045), step(0.6, t));
		col *= 0.88 + own.w * 0.24;
		if (brick > 0.5) {
			vec2 b = vec2(side / 0.235 + mod(floor(at.y / 0.078), 2.0) * 0.5, at.y / 0.078);
			vec2 m = abs(fract(b) - 0.5);
			float sharp = near * (1.0 - smoothstep(0.3, 0.8, aa.y * 17.0));
			col *= mix(1.0, 0.65 + pick(floor(b)) * 0.75, sharp);
			col = mix(col, vec3(0.27, 0.25, 0.22), max(smoothstep(0.43, 0.47, m.x), smoothstep(0.36, 0.42, m.y)) * sharp);
		} else if (boards > 0.5) {
			float b = at.y / 0.17;
			float sharp = near * (1.0 - smoothstep(0.3, 0.8, aa.y * 8.0));
			col *= mix(1.0, mix(0.50, 1.05, smoothstep(0.0, 0.16, fract(b))) * (0.9 + pick(vec2(floor(b), floor(side / 3.3 + floor(b) * 0.37))) * 0.2), sharp);
		} else if (shed) {
			col *= 1.0 + sin(side * 24.0) * 0.20 * near;
		}
		col *= mix(0.86, 1.10, fine) * mix(0.80, 1.12, blot);
		col *= mix(1.0, 0.86, smoothstep(0.50, 0.70, runs) * smoothstep(0.0, 3.0, eave - at.y + 1.0));
		float ground = at.y - 0.8;
		if (!shed) col = mix(col, vec3(0.20, 0.195, 0.185) * (0.7 + fine * 0.6), 1.0 - smoothstep(0.42 - aa.y, 0.42 + aa.y, ground));      // stone foot
		col = mix(col, col * vec3(0.55, 0.50, 0.42), (1.0 - smoothstep(0.0, 1.1, ground + blot * 0.8 - 0.4)) * 0.8);           // splashed earth
		// corners and the edge under the roof
		float corner = (long_x ? big.x : big.z) * 0.5 - abs(side);
		if (boards > 0.5 || brick > 0.5) col = mix(col, vec3(0.36, 0.355, 0.33), (1.0 - smoothstep(0.16 - aa.x, 0.16 + aa.x, corner)) * (boards > 0.5 ? 1.0 : 0.35));
		// windows and the door
		float bays = shed ? max(floor(room.x * 0.5), 1.0) : (long_x ? room.x : room.y);
		float wide = (long_x ? big.x : big.z) / bays;
		float storey = (eave - 0.9) / room.z;
		vec2 cell = vec2(floor(side / wide + bays * 0.5), floor((at.y - 0.85) / storey));
		vec2 q = vec2(side - (cell.x + 0.5 - bays * 0.5) * wide, at.y - 0.85 - (cell.y + 0.56) * storey);
		float key = pick(cell + face.xz * 17.0 + face.x * 5.0);
		bool is_door = !shed && face.z < -0.5 && cell.y < 0.5 && abs(cell.x - floor(room.x * 0.5)) < 0.5;
		vec2 open = shed ? vec2(0.9, 0.35) : vec2(min(0.56, wide * 0.23), min(0.74, storey * 0.29));
		if (is_door) {
			open = vec2(0.52, 1.06);
			q.y = ground - 1.10;
		}
		float exists = step(0.0, cell.y) * step(cell.y, room.z - 0.5) * step(is_door ? 0.0 : key, shed ? 0.6 : 0.94) * step(0.0, at.y - 0.85);
		float hole = box(q, open, aa) * exists;
		float frame_zone = box(q, open + (shed ? 0.05 : 0.11), aa) * exists;
		// sill, sticking out, with its shadow; a lintel above
		float sill = box(q + vec2(0.0, open.y + 0.10), vec2(open.x + 0.16, 0.055), aa) * exists * (is_door || shed ? 0.0 : 1.0);
		float under = box(q + vec2(0.0, open.y + 0.26), vec2(open.x + 0.14, 0.11), aa + 0.05) * exists * (is_door || shed ? 0.0 : 1.0);
		vec3 trim = brick > 0.5 ? vec3(0.33, 0.315, 0.28) : vec3(0.43, 0.425, 0.40);
		col *= 1.0 - under * 0.40 * near;
		col = mix(col, trim, max(frame_zone, sill) * mix(0.75, 1.0, near));
		if (!is_door && !shed && fract(own.w * 7.7) > 0.45 && room.z < 3.5) {      // shutters
			float leaf = box(vec2(abs(q.x) - open.x - 0.38, q.y), vec2(0.24, open.y + 0.04), aa) * exists;
			vec3 paint = fract(own.w * 13.1) < 0.5 ? vec3(0.045, 0.09, 0.065) : vec3(0.05, 0.07, 0.11);
			float slats = mix(1.0, mix(0.55, 1.1, smoothstep(0.0, 0.5, fract(at.y / 0.07))), near * (1.0 - smoothstep(0.3, 0.8, aa.y * 19.0)));
			col = mix(col, paint * slats, leaf);
		}
		// the opening is deep: look into it along the ray
		vec2 along = (long_x ? vec2(ray.x, ray.y) : vec2(ray.z, ray.y)) / max(abs(long_x ? ray.z : ray.x), 0.05 * dist);
		vec2 deep = q + along * 0.16;
		float back = box(deep, open, aa);
		vec3 inner = trim * 0.42;                                    // the side of the opening
		vec3 fill;
		float glassy;
		if (is_door) {
			vec3 paint = fract(own.w * 5.3) < 0.33 ? vec3(0.13, 0.03, 0.025) : (fract(own.w * 5.3) < 0.66 ? vec3(0.03, 0.06, 0.085) : vec3(0.10, 0.06, 0.035));
			float panel = box(vec2(abs(deep.x) - 0.23, abs(deep.y + 0.30) - 0.30), vec2(0.15, 0.22), aa);
			fill = paint * mix(1.0, 0.62, panel);
			glassy = box(deep - vec2(0.0, 0.62), vec2(0.34, 0.24), aa);
			fill = mix(fill, vec3(0.4, 0.3, 0.1), box(deep - vec2(0.40, 0.02), vec2(0.025, 0.05), aa));
		} else {
			vec2 bars = vec2(abs(deep.x), abs(deep.y - open.y * 0.25));
			float wood = max(1.0 - box(deep, open - 0.065, aa), max(1.0 - smoothstep(0.028, 0.028 + aa.x, bars.x), 1.0 - smoothstep(0.022, 0.022 + aa.y, bars.y)));
			glassy = 1.0 - (shed ? wood * 0.5 : wood);
			fill = vec3(0.42, 0.415, 0.39);
		}
		// the room behind: curtains, or darkness that gets deeper
		vec2 inside = q + along * 0.55;
		float cloth = smoothstep(open.x * (0.35 + key * 0.5), open.x * (0.35 + key * 0.5) + 0.05, abs(inside.x)) * step(0.25, fract(key * 7.1));
		vec3 dark = mix(vec3(0.010, 0.011, 0.013), mix(vec3(0.20, 0.185, 0.155), vec3(0.17, 0.10, 0.07), step(0.6, fract(key * 3.3))) * (0.65 + 0.35 * sin(inside.x * 42.0)), cloth * 0.75);
		fill = mix(fill, dark, glassy);
		vec3 seen_hole = mix(inner, fill, back);
		col = mix(col, seen_hole, hole);
		sun *= 1.0 - hole * (1.0 - glassy) * 0.35;
		// glass gives back the sky
		float glass = hole * back * glassy;
		vec3 pane_n = normalize(n + vec3(key - 0.5, 0.0, fract(key * 9.1) - 0.5) * 0.03);
		float edge_on = pow(1.0 - clamp(-dot(v, pane_n), 0.0, 1.0), 4.0);
		lit += sky_seen(reflect(v, pane_n), 0.05) * glass * (0.13 + 0.7 * edge_on);
		float evening = 1.0 - smoothstep(0.18, 0.40, to_sun.y);
		lit += vec3(1.15, 0.66, 0.28) * glass * step(0.45, fract(key * 5.7)) * evening * (0.45 + 0.75 * cloth);
		// shade from the roof's edge, longer when the sun is high
		float high = max(to_sun.y, 0.0) / max(dot(n, to_sun), 0.12);
		if (abs(face.x) < 0.5) sun *= smoothstep(-0.10, 0.10, (eave - 0.35 - at.y) - clamp(high * big.z * 0.055, 0.1, 2.2));
		col *= mix(0.62, 1.0, smoothstep(0.0, 0.9, eave - at.y + (abs(face.x) > 0.5 ? 0.9 : 0.0)));
		col *= mix(0.72, 1.0, smoothstep(0.0, 1.6, ground));
	}
	ALBEDO = shine(col, n, sun) + lit;
}
