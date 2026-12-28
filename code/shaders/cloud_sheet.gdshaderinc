// Lays the small cloud picture over the view, behind whatever stands nearer than the cloud.
#ifdef SOFT
uniform sampler2D deep : hint_depth_texture, repeat_disable, filter_nearest;
#endif
uniform sampler2D clouds : filter_linear, repeat_disable;
uniform vec3 lit : source_color = vec3(1.0, 0.98, 0.95);
uniform vec3 shadow : source_color = vec3(0.56, 0.62, 0.70);
uniform vec3 haze : source_color = vec3(0.70, 0.78, 0.86);
uniform vec2 dot_size = vec2(0.003);

// the camera as it was when the clouds were drawn, which may be a frame ago
uniform vec3 right = vec3(1.0, 0.0, 0.0);
uniform vec3 up = vec3(0.0, 1.0, 0.0);
uniform vec3 ahead = vec3(0.0, 0.0, -1.0);
varying vec3 way;

void vertex() {
	vec4 v = INV_PROJECTION_MATRIX * vec4(VERTEX.xy, 0.0, 1.0);
	way = mat3(INV_VIEW_MATRIX) * (v.xyz / v.w);
	way /= -v.z / v.w;
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float deep_in = max(dot(way, ahead), 0.01);
	vec2 at = vec2(dot(way, right) / dot(right, right), -dot(way, up) / dot(up, up)) / deep_in * 0.5 + 0.5;
	// exactly half a dot aside: four looks average a block of three by three dots and hide the ray pattern
	vec3 c = texture(clouds, at + dot_size * vec2(0.5, 0.5)).rgb + texture(clouds, at + dot_size * vec2(-0.5, 0.5)).rgb;
	c += texture(clouds, at + dot_size * vec2(0.5, -0.5)).rgb + texture(clouds, at + dot_size * vec2(-0.5, -0.5)).rgb;
	c *= 0.25;
	vec2 past = abs(at - 0.5);
	if (c.g < 0.004 || dot(way, ahead) < 0.05 || max(past.x, past.y) > 0.53) discard;
	c.rb /= c.g;
	float far = c.b * 30000.0;
	vec3 col = mix(shadow * 0.72, lit * 1.12, smoothstep(0.02, 0.62, c.r));
	ALBEDO = mix(col, haze, (1.0 - exp(-far / 21000.0)) * 0.75);
#ifdef SOFT
	vec4 v = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, textureLod(deep, uv, 0.0).r * 2.0 - 1.0, 1.0);
	ALPHA = c.g * smoothstep(-300.0, 300.0, min(length(v.xyz / v.w), 60000.0) - far);
#else
	// Reading the depth picture is slow on small graphics chips. Let the usual depth test do it instead.
	vec4 ray = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, 0.0, 1.0);
	vec4 clip = PROJECTION_MATRIX * vec4(normalize(ray.xyz / ray.w) * max(far, 1.0), 1.0);
	DEPTH = clamp(clip.z / clip.w * 0.5 + 0.5, 0.0, 1.0);
	ALPHA = c.g;
#endif
}
