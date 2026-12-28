shader_type sky;
uniform vec3 zenith : source_color = vec3(0.10, 0.24, 0.50);
uniform vec3 horizon : source_color = vec3(0.62, 0.72, 0.82);
uniform vec3 glow : source_color = vec3(1.0, 0.85, 0.65);
uniform float cirrus = 0.42;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;

void sky() {
	vec3 d = EYEDIR;
	float up = max(d.y, 0.0);
	vec3 col = mix(horizon, zenith, 1.0 - pow(1.0 - up, 2.6));
	float s = max(dot(d, LIGHT0_DIRECTION), 0.0);
	// hazy white band low down, brighter toward the sun
	float haze = exp(-up * 9.0);
	col = mix(col, mix(horizon, glow, 0.15 + 0.55 * pow(s, 3.0)), haze * 0.75);
	col += glow * (pow(s, 5.0) * 0.14 * (1.0 - up * 0.5) + pow(s, 60.0) * 0.30 + pow(s, 700.0) * 0.6);
	if (d.y > 0.02) {
		vec2 u = d.xz / (d.y + 0.16);
		float warp = texture(noise_map, u * 0.05).r;
		float a = texture(noise_map, u * vec2(0.05, 0.16) + warp * 0.10 + TIME * 0.0002).r;
		float b = texture(noise_map, u * vec2(0.35, 0.8) + warp * 0.3).r;
		float c = smoothstep(0.48, 0.95, a * 0.85 + b * 0.20) * smoothstep(0.03, 0.30, d.y) * cirrus;
		col = mix(col, mix(vec3(0.95), glow, 0.30) * (0.80 + 0.5 * pow(s, 4.0)), c);
	}
	if (!AT_CUBEMAP_PASS) {
		col += glow * smoothstep(0.99990, 0.99997, s) * 14.0;
	}
	COLOR = col;
}
