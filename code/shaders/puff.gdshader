shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://shaders/light.gdshaderinc"
// Smoke and fire. Each puff is written once and ages here, so old smoke costs no script time.
uniform float now = 0.0;
uniform float close = 0.0;               // 1 on foot: smoke may come much nearer to the eye
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
varying float age;
varying vec2 offset;
varying float near_fade;
varying vec2 sun_side;                 // the way to the sun across the puff

void vertex() {
	// INSTANCE_CUSTOM: birth time, lifetime, start size, end size
	age = (now - INSTANCE_CUSTOM.x) / max(INSTANCE_CUSTOM.y, 0.01);
	float alive = step(0.0, age) * step(age, 1.0);
	float size = mix(INSTANCE_CUSTOM.z, INSTANCE_CUSTOM.w, sqrt(clamp(age, 0.0, 1.0))) * alive;
	vec3 centre = MODEL_MATRIX[3].xyz;
	float old = clamp(age, 0.0, 1.0) * INSTANCE_CUSTOM.y;
	centre.y += old * 0.6;
	// the wind carries smoke along, and eddies pull it apart
	centre.xz += vec2(2.2, 1.3) * old;
	centre += (textureLod(noise_map, centre.xz / 90.0 + centre.y / 70.0, 0.0).rrr - 0.5) * vec3(9.0, 5.0, -9.0) * clamp(old * 0.3, 0.0, 1.0) * clamp(size * 0.15, 0.0, 1.0);
	centre.x += sin(centre.y * 0.13 + old) * min(old * 0.35, 2.0) * clamp(size * 0.15, 0.0, 1.0);
	float spin = fract(INSTANCE_CUSTOM.x * 7.31) * 6.283;
	spin += old * (fract(INSTANCE_CUSTOM.x * 11.7) - 0.5) * 0.7;
	vec2 q = mat2(vec2(cos(spin), sin(spin)), vec2(-sin(spin), cos(spin))) * VERTEX.xy;
	offset = vec2(fract(INSTANCE_CUSTOM.x * 3.7), fract(INSTANCE_CUSTOM.x * 5.3));
	near_fade = smoothstep(size * mix(0.9, 0.35, close) + mix(6.0, 0.3, close), size * mix(2.2, 0.9, close) + mix(22.0, 1.0, close), length(CAMERA_POSITION_WORLD - centre));
	vec2 s = (VIEW_MATRIX * vec4(to_sun, 0.0)).xy;
	sun_side = vec2(dot(s, vec2(cos(spin), sin(spin))), dot(s, vec2(-sin(spin), cos(spin))));
	size *= step(0.01, near_fade);        // do not paint smoke the camera is inside of
	vec3 w = centre + (INV_VIEW_MATRIX[0].xyz * q.x + INV_VIEW_MATRIX[1].xyz * q.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.0);
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
}

void fragment() {
	float n = texture(noise_map, UV * 0.3 + offset + age * 0.05).r;
	float body = 1.0 - length(UV * 2.0 - 1.0);
	float a = smoothstep(0.0, 0.55, body + (n - 0.5) * 0.7) * smoothstep(0.0, 0.12, body);
	a *= (1.0 - age) * COLOR.a * near_fade;
	if (a < 0.01) discard;
	float hot = step(1.0, COLOR.r);
	// the side facing the sun is brighter, and thick smoke shades itself
	float ball = dot(vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0), sun_side);
	vec3 glow = COLOR.rgb * (0.7 + n * 0.6) * mix(vec3(1.0, 0.45, 0.32), vec3(0.9, 0.24, 0.12), smoothstep(0.1, 0.7, 1.0 - body) * 0.8);
	vec3 smoke = COLOR.rgb * (0.62 + n * 0.5) * (0.80 + 0.45 * ball) * mix(vec3(1.0), sun_colour / max(sun_colour.r, 0.01), 0.5);
	ALBEDO = mix(smoke, glow, hot);
	ALPHA = a;
}
