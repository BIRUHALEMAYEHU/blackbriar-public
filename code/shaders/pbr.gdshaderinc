// Physically based surfaces: how rough and how metallic something is decides how it reflects
// the sun (GGX) and the sky. Needs light.gdshaderinc. look is the direction from the eye.
vec3 sky_seen(vec3 r, float rough) {
	vec3 sky = mix(sky_low * 1.15, sky_top, pow(clamp(r.y, 0.0, 1.0), 0.55));
	vec3 land = mix(sky_low * 0.30, sky_low * vec3(0.16, 0.17, 0.13), clamp(-r.y * 2.0, 0.0, 1.0));
	float soft = 0.04 + rough * 0.75;
	return mix(land, sky, smoothstep(-soft, soft, r.y)) * sky_power * 1.7;
}

vec3 surface(vec3 albedo, vec3 n, vec3 look, float rough, float metal, float sun) {
	vec3 v = -look;
	float nv = clamp(dot(n, v), 0.03, 1.0);
	float nl = max(dot(n, to_sun), 0.0);
	vec3 f0 = mix(vec3(0.04), albedo, metal);
	vec3 h = normalize(to_sun + v);
	float nh = max(dot(n, h), 0.0);
	float a = max(rough * rough, 0.004);
	float a2 = a * a;
	float d = nh * nh * (a2 - 1.0) + 1.0;
	float spread = a2 / (3.1416 * d * d);
	float k = a * 0.5;
	float hidden = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
	vec3 fresnel = f0 + (1.0 - f0) * pow(1.0 - max(dot(h, v), 0.0), 5.0);
	vec3 shiny = min(fresnel * spread * hidden * nl * 3.0, vec3(5.0)) * sun_colour * sun;
	// how much of the sky comes back, a well known fit by Karis
	vec4 r = rough * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	float e = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
	vec2 fit = vec2(-1.04, 1.04) * e + r.zw;
	return shine(albedo * (1.0 - metal), n, sun) + shiny + sky_seen(reflect(look, n), rough) * (f0 * fit.x + fit.y);
}
