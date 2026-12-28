// Where every tree stands. The far, simple trees and the near, detailed ones share this,
// so a tree keeps its place, size and colour when you fly up to it.
#include "res://shaders/land.gdshaderinc"
uniform vec2 eye;
uniform float tile = 1300.0;
uniform float leafy = 0.0;             // 0 pines, 1 round broadleaf trees
uniform vec2 near_at;                  // inside near_r of this place the detailed trees take over
uniform float near_r = 0.0;

// custom: place in the tile x, z, how readily it grows, size. Gives back x, ground, z, scale.
vec4 plant(vec4 custom, out vec3 paint) {
	// Each tree repeats every "tile" metres; this picks the copy nearest the camera.
	vec2 base = custom.xy * tile;
	vec2 p = base + tile * round((eye - base) / tile);
	vec4 cover = textureLod(cover_map, map_uv(p), 0.0);
	float h = textureLod(height_map, map_uv(p), 0.0).r;
	float tone = textureLod(noise_map, p / 610.0, 0.0).r;
	float edge = 1.0 - smoothstep(tile * 0.36, tile * 0.49, length(p - eye));
	// pines take over higher up, broadleaf trees keep the lowlands
	float pine = smoothstep(150.0, 420.0, h + (tone - 0.5) * 500.0);
	float mine = mix(max(pine, 0.12), 1.0 - pine, leafy);
	// a few lone trees stand in open grass, gardens and fields
	float lone = 0.035 * step(12.0, h) * step(h, 600.0) * step(0.15, cover.r) + cover.b * 0.25 * leafy * step(0.12, cover.r);
	vec2 tilt = textureLod(surface_map, map_uv(p), 0.0).rg * 2.0 - 1.0;
	lone *= step(dot(tilt, tilt), 0.35);                               // none on cliffs
	vec2 field = abs(p - vec2(-6780.0, 2500.0));
	lone *= step(560.0, field.x) + step(1750.0, field.y);
	float chance = max(cover.a, lone) * mine;
	float size = step(custom.z * 0.95 + 0.02, chance) * edge;
	size *= mix(0.65, 1.30, custom.w);
	vec3 pine_col = vec3(0.046, 0.078, 0.040);
	vec3 leaf_col = mix(vec3(0.078, 0.115, 0.036), vec3(0.115, 0.130, 0.048), fract(custom.w * 7.0));
	paint = mix(pine_col, leaf_col, leafy);
	return vec4(p.x, h - 0.5, p.y, size);
}
