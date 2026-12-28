shader_type canvas_item;
render_mode unshaded, blend_disabled;
// The camera's lens: sunbeams between clouds and peaks, and an anamorphic film lens with
// blue streaks and stretched reflections when it looks into bright light.
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec2 sun_at = vec2(0.5);       // on the screen
uniform float sun_seen = 0.0;          // 0 when it is behind you
uniform vec3 warm = vec3(1.0, 0.85, 0.65);
uniform float beams = 1.0;
uniform float streaks = 1.0;
uniform float wide = 1.78;

float bright(vec2 uv, float lod, float from) {
	vec3 c = textureLod(screen, uv, lod).rgb;
	return smoothstep(from, 1.0, dot(c, vec3(0.30, 0.50, 0.20)));
}

float oval(vec2 p, vec2 at, vec2 size, float edge) {
	float d = length((p - at) / size);
	return smoothstep(1.0, 1.0 - edge, d) * (0.35 + 0.65 * smoothstep(0.5, 1.0, d));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 col = textureLod(screen, uv, 0.0).rgb;
	if (sun_seen > 0.0) {
		vec2 to = sun_at - uv;
		float near = exp(-length(to * vec2(wide, 1.0)) * 1.6);
		float sum = 0.0;
		float weight = 1.0;
		float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		for (int i = 0; i < 7; i++) {
			vec2 at = uv + to * (float(i) + jitter) / 7.4;
			sum += bright(at, 3.0, 0.60) * weight;
			weight *= 0.90;
		}
		col += warm * sum / 6.8 * near * beams * sun_seen * (1.0 - col * 0.75);
		// is the sun itself visible, or behind a hill, a cloud or a wing?
		float open = bright(clamp(sun_at, vec2(0.0), vec2(1.0)), 2.0, 0.86) * sun_seen * streaks;
		if (open > 0.0) {
			vec2 p = (uv - sun_at) * vec2(wide, 1.0);
			float line = exp(-abs(p.y) * 230.0) * exp(-abs(p.x) * 1.7) + exp(-abs(p.y) * 60.0) * exp(-abs(p.x) * 3.4) * 0.30;
			col += vec3(0.22, 0.45, 1.0) * line * open * 0.85;
			vec2 c = (uv - 0.5) * vec2(wide, 1.0);
			vec2 s = (sun_at - 0.5) * vec2(wide, 1.0);
			vec3 g = vec3(0.10, 0.28, 0.42) * oval(c, -s * 0.35, vec2(0.045, 0.085), 0.25);
			g += vec3(0.30, 0.16, 0.06) * oval(c, -s * 0.75, vec2(0.085, 0.155), 0.18);
			g += vec3(0.06, 0.24, 0.16) * oval(c, s * 0.38, vec2(0.022, 0.042), 0.35);
			g += vec3(0.16, 0.10, 0.34) * oval(c, -s * 1.25, vec2(0.13, 0.24), 0.12);
			col += g * open * 0.30;
		}
	}
	if (streaks > 0.0) {                   // bright metal, flames and explosions smear sideways too
		float smear = 0.0;
		float step_out = 0.008;
		for (int i = 0; i < 3; i++) {
			float lod = 1.0 + float(i) * 0.6;
			smear += (bright(uv + vec2(step_out, 0.0), lod, 0.93) + bright(uv - vec2(step_out, 0.0), lod, 0.93)) * (0.5 - float(i) * 0.1);
			step_out *= 2.6;
		}
		col += vec3(0.16, 0.30, 0.62) * smear * 0.16 * streaks * (1.0 - col);
	}
	vec2 v = uv - 0.5;
	col *= 1.0 - dot(v, v) * 0.35;
	COLOR = vec4(col, 1.0);
}
