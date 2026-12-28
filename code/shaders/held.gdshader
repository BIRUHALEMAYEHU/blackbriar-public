shader_type spatial;
render_mode unshaded, shadows_disabled, cull_back;
#include "res://shaders/light.gdshaderinc"
#include "res://shaders/pbr.gdshaderinc"
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
#include "res://shaders/cloth.gdshaderinc"
// The gun in your own hands. It is drawn in front of everything, so it never pokes into a wall.
// The alpha of the colour is how polished it is: 0 cloth, 0.05 glove, more is plastic, above 0.4 bare metal.
uniform float sun = 1.0;
uniform float flash = 0.0;             // light from the shot, 0 to 1
uniform vec3 muzzle = vec3(0.0, 0.03, -0.6);
varying vec3 way;
varying vec3 look;
varying vec3 own;
varying vec3 own_n;

void vertex() {
	own = VERTEX;
	own_n = NORMAL;
	way = mat3(MODEL_MATRIX) * NORMAL;
	look = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	vec4 p = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 front = PROJECTION_MATRIX * vec4(0.0, 0.0, -0.32, 1.0);
	p.z = mix(p.z / p.w, front.z / front.w, 0.85) * p.w;
	POSITION = p;
}

void fragment() {
	vec3 b = abs(own_n);
	vec2 flat_at = b.y > 0.7 ? own.xz : (b.x > 0.6 ? own.zy : own.xy);
	float blot = texture(noise_map, flat_at * 5.0).r;
	float fine = texture(noise_map, flat_at * 31.0).r;
	float tiny = texture(noise_map, flat_at * 90.0 + 0.4).r;
	vec3 col = COLOR.rgb;
	float polish = COLOR.a;
	float metal = smoothstep(0.40, 0.52, polish);
	float rough = mix(0.88, 0.30, clamp(polish * 1.9, 0.0, 1.0));
	vec3 n = normalize(way);
	if (polish < 0.02) {                   // sleeve
		col = camo(own * 1.0 + vec3(0.0, own.z * 0.3, 0.0), 0.0, blot, fine);
		float weave = sin(own.z * 2600.0) * sin((own.x + own.y) * 2600.0);
		col *= 0.92 + weave * 0.10;
		n = normalize(n + vec3(blot - 0.5, fine - 0.5, tiny - 0.5) * 0.55);
	} else if (polish < 0.07) {            // gloves and rubber
		col *= 0.75 + fine * 0.35 + tiny * 0.35;
		n = normalize(n + vec3(tiny - 0.5, fine - 0.5, blot - 0.5) * 0.5);
	} else {                               // cast, painted and scratched
		col *= 0.80 + blot * 0.30 + tiny * 0.12;
		float scratch = smoothstep(0.64, 0.70, texture(noise_map, vec2(flat_at.x * 7.0, flat_at.y * 60.0)).r);
		col = mix(col, vec3(0.075, 0.075, 0.078), scratch * 0.22 * (1.0 - metal));
		rough = clamp(rough + (fine - 0.5) * 0.35, 0.12, 1.0);
		n = normalize(n + vec3(tiny - 0.5, fine - 0.5, tiny - 0.5) * 0.10);
	}
	// less light on what faces down and in toward the chest
	float open = mix(0.55, 1.0, smoothstep(-0.8, 0.5, n.y));
	vec3 lit = surface(col * (1.0 + metal * 2.5), n, normalize(look), rough, metal, sun) * open;
	float gap = length(own - muzzle);
	lit += col * vec3(9.0, 5.0, 2.0) * flash / (0.4 + gap * gap * 14.0);
	ALBEDO = lit;
}
