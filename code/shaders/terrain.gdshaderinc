#include "res://shaders/land.gdshaderinc"
uniform sampler2D rock_map : filter_linear_mipmap, repeat_enable;      // ridged fractal rock: slope and height
uniform float cell = 20.0;
uniform float half_cells = 48.0;
uniform vec2 eye;
varying vec3 wpos;

void vertex() {
	vec2 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	// slide odd vertices onto the coarser grid near the ring edge: no cracks
	vec2 d = abs(p - eye) / (half_cells * cell);
	float m = smoothstep(0.6, 0.92, max(d.x, d.y));
	vec2 odd = fract(p / (2.0 * cell) + 0.0001) * 2.0 * cell;
	p -= odd * m;
	float h = textureLod(height_map, map_uv(p), 0.0).r;
	wpos = vec3(p.x, h, p.y);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wpos, 1.0)).xyz;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

float band(float x, float half_width, float aa) {
	return 1.0 - smoothstep(half_width - aa, half_width + aa, abs(x));
}

vec3 airfield(vec3 col, vec2 p, vec2 aa, float grain) {
	vec2 r = p - vec2(-7000.0, 2500.0);
	float strip = band(r.x, 24.0, aa.x) * band(r.y, 1400.0, aa.y);
	float taxi = band(r.x - 180.0, 11.0, aa.x) * band(r.y, 1400.0, aa.y);
	for (int i = -1; i <= 1; i++) {
		taxi = max(taxi, band(r.x - 95.0, 90.0, aa.x) * band(r.y - float(i) * 1330.0, 12.0, aa.y));
	}
	float apron = band(r.x - 285.0, 105.0, aa.x) * band(r.y, 330.0, aa.y);
	vec3 asphalt = vec3(0.085, 0.087, 0.092) * (0.75 + grain * 0.5);
	vec3 concrete = vec3(0.23, 0.225, 0.21) * (0.8 + grain * 0.4);
	float seams = max(band(fract(r.x / 15.0) - 0.5, 0.008, aa.x / 15.0), band(fract(r.y / 15.0) - 0.5, 0.008, aa.y / 15.0));
	concrete *= 1.0 - seams * 0.4;
	col = mix(col, concrete, apron);
	col = mix(col, asphalt * 1.35, taxi * (1.0 - apron));
	col = mix(col, vec3(0.55, 0.38, 0.03), max(taxi, apron * 0.0) * band(r.x - 180.0, 0.15, aa.x) * 0.8);
	// tyre marks in the landing zones
	float rubber = band(r.x, 7.0, 4.0) * smoothstep(1380.0, 1150.0, abs(r.y)) * smoothstep(650.0, 1000.0, abs(r.y));
	asphalt *= 1.0 - rubber * 0.55;
	col = mix(col, asphalt, strip);
	float ay = abs(r.y);
	float paint = band(r.x, 0.45, aa.x) * step(fract(r.y / 60.0), 0.6) * step(ay, 1300.0);
	paint = max(paint, band(abs(r.x) - 22.0, 0.45, aa.x) * step(ay, 1395.0));
	paint = max(paint, step(1340.0, ay) * step(ay, 1375.0) * step(abs(r.x), 20.0) * step(1.5, abs(r.x)) * band(fract(r.x / 3.6) - 0.5, 0.25, aa.x / 3.6));
	paint = max(paint, band(abs(r.x) - 9.0, 3.0, aa.x) * band(ay - 1050.0, 23.0, aa.y));
	col = mix(col, vec3(0.62) * (0.7 + grain * 0.4), paint * strip * 0.9);
	return col;
}

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

