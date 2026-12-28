// Shared by the ground, trees and sea so everything lines up.
#include "res://shaders/light.gdshaderinc"
uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D surface_map : filter_linear_mipmap, repeat_disable;
uniform sampler2D cover_map : filter_linear_mipmap, repeat_disable;     // road distance, farm, town, forest
uniform sampler2D shade_map : filter_linear_mipmap, repeat_disable;     // mountain shadows: morning, midday, dusk
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_pick = vec3(0.0, 1.0, 0.0);
uniform vec3 jet_at = vec3(0.0, -1000.0, 0.0);         // the player's jet, for its shadow
uniform float jet_big = 1.0;
uniform vec2 jet_side = vec2(1.0, 0.0);

const float MAP_CELL = 20.0;
const float MAP_SIZE = 2048.0;
const vec2 GRID_X = vec2(0.9394, 0.3429);      // streets and fields run along these lines
const vec2 GRID_Z = vec2(-0.3429, 0.9394);

vec2 map_uv(vec2 p) {
	return (p / MAP_CELL + MAP_SIZE * 0.5 + 0.5) / MAP_SIZE;
}

// 1 in full sun, 0 behind a mountain. Drifting clouds take away some light too.
float sunlight(vec2 p) {
	float hills = dot(textureLod(shade_map, map_uv(p), 0.0).rgb, sun_pick);
	float cloud = smoothstep(0.50, 0.64, textureLod(noise_map, p / 9500.0 + TIME * 0.0006, 0.0).r);
	return hills * (1.0 - cloud * 0.55);
}

// The soft shadow the player's jet throws on the ground: a body and two wings.
float jet_shadow(vec3 at) {
	float up = jet_at.y - at.y;
	vec2 d = at.xz - (jet_at.xz - to_sun.xz / max(to_sun.y, 0.1) * up);
	vec2 q = vec2(dot(d, jet_side), dot(d, vec2(-jet_side.y, jet_side.x))) / jet_big;
	float soft = 0.4 + up * 0.03;
	float body = max(abs(q.x) - 0.8, abs(q.y) - 7.0);
	float wing = max(abs(q.x) - 4.6, abs(q.y - 0.8) - 1.9 + abs(q.x) * 0.25);
	return (1.0 - smoothstep(-soft, soft, min(body, wing))) * (1.0 - smoothstep(60.0, 260.0, up)) * step(-3.0, up);
}
