shader_type canvas_item;
// Red edges that close in as you are hurt.
uniform float harm = 0.0;

void fragment() {
	float r = length((UV - 0.5) * vec2(1.35, 1.1));
	float beat = 0.85 + 0.15 * sin(TIME * 7.0) * step(0.55, harm);
	float a = smoothstep(0.82 - harm * 0.42, 0.95, r) * harm * beat;
	COLOR = vec4(0.32, 0.0, 0.0, clamp(a, 0.0, 0.85));
}
