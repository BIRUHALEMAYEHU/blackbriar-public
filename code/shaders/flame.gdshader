shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform float strength = 0.0;
uniform float boost = 0.0;      // the supersonic boost burns blue, with more rings
varying float along;

void vertex() {
	along = 0.5 - VERTEX.y;   // 0 at the nozzle, 1 at the tip
}

void fragment() {
	float rim = pow(abs(dot(normalize(NORMAL), VIEW)), 1.6);
	float diamonds = 0.65 + 0.5 * pow(abs(sin(along * mix(15.0, 27.0, boost) + 0.6)), 3.0);
	float flicker = 0.92 + 0.08 * sin(TIME * 71.0 + along * 9.0);
	vec3 col = mix(vec3(0.55, 0.62, 1.0), mix(vec3(1.0, 0.42, 0.13), vec3(0.42, 0.50, 1.0), boost), smoothstep(0.0, 0.55, along));
	ALBEDO = col * rim * diamonds * flicker * strength * pow(max(1.0 - along, 0.0), 1.4) * 2.2;
}
