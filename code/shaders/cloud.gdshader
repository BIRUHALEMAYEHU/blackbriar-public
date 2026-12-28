shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Each puff is lit as if it were a soft ball, so clouds have a sunny side and a dark flat base.
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 lit : source_color = vec3(1.0, 0.98, 0.95);
uniform vec3 shadow : source_color = vec3(0.56, 0.62, 0.70);
uniform vec3 haze : source_color = vec3(0.70, 0.78, 0.86);
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
varying vec4 info;
varying float near_fade;
varying float far;
varying vec3 sun_view;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 w = centre + (right * VERTEX.x + up * VERTEX.y * 0.8) * size;
	info = INSTANCE_CUSTOM;
	float dist = length(CAMERA_POSITION_WORLD - centre);
	near_fade = smoothstep(size * 0.3, size * 1.0, dist) * (1.0 - smoothstep(22000.0, 30000.0, dist));
	far = 1.0 - exp(-dist / 21000.0);
	sun_view = vec3(dot(right, to_sun), dot(up, to_sun), dot(INV_VIEW_MATRIX[2].xyz, to_sun));
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.0);
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
}

void fragment() {
	vec2 q = vec2(UV.x, 1.0 - UV.y) * 2.0 - 1.0;
	float n = texture(noise_map, UV * 0.30 + info.xy).r * 0.6 + texture(noise_map, UV * 0.95 + info.yx).r * 0.4;
	float r = length(q);
	float body = 1.0 - r;
	float a = smoothstep(0.02, 0.62, body * 1.25 + (n - 0.5) * 1.3) * smoothstep(0.0, 0.25, body);
	if (a * near_fade < 0.01) discard;
	vec3 ball = vec3(q + (n - 0.5) * 0.9, sqrt(max(1.0 - r * r, 0.0)));
	float light = dot(normalize(ball), sun_view) * 0.38 + 0.36 + info.z * 0.42 + (n - 0.5) * 0.5;
	vec3 col = mix(shadow, lit, clamp(light, 0.0, 1.0));
	ALBEDO = mix(col, haze, far * 0.75);
	ALPHA = a * near_fade * 0.75;
}
