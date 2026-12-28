shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "res://shaders/land.gdshaderinc"
// Walls, sandbags, crates and everything else soldiers hide behind. The vertex colour is the paint.
// UV.x says what it is: 0 painted metal, 1 concrete, 2 planks, 3 sacks, 4 plaster over bricks. UV2: metres along and across it.
varying vec3 at;
varying vec3 way;
varying float stuff;
varying vec2 on;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	way = mat3(MODEL_MATRIX) * NORMAL;
	stuff = UV.x;
	on = UV2;
}

void fragment() {
	vec3 n = normalize(way);
	vec2 side = abs(n.y) > 0.7 ? at.xz : vec2(at.x * abs(n.z) + at.z * abs(n.x), at.y);
	int kind = int(stuff + 0.5);
	float big = texture(noise_map, side * 0.17).r;
	float mid = texture(noise_map, side * 0.9 + 0.3).r;
	float fine = texture(noise_map, side * 4.1).r;
	float along = texture(noise_map, on * vec2(0.9, 14.0)).r;               // long thin marks: grain, scratches, cloth
	float gap = length(at - CAMERA_POSITION_WORLD);
	float close = 1.0 - smoothstep(14.0, 40.0, gap);
	float above = at.y - textureLod(height_map, map_uv(at.xz), 0.0).r;
	vec3 col = COLOR.rgb;
	float bump = 0.45;
	float dark = 1.0;
	if (kind == 2) {                       // planks with gaps between them, nails, grain and knots
		float row = on.y / 0.145;
		float q = fract(row);
		float board = fract(sin(floor(row) * 78.2 + floor(on.x * 0.4) * 3.1) * 437.5);
		dark = mix(1.0, smoothstep(0.0, 0.05, q) * smoothstep(1.0, 0.95, q) * 0.8 + 0.2, close);
		col *= 0.62 + board * 0.40 + along * 0.55 - 0.10;
		col = mix(col, col * vec3(0.45, 0.40, 0.38), smoothstep(0.60, 0.68, along) * 0.7);
		col = mix(col, vec3(dot(col, vec3(0.4))) * 1.15, 0.35 * big);          // greyed by the weather
	} else if (kind == 3) {                // sacks: coarse weave, a seam at each end, sunk edges
		float weave = sin(on.x * 520.0) * sin(on.y * 520.0);
		col *= 0.60 + fine * 0.35 + mid * 0.30 + weave * 0.16 * (1.0 - smoothstep(3.0, 9.0, gap));
		float end = abs(on.x);
		dark = mix(1.0, 0.62, smoothstep(0.26, 0.33, end)) * mix(1.0, 0.50, smoothstep(0.07, 0.135, abs(on.y)));
		dark *= 1.0 - 0.25 * smoothstep(0.012, 0.004, abs(end - 0.235)) * close;
		bump = 0.75;
	} else if (kind == 1 || kind == 4) {
		col *= 0.50 + big * 0.35 + mid * 0.22 + fine * 0.18;
		float crack = smoothstep(0.012, 0.003, abs(texture(noise_map, side * 0.23 + 0.11).r - 0.52)) * smoothstep(0.45, 0.60, mid);
		dark = 1.0 - crack * 0.55 * close;
		dark *= 1.0 - smoothstep(0.66, 0.72, fine) * 0.35 * close;             // small holes
		float run = texture(noise_map, vec2(side.x * 1.7, side.y * 0.10)).r;      // rain marks
		col *= 0.80 + 0.35 * run;
		if (kind == 4) {                   // plaster has fallen off in places
			float open = smoothstep(0.605, 0.618, big * 0.62 + mid * 0.38 + (0.6 - clamp(above, 0.0, 2.4) * 0.25) * 0.10);
			vec2 b = side / vec2(0.24, 0.078);
			b.x += 0.5 * mod(floor(b.y), 2.0);
			vec2 f = fract(b);
			float mortar = max(max(smoothstep(0.07, 0.02, f.x), smoothstep(0.93, 0.98, f.x)), max(smoothstep(0.16, 0.06, f.y), smoothstep(0.84, 0.94, f.y)));
			float each = fract(sin(dot(floor(b), vec2(12.9, 78.2))) * 43758.5);
			vec3 brick = mix(vec3(0.150, 0.108, 0.086) * (0.70 + each * 0.6) * (0.7 + fine * 0.6), vec3(0.17, 0.16, 0.14) * (0.7 + fine * 0.4), mix(0.3, mortar, close));
			col = mix(col, brick, open);
			dark *= 1.0 - 0.45 * open * (1.0 - smoothstep(0.618, 0.645, big * 0.62 + mid * 0.38 + 0.03));      // shadow at the broken edge
		}
	} else {
		col *= 0.55 + big * 0.45 + mid * 0.25 + fine * 0.22;
		col = mix(col, vec3(0.115, 0.050, 0.024) * (0.6 + fine), smoothstep(0.60, 0.70, mid * 0.6 + big * 0.4) * 0.75);      // rust
		col *= 1.0 - smoothstep(0.62, 0.68, along) * 0.25;
		bump = 0.25;
	}
	col = mix(col, vec3(0.105, 0.085, 0.058), (1.0 - smoothstep(0.0, 0.55, above + (mid - 0.5) * 0.5)) * 0.65 * step(-1.0, above));      // mud splashed up from below
	n = normalize(n + (vec3(mid, fine, big) - 0.5) * bump);
	float low = mix(0.62, 1.0, smoothstep(0.0, 0.9, above));                // less light near the ground
	ALBEDO = shine(col, n, sunlight(at.xz)) * low * dark;
}
