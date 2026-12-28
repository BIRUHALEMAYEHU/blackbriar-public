shader_type spatial;
render_mode cull_back, unshaded, shadows_disabled;
#include "res://shaders/land.gdshaderinc"
// People. INSTANCE_CUSTOM: where in the walk, clothes, metres walked up and down, what kind (see People).
// The land's height is looked up on the way, so nobody floats or sinks.
uniform float on_land = 1.0;           // 0 when the program places them itself
varying vec3 tint;

float pick(float x, float k) {
	return fract(sin(x * 91.7 + k * 37.3) * 4375.5);
}

vec3 turn_x(vec3 p, float pivot, float a) {
	p.y -= pivot;
	return vec3(p.x, p.y * cos(a) - p.z * sin(a) + pivot, p.y * sin(a) + p.z * cos(a));
}

void vertex() {
	float kind = INSTANCE_CUSTOM.w;
	float who = INSTANCE_CUSTOM.y;
	float len = INSTANCE_CUSTOM.z;
	bool running = kind > 2.5 && kind < 3.5;
	bool waving = kind > 3.5;
	float moving = running || len > 0.5 ? 1.0 : 0.0;
	float pace = running ? 11.0 : 6.5;
	float beat = TIME * pace + INSTANCE_CUSTOM.x * 40.0;
	int limb = int(UV.x + 0.5);
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	float swing = sin(beat) * (running ? 0.85 : 0.5) * moving;
	if (limb == 1) p = turn_x(p, 0.88, swing);
	if (limb == 2) p = turn_x(p, 0.88, -swing);
	if (limb == 3) p = turn_x(p, 1.44, -swing * 0.8);
	if (limb == 4) p = turn_x(p, 1.44, waving ? 2.7 : swing * 0.8);
	if (limb == 4 && waving) p.x += (p.y - 1.44) * (0.25 + 0.45 * sin(TIME * 5.0 + INSTANCE_CUSTOM.x * 6.0));
	p.y += abs(cos(beat)) * 0.03 * moving;
	// up and down the street
	if (len > 0.5) {
		float t = fract(TIME * 0.7 / len + INSTANCE_CUSTOM.x) * 2.0;
		float back = step(1.0, t);
		if (back > 0.5) {
			p.xz = -p.xz;
			n.xz = -n.xz;
		}
		p.z -= mix(t, 2.0 - t, back) * len;
	}
	vec4 world = MODEL_MATRIX * vec4(p, 1.0);
	if (on_land > 0.5) {
		vec2 base = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xz;
		vec2 feet = len > 0.5 ? world.xz : base;
		world.y += textureLod(height_map, map_uv(feet), 0.0).r - textureLod(height_map, map_uv(base), 0.0).r;
	}
	VERTEX = (inverse(MODEL_MATRIX) * world).xyz;
	vec3 skin = mix(vec3(0.42, 0.26, 0.18), vec3(0.09, 0.05, 0.03), pick(who, 1.0));
	vec3 shirt = 0.06 + 0.42 * vec3(pick(who, 2.0), pick(who, 3.0), pick(who, 4.0));
	vec3 legs = mix(vec3(0.03, 0.04, 0.08), vec3(0.16, 0.13, 0.09), pick(who, 5.0));
	vec3 hair = mix(vec3(0.02, 0.015, 0.01), vec3(0.20, 0.12, 0.05), pick(who, 6.0));
	if (kind > 0.5 && kind < 1.5 || waving) {      // airfield crew: bright vests
		shirt = who < 0.6 ? vec3(0.62, 0.70, 0.04) : (who < 0.8 ? vec3(0.75, 0.22, 0.02) : vec3(0.10, 0.13, 0.08));
		legs = vec3(0.06, 0.08, 0.06);
		hair = vec3(0.45, 0.45, 0.42);
	} else if (kind > 1.5) {                        // soldiers
		shirt = vec3(0.11, 0.12, 0.06);
		legs = vec3(0.09, 0.095, 0.05);
		hair = vec3(0.07, 0.08, 0.04);
	}
	tint = UV.y < 0.15 ? skin : (UV.y < 0.45 ? shirt : (UV.y < 0.75 ? legs : hair));
	tint = shine(tint, normalize(mat3(MODEL_MATRIX) * n), on_land > 0.5 ? sunlight(world.xz) : 1.0);
}

void fragment() {
	ALBEDO = tint;
}