// Fields of crops and ploughed earth with hedges between them.
vec3 farmland(vec2 p, float wide, float dist, inout float hedge) {
	vec2 g = vec2(dot(p, GRID_X), dot(p, GRID_Z)) + (wide - 0.5) * 60.0;
	float row = floor(g.y / 190.0);
	g.x += hash(vec2(row, 3.0)) * 300.0;
	vec2 id = vec2(floor(g.x / 310.0), row);
	vec2 edge = min(fract(g / vec2(310.0, 190.0)), 1.0 - fract(g / vec2(310.0, 190.0))) * vec2(310.0, 190.0);
	float kind = hash(id);
	vec3 col = mix(vec3(0.085, 0.125, 0.035), vec3(0.135, 0.165, 0.055), hash(id + 7.0));
	if (kind < 0.24) col = vec3(0.290, 0.235, 0.095);          // ripe wheat
	else if (kind < 0.40) col = vec3(0.135, 0.098, 0.066);     // ploughed
	else if (kind < 0.50) col = vec3(0.215, 0.225, 0.080);     // cut hay
	float lines = sin((kind > 0.5 ? g.x : g.y) * 1.4) * (1.0 - smoothstep(250.0, 900.0, dist));
	hedge = 1.0 - smoothstep(2.5, 6.0, min(edge.x, edge.y));
	return col * (1.0 + lines * 0.10);
}

