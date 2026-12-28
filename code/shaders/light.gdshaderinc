// Our own sun and sky light. The engine's built-in lighting takes many seconds to prepare
// for every material on small laptops, and runs slower, so scenery does not use it.
uniform vec3 to_sun = vec3(0.3, 0.8, 0.4);
uniform vec3 sun_colour = vec3(1.7, 1.6, 1.5);
uniform vec3 sky_top = vec3(0.10, 0.22, 0.45);
uniform vec3 sky_low = vec3(0.45, 0.55, 0.65);
uniform float sky_power = 0.9;

vec3 shine(vec3 albedo, vec3 n, float sun) {
	float facing = max(dot(n, to_sun), 0.0);
	vec3 sky = mix(sky_low * 0.55, mix(sky_low, sky_top, 0.45), n.y * 0.5 + 0.5) * sky_power;
	return albedo * (sun_colour * facing * sun * 1.35 + sky * 2.3);
}
