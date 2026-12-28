shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;
#include "res://shaders/trees.gdshaderinc"
// A tree close by: bark, branches and sprays of leaves that move in the wind.
// COLOR: r how much it sways, g light reaching it, b 1 for leaves and 0 for bark.
uniform sampler2D spray : filter_linear_mipmap, repeat_disable;
varying vec3 tint;
varying float leaf;

void vertex() {
	vec3 paint;
	vec4 t = plant(INSTANCE_CUSTOM, paint);
	tint = paint;
	leaf = COLOR.b;
	vec3 v = VERTEX;
	float gust = 0.5 + textureLod(noise_map, t.xz / 210.0 + TIME * 0.03, 0.0).r;
	float beat = TIME * 1.7 + INSTANCE_CUSTOM.x * 60.0;
	v.xz += vec2(sin(beat), cos(beat * 0.83)) * v.y * v.y * 0.0012 * gust;
	v += sin(vec3(5.3, 4.1, 6.2) * TIME * 0.8 + VERTEX * 2.3) * 0.09 * COLOR.r * gust;
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - t.xyz);
	float sun = sunlight(t.xz);
	vec3 n = normalize(NORMAL + vec3(0.0, 0.35, 0.0));
	vec3 bark = vec3(0.095, 0.075, 0.058);
	vec3 col = mix(bark, tint * mix(0.75, 1.55, fract(VERTEX.x * 3.7 + VERTEX.y * 1.9 + VERTEX.z * 2.3)), leaf) * (0.35 + 0.85 * COLOR.g);
	tint = shine(col, n, sun);
	// sun shining through the leaves
	tint += col * vec3(1.5, 1.7, 0.5) * sun_colour * sun * pow(max(dot(-to_eye, to_sun), 0.0), 3.0) * leaf * 0.8;
	VERTEX = v * t.w + t.xyz;
}

void fragment() {
	float a = texture(spray, UV).a;
	if (leaf > 0.5 && a < 0.42) discard;
	ALBEDO = tint * (0.72 + 0.45 * texture(spray, UV).r);
}
