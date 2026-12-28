shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;
#include "res://shaders/land.gdshaderinc"
// Tufts of grass around the eye when it is close to the ground. INSTANCE_CUSTOM: place x, z, height, tone.
uniform vec2 eye;
uniform float height = 1.0;
uniform float area = 72.0;             // metres across
varying vec3 tint;

void vertex() {
	vec2 base = INSTANCE_CUSTOM.xy * area;
	vec2 p = base + area * round((eye - base) / area);
	vec4 cover = textureLod(cover_map, map_uv(p), 0.0);
	vec4 s = textureLod(surface_map, map_uv(p), 0.0);
	float h = textureLod(height_map, map_uv(p), 0.0).r;
	float wide = textureLod(noise_map, p / 610.0, 0.0).r;
	float grows = step(9.0, h) * step(h, 900.0) * step(0.12, cover.r) * step(cover.b, 0.4);
	vec2 r = p - vec2(-7000.0, 2500.0);
	float ay = abs(r.y);
	float tar = step(abs(r.x), 26.0) * step(ay, 1404.0) + step(abs(r.x - 180.0), 13.0) * step(ay, 1404.0) + step(abs(r.x - 285.0), 107.0) * step(ay, 333.0);
	tar += step(abs(r.x - 95.0), 92.0) * (step(ay, 14.0) + step(abs(ay - 1330.0), 14.0));
	grows *= 1.0 - min(tar, 1.0);
	grows *= (1.0 - smoothstep(area * 0.36, area * 0.49, length(p - eye)));
	float tall = height * (0.5 + INSTANCE_CUSTOM.z) * mix(1.0, 0.45, step(abs(r.x - 160.0), 300.0) * step(ay, 1600.0));     // mown around the airfield
	vec3 v = VERTEX * vec3(1.0, tall, 1.0);
	float gust = textureLod(noise_map, p / 90.0 + TIME * 0.05, 0.0).r;
	v.xz += vec2(0.25, 0.12) * VERTEX.y * VERTEX.y * (gust + 0.25 * sin(TIME * 5.0 + INSTANCE_CUSTOM.x * 90.0));
	vec3 grass = mix(vec3(0.078, 0.108, 0.038), vec3(0.175, 0.165, 0.078), clamp(s.a * 1.3 - 0.25 + (wide - 0.5) * 1.1, 0.0, 1.0));
	grass *= mix(0.75, 1.35, INSTANCE_CUSTOM.w) * mix(0.55, 1.35, clamp(VERTEX.y * 1.6, 0.0, 1.0)) * 1.25;
	tint = shine(grass, vec3(0.0, 1.0, 0.0), sunlight(p));
	VERTEX = v * grows + vec3(p.x, h - 0.03, p.y);
}

void fragment() {
	ALBEDO = tint;
}
