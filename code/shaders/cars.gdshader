shader_type spatial;
render_mode cull_back, unshaded, shadows_disabled;
#include "res://shaders/land.gdshaderinc"
#include "res://shaders/pbr.gdshaderinc"
// Traffic. Each car drives along one street of the town grid for ever; the streets repeat every
// AREA metres around the eye, and cars show only where there really is a town.
// INSTANCE_CUSTOM: which street, where along it, speed, colour. UV.x: 0 paint, 1 glass, 2 rubber, 3 front lamp, 4 back lamp.
uniform vec2 eye;
const float AREA = 768.0;
varying vec3 paint;
varying vec3 way;
varying vec3 look;

void vertex() {
	float turn = float(INSTANCE_ID % 2);           // along the grid's x or its z
	float dir = float((INSTANCE_ID / 2) % 2) * 2.0 - 1.0;
	float line = turn < 0.5 ? floor(INSTANCE_CUSTOM.x * 12.0) * 64.0 : floor(INSTANCE_CUSTOM.x * 8.0) * 96.0;
	float along = INSTANCE_CUSTOM.y * AREA + TIME * dir * (8.0 + INSTANCE_CUSTOM.z * 6.0);
	vec2 g = turn < 0.5 ? vec2(along, line + dir * 1.9) : vec2(line - dir * 1.9, along);
	vec2 here = vec2(dot(eye, GRID_X), dot(eye, GRID_Z));
	g += AREA * round((here - g) / AREA);
	vec2 p = GRID_X * g.x + GRID_Z * g.y;
	float h = textureLod(height_map, map_uv(p), 0.0).r;
	float town = textureLod(cover_map, map_uv(p), 0.0).b;
	float show = step(0.62, town) * step(4.0, h) * (1.0 - smoothstep(330.0, 380.0, length(p - eye)));
	vec2 fwd = (turn < 0.5 ? GRID_X : GRID_Z) * dir;
	vec2 right = vec2(-fwd.y, fwd.x);
	vec2 q = right * VERTEX.x - fwd * VERTEX.z;
	float slope = textureLod(height_map, map_uv(p + fwd * 4.0), 0.0).r - textureLod(height_map, map_uv(p - fwd * 4.0), 0.0).r;
	VERTEX = vec3(p.x, h + 0.12, p.y) + vec3(q.x, VERTEX.y - VERTEX.z * slope / 8.0, q.y) * show;
	way = vec3(right.x * NORMAL.x - fwd.x * NORMAL.z, NORMAL.y, right.y * NORMAL.x - fwd.y * NORMAL.z);
	look = VERTEX - CAMERA_POSITION_WORLD;
	float c = INSTANCE_CUSTOM.w;
	paint = c < 0.25 ? vec3(0.55) : (c < 0.45 ? vec3(0.03) : (c < 0.62 ? vec3(0.20, 0.21, 0.22) : (c < 0.76 ? vec3(0.28, 0.02, 0.015) : (c < 0.9 ? vec3(0.02, 0.06, 0.20) : vec3(0.40, 0.30, 0.03)))));
}

void fragment() {
	vec3 col = UV.x < 0.5 ? paint : vec3(0.015);
	float rough = UV.x < 1.5 ? 0.22 : 0.9;
	float evening = 1.0 - smoothstep(0.18, 0.40, to_sun.y);
	ALBEDO = surface(col, normalize(way), normalize(look), rough, 0.0, 1.0);
	if (UV.x > 3.5) ALBEDO = vec3(0.35 + evening, 0.01, 0.01);
	else if (UV.x > 2.5) ALBEDO = vec3(0.6) + vec3(2.0, 1.8, 1.4) * evening;
}
