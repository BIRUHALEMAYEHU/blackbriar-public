// The sea. Its waves come from a real wind-wave spectrum, baked as a loop by tools/bake_effects.gd.
// With REFLECTIONS set, the water also mirrors what is on screen: mountains, shores and jets.
#include "res://shaders/land.gdshaderinc"
uniform sampler2DArray sea_waves : filter_linear_mipmap, repeat_enable;
#ifdef REFLECTIONS
uniform sampler2D screen : source_color, hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D deep : hint_depth_texture, repeat_disable, filter_nearest;
#endif
const float PATCH = 220.0;
varying vec3 wpos;
varying float shore;

// height, slope x, slope z, folding
vec4 waves(vec2 p, float size, float lod) {
	float f = fract(TIME / 12.0 * (size < PATCH ? 1.0 : 0.5)) * 32.0;
	float a = floor(f);
	vec2 u = p / size;
	vec4 w = mix(textureLod(sea_waves, vec3(u, a), lod), textureLod(sea_waves, vec3(u, mod(a + 1.0, 32.0)), lod), f - a) - 0.5;
	return w * vec4(6.0, 2.0, 2.0, 3.0);
}

void vertex() {
	vec2 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	float dist = length(p - CAMERA_POSITION_WORLD.xz);
	float depth = -textureLod(height_map, map_uv(p), 0.0).r;
	shore = smoothstep(0.0, 14.0, depth);
	// real ups and downs close by. Farther out the ripples in the light are enough
	float lift = waves(p, PATCH, clamp(dist / 160.0, 0.0, 5.0)).r * (1.0 - smoothstep(500.0, 1800.0, dist)) * shore;
	wpos = vec3(p.x, lift * 1.4, p.y);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wpos, 1.0)).xyz;
}

#ifdef REFLECTIONS
float seen_depth(vec2 uv, mat4 back) {
	vec4 v = back * vec4(uv * 2.0 - 1.0, textureLod(deep, uv, 0.0).r * 2.0 - 1.0, 1.0);
	return v.z / v.w;
}
#endif

void fragment() {
	vec2 p = wpos.xz;
	float dist = length(VERTEX);
	vec2 px = fwidth(p);
	float spread = max(px.x, px.y);
	vec4 big = waves(p + 37.0, 811.0, max(log2(spread * 128.0 / 811.0), 0.0));
	vec4 mid = waves(p, PATCH, max(log2(spread * 128.0 / PATCH), 0.0));
	vec4 small = waves(p.yx * 1.0 + 9.0, 41.0, max(log2(spread * 128.0 / 41.0), 0.0));
	float calm = mix(0.35, 1.0, shore);
	vec2 tilt = (big.gb * 0.40 + mid.gb * 0.75 + small.gb * 0.50) * calm;
	vec3 n = normalize(vec3(-tilt.x, 1.0, -tilt.y));
	float depth = -textureLod(height_map, map_uv(p), 0.0).r;
	float wind = texture(noise_map, p / 3700.0 + TIME * 0.0008).r;
	vec3 col = mix(vec3(0.040, 0.125, 0.120), vec3(0.014, 0.050, 0.072), smoothstep(0.0, 40.0, depth));
	// light passes through the tops of the waves
	col += vec3(0.004, 0.030, 0.026) * clamp(mid.r + big.r * 0.5, 0.0, 1.5) * (1.0 - smoothstep(400.0, 2500.0, dist));
	col *= 0.8 + wind * 0.5;
	float surf = texture(noise_map, p / 60.0 + vec2(TIME * 0.01)).r;
	float foam = smoothstep(3.0, 0.0, depth + (surf - 0.42) * 9.0) * 0.7;
	float fold = smoothstep(0.42, 0.95, mid.a + small.a * 0.35 + (wind - 0.5) * 1.1) * smoothstep(15.0, 40.0, depth);
	foam = max(foam, fold * smoothstep(0.30, 0.62, surf) * 0.75 * (1.0 - smoothstep(900.0, 4000.0, dist)));
	vec3 look = normalize(wpos - CAMERA_POSITION_WORLD);
	vec3 r = reflect(look, n);
	r.y = abs(r.y);
	float rough = mix(0.10, 0.30, smoothstep(300.0, 6000.0, dist)) + wind * 0.06;
	float edge_on = 0.02 + 0.98 * pow(1.0 - max(dot(-look, n), 0.0), 5.0) * (1.0 - rough);
	vec3 sky = mix(sky_low, sky_top, 1.0 - pow(1.0 - min(r.y + rough * 0.4, 1.0), 2.6));
#ifdef REFLECTIONS
	// follow the mirrored ray across the screen until it goes behind something
	vec3 flat_n = normalize(mix(n, vec3(0.0, 1.0, 0.0), 0.72));
	vec3 ray = normalize((VIEW_MATRIX * vec4(reflect(look, flat_n), 0.0)).xyz);
	float reach = 3.0 + dist * 0.03;
	float before = 0.0;
	float found = 0.0;
	vec2 spot = vec2(0.0);
	mat4 back = INV_PROJECTION_MATRIX;
	mat4 forth = PROJECTION_MATRIX;
	for (int i = 0; i < 18; i++) {
		vec3 at = VERTEX + ray * reach;
		vec4 c = forth * vec4(at, 1.0);
		vec2 uv = c.xy / c.w * 0.5 + 0.5;
		if (at.z > -0.5 || uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) break;
		float there = seen_depth(uv, back);
		float gap = there - at.z;
		if (gap > 0.0 && gap < (reach - before) * 2.0 + 4.0) {
			float low = before;
			float high = reach;
			for (int k = 0; k < 4; k++) {      // close in on the exact place
				float half_way = (low + high) * 0.5;
				vec3 q = VERTEX + ray * half_way;
				vec4 e = forth * vec4(q, 1.0);
				uv = e.xy / e.w * 0.5 + 0.5;
				if (seen_depth(uv, back) > q.z) high = half_way; else low = half_way;
			}
			spot = uv;
			vec2 rim = smoothstep(vec2(0.0), vec2(0.08), uv) * smoothstep(vec2(0.0), vec2(0.08), 1.0 - uv);
			found = rim.x * rim.y;
			break;
		}
		before = reach;
		reach *= 1.42;
	}
	sky = mix(sky, textureLod(screen, spot + tilt * 0.012, 1.0 + rough * 3.0).rgb, found);
	edge_on = max(edge_on, found * 0.10);
#endif
	float sun = sunlight(p);
	float glint = pow(max(dot(normalize(vec3(r.x, r.y + 0.02, r.z)), to_sun), 0.0), mix(420.0, 60.0, rough * 2.5));
	vec3 water = shine(col, vec3(0.0, 1.0, 0.0), sun) + sky * edge_on + sun_colour * glint * sun * mix(1.4, 0.35, rough * 2.5);
	ALBEDO = mix(water, shine(vec3(0.60, 0.64, 0.65), vec3(0.0, 1.0, 0.0), sun), foam);
}
