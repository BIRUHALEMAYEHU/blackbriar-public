shader_type spatial;
render_mode unshaded, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
// Houses more than CHANGE metres away: only colour, windows and the light. building.gdshader draws the near ones.
const float CHANGE = 260.0;
varying vec3 at;
varying vec3 face;
varying vec3 way;
varying flat vec3 wall;
varying flat vec3 roof;
varying flat float glass;
varying flat float seed;
varying float seen;

void vertex() {
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	float gap = length(MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD);
	at = VERTEX * size;
	face = NORMAL;
	way = normalize(mat3(MODEL_MATRIX) * (NORMAL / (size * size)));
	float t = INSTANCE_CUSTOM.x;
	seed = INSTANCE_CUSTOM.w;
	bool shed = INSTANCE_CUSTOM.z > 0.5;
	roof = shed ? vec3(0.23, 0.225, 0.21) : mix(vec3(0.155, 0.080, 0.060), vec3(0.085, 0.084, 0.090), step(0.6, INSTANCE_CUSTOM.y));
	wall = shed ? mix(vec3(0.20, 0.22, 0.22), vec3(0.24, 0.07, 0.045), step(0.6, t)) : (t < 0.30 ? vec3(0.34, 0.30, 0.24) : (t < 0.58 ? vec3(0.18, 0.11, 0.085) : (t < 0.80 ? vec3(0.38, 0.365, 0.33) : (seed < 0.35 ? vec3(0.34, 0.35, 0.34) : (seed < 0.7 ? vec3(0.125, 0.17, 0.20) : vec3(0.165, 0.060, 0.048))))));
	wall *= 0.88 + seed * 0.24;
	roof *= 0.85 + seed * 0.3;
	glass = shed ? 0.0 : 1.0;
	seen = 1.0 - smoothstep(700.0, 1800.0, gap);
	if (gap < CHANGE) VERTEX = vec3(0.0);
}

float pick(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7)) + seed * 91.7) * 43758.5453);
}

void fragment() {
	float side = abs(face.x) > abs(face.z) ? at.z : at.x;
	vec2 g = vec2(side / 3.0, (at.y - 0.85) / 2.65);
	vec2 f = abs(fract(g) - 0.5);
	float pane = step(f.x, 0.19) * step(f.y, 0.26) * (1.0 - UV.x) * glass * seen;
	vec3 col = mix(wall, roof, UV.x);
	col = mix(col, vec3(0.03, 0.037, 0.045), pane * 0.85);
	col *= mix(1.0, 0.72, (1.0 - smoothstep(0.0, 1.6, at.y - 0.8)) * (1.0 - UV.x));
	float evening = 1.0 - smoothstep(0.18, 0.40, to_sun.y);
	ALBEDO = shine(col, normalize(way), 1.0) + vec3(1.1, 0.66, 0.29) * pane * step(0.5, pick(floor(g) + face.xz)) * evening;
}
