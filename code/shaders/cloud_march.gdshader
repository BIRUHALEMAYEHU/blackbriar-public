shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Volumetric clouds. For every point of a small picture a ray walks through the cloud layer, adding up
// how thick it is and how much sun gets in. cloud_sheet.gdshader then lays the picture over the world.
// Out: brightness and distance, both times cover, and cover.
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler3D billows : filter_linear, repeat_enable;
uniform vec3 eye;
uniform vec3 right;                    // these three span the camera's view
uniform vec3 up;
uniform vec3 ahead;
uniform vec3 to_sun = vec3(0.3, 0.8, 0.4);
uniform int steps = 22;
uniform bool fine_light = true;
const float LOW = 1750.0;
const float HIGH = 3050.0;
const float FAR = 27000.0;

float thick(vec3 p, bool fine) {
	// most of the sky is empty: find that out with one cheap look
	if (textureLod(noise_map, p.xz / 9500.0 + TIME * 0.0006, 2.0).r < 0.47) return 0.0;
	float lump = textureLod(billows, p / vec3(1700.0, 1250.0, 1700.0) + vec3(TIME * 0.0015, 0.0, 0.0), 0.0).r;
	p.xz += (lump - 0.5) * 900.0;          // bulging sides instead of straight ones
	// the same map that puts cloud shadows on the ground
	float cover = smoothstep(0.515, 0.72, textureLod(noise_map, p.xz / 9500.0 + TIME * 0.0006, 0.0).r);
	float h = (p.y - LOW) / (HIGH - LOW);
	// flat underneath, heaped up on top, and taller where the cloud is bigger
	float shape = cover * smoothstep(0.0, 0.09, h) * (1.0 - smoothstep(0.10 + cover * 0.35, 0.35 + cover * 0.70, h));
	if (shape < 0.02) return 0.0;
	if (fine) lump = lump * 0.70 + textureLod(billows, p / 470.0, 0.0).r * 0.30;
	return clamp((shape * 1.15 - smoothstep(0.18, 0.85, lump)) * 2.2, 0.0, 1.0);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	vec3 d = normalize(ahead + right * q.x - up * q.y);
	float dy = abs(d.y) < 0.0005 ? 0.0005 : d.y;
	float a = (LOW - eye.y) / dy;
	float b = (HIGH - eye.y) / dy;
	float from = max(min(a, b), 0.0);
	float to = min(max(a, b), min(from + 12000.0, FAR));
	float light = 0.0;
	float through = 1.0;
	float far = 0.0;
	if (to > from) {
		float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		float count = float(steps);
		float glow = 0.55 + 0.75 * pow(max(dot(d, to_sun), 0.0), 6.0);      // bright edges toward the sun
		for (int i = 0; i < steps; i++) {
			// small steps close by, longer ones far away
			float s = (float(i) + 0.2 + jitter * 0.6) / count;
			float t = from + (to - from) * s * (0.25 + 0.75 * s);
			float len = (to - from) / count * (0.25 + 1.50 * s);
			vec3 p = eye + d * t;
			float m = thick(p, t < 9000.0);
			if (m > 0.01) {
				float block = thick(p + to_sun * 210.0, false);
				block += fine_light ? thick(p + to_sun * 480.0, false) * 1.6 : block * 1.3;
				float lit = exp(-block * 1.9) * glow + 0.22 * clamp((p.y - LOW) / 900.0, 0.0, 1.0);
				float part = 1.0 - exp(-m * len * 0.0075);
				light += through * part * lit;
				far += through * part * t;
				through *= 1.0 - part;
				if (through < 0.02) break;
			}
		}
	}
	float cover = 1.0 - through;
	// light and distance are weighed by cover, so that neighbouring points can be averaged
	float near = 1.0 - smoothstep(FAR * 0.65, FAR, from);
	COLOR = vec4(vec3(light * 0.7, cover, far / 30000.0) * near, 1.0);
}
