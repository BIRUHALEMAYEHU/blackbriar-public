shader_type spatial;
render_mode cull_back, unshaded, shadows_disabled;
#include "res://shaders/land.gdshaderinc"
#include "res://shaders/soldier_look.gdshaderinc"
// A soldier as a rag doll: every bone is moved by RagDoll.
// bone: 0 hips, 1 2 thighs, 3 4 shins, 5 right upper arm, 6 head, 7 right forearm, 8 9 left arm, 10 rifle, 11 chest.
uniform mat4 bone[12];
uniform float person = 0.0;
uniform float side = 1.0;
uniform float sink = 0.0;

void vertex() {
	int limb = int(UV.x + 0.5);
	own = VERTEX;
	own_n = NORMAL;
	thing = UV.y;
	part = UV.x;
	who = person;
	kind = side;
	int a = limb;
	int b = limb;
	float w = 0.0;
	if (limb == 0) {
		b = 11;
		w = smoothstep(0.98, 1.20, VERTEX.y);
	} else if (limb == 1 || limb == 2) {
		b = limb + 2;
		w = smoothstep(0.545, 0.435, VERTEX.y);
	}
	vec4 p = vec4(VERTEX, 1.0);
	vec3 world = mix((bone[a] * p).xyz, (bone[b] * p).xyz, w);
	way = mix(mat3(bone[a]) * NORMAL, mat3(bone[b]) * NORMAL, w);
	world.y -= sink;
	look = world - CAMERA_POSITION_WORLD;
	lit = sunlight(world.xz);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

void fragment() {
	ALBEDO = soldier_colour(normalize(look));
}