void fragment() {
	vec2 p = wpos.xz;
	vec4 s = texture(surface_map, map_uv(p));
	vec4 cover = texture(cover_map, map_uv(p));
	vec3 n = vec3(s.r * 2.0 - 1.0, 0.0, s.g * 2.0 - 1.0);
	n.y = sqrt(max(1.0 - n.x * n.x - n.z * n.z, 0.05));
	float dist = length(VERTEX);
	float wide = texture(noise_map, p / 610.0).r;
	float mid = texture(noise_map, p / 83.0).r;
	float fine = mix(texture(noise_map, p / 9.0).r, 0.5, smoothstep(300.0, 1500.0, dist));
	float grain = mid * 0.55 + fine * 0.45;
	float h = wpos.y;
	// Every lookup happens out here: inside "if" blocks they make graphics drivers choke.
	float crown = texture(noise_map, p / 41.0).r * 0.6 + fine * 0.4;
	float strata = texture(noise_map, vec2(h / 170.0, (p.x + p.y) / 2400.0)).r;
	float slope_x = texture(noise_map, (p + vec2(1.5, 0.0)) / 83.0).r - mid;
	float slope_z = texture(noise_map, (p + vec2(0.0, 1.5)) / 83.0).r - mid;
	vec3 crag = texture(rock_map, p / 760.0).rgb;
	// on cliffs the rock is laid on from the side, or it would be stretched from top to bottom
	float cliff = smoothstep(0.60, 0.34, n.y);
	vec3 face = mix(texture(rock_map, vec2(p.x / 900.0, h / 190.0)).rgb, texture(rock_map, vec2(p.y / 900.0, h / 190.0)).rgb, smoothstep(0.35, 0.65, abs(n.x) / (abs(n.x) + abs(n.z) + 0.001)));
	crag = mix(crag, face, cliff);
	grain = mix(grain, 0.30 + face.b * 0.45, cliff);
#ifdef FINE
	vec3 crack = texture(rock_map, p.yx / 131.0).rgb;
#else
	vec3 crack = vec3(0.502, 0.502, crag.b);
#endif
	float road = cover.r * 80.0;
	float road_blur = fwidth(road) + 0.15;
	vec2 pixel = fwidth(p) * 0.7 + 0.02;

	vec3 grass = mix(vec3(0.078, 0.108, 0.038), vec3(0.175, 0.165, 0.078), clamp(s.a * 1.3 - 0.25 + (wide - 0.5) * 1.1, 0.0, 1.0));
	vec3 alpine = vec3(0.145, 0.132, 0.085);
	vec3 col = mix(grass, alpine, smoothstep(420.0, 950.0, h + (wide - 0.5) * 400.0));
	float bump = (1.0 - smoothstep(200.0, 3000.0, dist)) * 0.25;
	if (cover.g > 0.02) {
		float hedge = 0.0;
		vec3 crop = farmland(p, wide, dist, hedge);
		crop = mix(crop, vec3(0.036, 0.055, 0.022), hedge * 0.85);
		col = mix(col, crop, smoothstep(0.35, 0.65, cover.g));
	}
	// tree tops: bright crowns with dark gaps between
	float forest = smoothstep(0.35, 0.65, cover.a + (mid - 0.5) * 0.5);
	if (forest > 0.0) {
		vec3 leaves = mix(vec3(0.056, 0.084, 0.030), vec3(0.038, 0.062, 0.034), smoothstep(150.0, 420.0, h + (wide - 0.5) * 300.0));
		leaves = mix(leaves, leaves * vec3(1.7, 1.45, 1.1), smoothstep(0.35, 0.75, wide) * 0.6);
		col = mix(col, leaves * (0.35 + crown * 1.5), forest);
		bump = mix(bump, (1.0 - smoothstep(1500.0, 7000.0, dist)) * 0.9, forest);
	}
	float bare = smoothstep(0.86, 0.70, n.y + (mid - 0.5) * 0.25);
	bare = max(bare, smoothstep(850.0, 1350.0, h + (wide - 0.5) * 500.0) * 0.75);
	if (bare > 0.0) {
		vec3 rock = mix(vec3(0.120, 0.110, 0.102), vec3(0.265, 0.245, 0.220), strata * 0.7 + fine * 0.3);
		float relief = crag.b * 0.6 + crack.b * 0.4;
		rock *= mix(vec3(1.0), vec3(1.30, 1.04, 0.82), cliff * smoothstep(900.0, 500.0, h)) * mix(0.45 + relief * 1.15, 0.72 + relief * 0.75, cliff);
		col = mix(col, rock, bare);
		bump += bare * 0.4;
	}
	float snow = smoothstep(1020.0, 1230.0, h + (wide - 0.5) * 520.0 + (n.z * -160.0)) * smoothstep(0.60, 0.76, n.y + (mid - 0.5) * 0.15);
	col = mix(col, vec3(0.80, 0.83, 0.88), snow);
	vec3 sand = mix(vec3(0.20, 0.17, 0.125), vec3(0.36, 0.315, 0.235), smoothstep(1.0, 6.0, h));
	col = mix(sand, col, smoothstep(3.0, 11.0, h + (mid - 0.5) * 6.0));
	if (cover.b > 0.02) {
		// yards and gardens, with streets every block
		vec2 g = vec2(dot(p, GRID_X), dot(p, GRID_Z));
		vec2 block = abs(fract(g / vec2(96.0, 64.0)) - 0.5) * vec2(96.0, 64.0);
		float street = smoothstep(43.2, 44.4, block.x) + smoothstep(27.2, 28.4, block.y);
		vec3 yard = mix(vec3(0.090, 0.115, 0.050), vec3(0.185, 0.170, 0.140), smoothstep(0.42, 0.58, mid * 0.5 + hash(floor(g / vec2(16.0, 15.0))) * 0.5));
		yard = mix(yard, vec3(0.115, 0.115, 0.118), clamp(street, 0.0, 1.0));
		col = mix(col, yard, smoothstep(0.3, 0.7, cover.b));
	}
	col *= mix(1.0, 0.55 + grain * 0.9, 1.0 - snow * 0.75);
	col *= mix(0.70, 1.12, smoothstep(0.25, 0.7, s.b));
	if (road < 14.0 && h > 2.0) {
		float w = road_blur;
		float tar = 1.0 - smoothstep(4.2 - w, 4.2 + w, road);
		float verge = 1.0 - smoothstep(4.0, 8.0, road);
		col = mix(col, vec3(0.20, 0.175, 0.13), verge * 0.6);
		col = mix(col, vec3(0.105, 0.105, 0.110) * (0.8 + grain * 0.4), tar);
		col = mix(col, vec3(0.5), (1.0 - smoothstep(0.12, 0.12 + w, road)) * 0.6 * (1.0 - smoothstep(200.0, 700.0, dist)));
	}
	if (abs(p.x + 6800.0) < 420.0 && abs(p.y - 2500.0) < 1450.0) {
		col = airfield(col, p, pixel, grain);
		bump = 0.05;
	}
	// small bumps so nearby ground is not flat-lit
	n.x += slope_x * -5.0 * bump;
	n.z += slope_z * -5.0 * bump;
	vec2 rocky = (crag.rg - 0.502) * 5.5 + (crack.gr - 0.502) * 4.0 * (1.0 - smoothstep(1500.0, 6000.0, dist));
	n.xz -= rocky * bare * (0.35 + 0.65 * (1.0 - snow)) * n.y;
	float sun = sunlight(p) * (1.0 - jet_shadow(wpos) * 0.85);
	ALBEDO = shine(col, normalize(n), sun);
}
