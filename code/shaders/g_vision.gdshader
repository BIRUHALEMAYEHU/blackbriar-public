shader_type canvas_item;
uniform float dark = 0.0;
uniform float red = 0.0;

void fragment() {
	float r = length((UV - 0.5) * vec2(1.5, 1.15));
	float a = smoothstep(1.05 - dark * 1.15, 1.35 - dark * 1.05, r + dark * 0.18);
	a = max(a, smoothstep(0.9, 1.0, dark));
	COLOR = vec4(vec3(0.45, 0.0, 0.0) * red, max(a * step(0.01, dark), red * 0.55));
}
