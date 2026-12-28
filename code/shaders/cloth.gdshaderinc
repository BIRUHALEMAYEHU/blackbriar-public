// Camouflage, shared by the soldiers and by your own sleeves.
// Whoever includes this must have noise_map.

// kind: 0 ours, green and brown on sand. 1 the enemy, greys. at in metres on the cloth.
vec3 camo(vec3 at, float kind, float blot, float fine) {
	float a = texture(noise_map, at.xy * vec2(1.3, 2.4) + at.z * 1.1).r;
	float b = texture(noise_map, at.zy * vec2(1.7, 3.1) + at.x * 1.4 + 0.37).r;
	float c = texture(noise_map, at.xy * vec2(3.0, 6.5) + at.zz * 2.6 + 0.71).r;
	vec3 base = mix(vec3(0.175, 0.150, 0.100), vec3(0.105, 0.108, 0.112), kind);
	vec3 one = mix(vec3(0.082, 0.092, 0.045), vec3(0.060, 0.063, 0.067), kind);
	vec3 two = mix(vec3(0.098, 0.066, 0.038), vec3(0.150, 0.150, 0.148), kind);
	vec3 three = mix(vec3(0.030, 0.028, 0.020), vec3(0.022, 0.023, 0.025), kind);
	vec3 col = base;
	col = mix(col, one, smoothstep(0.495, 0.515, a + (fine - 0.5) * 0.06));
	col = mix(col, two, smoothstep(0.565, 0.585, b + (fine - 0.5) * 0.06));
	col = mix(col, three, smoothstep(0.625, 0.640, c));
	col = mix(col, base * 1.15, smoothstep(0.64, 0.66, 1.0 - c));
	col = mix(mix(vec3(0.112, 0.104, 0.064), vec3(0.074, 0.077, 0.081), kind), col, 0.58);      // sun and washing have faded it
	return col * (0.80 + blot * 0.40);
}
