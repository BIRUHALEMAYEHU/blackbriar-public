shader_type spatial;
render_mode cull_back, unshaded, shadows_disabled;
#include "res://shaders/land.gdshaderinc"
#include "res://shaders/soldier_look.gdshaderinc"
// Living soldiers. The feet are placed on the ground first and stay there while the body moves over
// them; knees and hips then bend to reach, as in a real leg.
// INSTANCE_CUSTOM: x where in the stride (0 to 2 pi), y how fast (0 stands, 0.28 walks, 1 runs), z crouching,
//   w which way he moves compared with where he looks, in turns.
// COLOR: r who (0 ours, 0.25 yourself, 0.5 pilot, 1 enemy), g his own number, b how far the gun is lowered, a gun up or down.
const float THIGH = 0.4501;
const float SHIN = 0.4056;

vec3 turn_x(vec3 p, float y, float z, float a) {
	p.y -= y;
	p.z -= z;
	return vec3(p.x, p.y * cos(a) - p.z * sin(a) + y, p.y * sin(a) + p.z * cos(a) + z);
}

vec3 spin_x(vec3 n, float a) {
	return vec3(n.x, n.y * cos(a) - n.z * sin(a), n.y * sin(a) + n.z * cos(a));
}

vec3 spin_y(vec3 p, float a) {
	return vec3(p.x * cos(a) + p.z * sin(a), p.y, p.z * cos(a) - p.x * sin(a));
}

float ground_at(vec3 local, mat4 model) {
	vec3 w = (model * vec4(local.x, 0.0, local.z, 1.0)).xyz;
	return clamp(textureLod(height_map, map_uv(w.xz), 0.0).r - model[3].y, -0.40, 0.40);
}

void vertex() {
	int limb = int(UV.x + 0.5);
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	own = p;
	own_n = n;
	thing = UV.y;
	part = UV.x;
	who = COLOR.g;
	kind = abs(COLOR.r - 0.25) < 0.1 ? 0.0 : COLOR.r;
	bool me = abs(COLOR.r - 0.25) < 0.1;
	float go = INSTANCE_CUSTOM.y;
	float down = INSTANCE_CUSTOM.z;
	float phase = INSTANCE_CUSTOM.x / 6.28319;
	float moving = smoothstep(0.02, 0.25, go);
	float quick = clamp((go - 0.28) / 0.72, 0.0, 1.0);
	float share = mix(0.62, 0.34, quick);                                   // of the stride each foot is on the ground
	float stride = mix(1.30, 2.80, quick);                                  // the same as Fighter.stride_length
	float along = stride * share * moving;
	float heading = INSTANCE_CUSTOM.w * 6.28319;
	vec2 dir = vec2(-sin(heading), -cos(heading));
	float beat = phase * 6.28319;
	// hips: lower when crouching or with the legs far apart, up and down twice in each stride
	float drop = down * mix(0.40, 0.26, moving) + moving * mix(0.030, 0.075, quick) + mix(0.012, 0.035, quick) * moving * cos(beat * 2.0 + 0.6);
	vec3 foot[2];
	float pitch[2];
	float h[2];
	for (int i = 0; i < 2; i++) {
		float s = i == 0 ? -1.0 : 1.0;
		float f = fract(phase + (i == 0 ? 0.0 : 0.5));
		vec3 t = vec3(s * 0.105, 0.085, 0.012);
		vec3 rest = t + vec3(s * 0.030, 0.0, s * (0.055 + down * 0.24));            // feet apart, the left one in front
		float lift = 0.0;
		float reach;
		float toe = 0.0;
		if (f < share) {
			float k = f / share;
			reach = mix(0.5, -0.5, k);
			toe = mix(0.30, 0.0, smoothstep(0.0, 0.18, k)) - 0.55 * smoothstep(0.62, 1.0, k);      // heel first, then off the toes
			lift = 0.075 * smoothstep(0.62, 1.0, k);
		} else {
			float k = (f - share) / (1.0 - share);
			reach = mix(-0.5, 0.5, smoothstep(0.0, 1.0, k));
			lift = 0.075 * (1.0 - k) * (1.0 - k) + sin(3.14159 * k) * mix(0.075, 0.27, quick);
			toe = mix(-0.55, 0.30, smoothstep(0.1, 0.9, k)) - sin(3.14159 * k) * 0.35 * quick;
		}
		vec3 step_to = t + vec3(dir.x * reach * along, lift * moving, dir.y * reach * along);
		foot[i] = mix(rest, step_to, moving);
		pitch[i] = toe * moving * (dir.y < -0.3 ? 1.0 : 0.4);
		h[i] = ground_at(foot[i], MODEL_MATRIX);
		foot[i].y += h[i];
	}
	drop += max(-min(h[0], h[1]), 0.0) * 0.85;
	float sway = sin(beat + 0.6) * 0.022 * moving * (1.0 - quick * 0.5);              // weight over the standing foot
	float twist = sin(beat) * mix(0.10, 0.20, quick) * moving * dir.y;               // shoulders turn against the hips
	if (limb == 1 || limb == 2) {
		int i = limb - 1;
		vec3 joint = vec3(sway, 0.94 - drop, 0.0);
		vec2 to = vec2(foot[i].y - joint.y, foot[i].z - joint.z);
		float far = clamp(length(to), 0.30, THIGH + SHIN - 0.004);
		float bend = 3.14159 - acos(clamp((THIGH * THIGH + SHIN * SHIN - far * far) / (2.0 * THIGH * SHIN), -1.0, 1.0));
		float hip = atan(-to.y, -to.x) + acos(clamp((THIGH * THIGH + far * far - SHIN * SHIN) / (2.0 * THIGH * far), -1.0, 1.0));
		float w_hip = smoothstep(0.985, 0.885, p.y);
		float w_knee = smoothstep(0.545, 0.435, p.y);
		float w_foot = smoothstep(0.150, 0.085, p.y);
		float flat_foot = -(hip - bend) + pitch[i];
		p = turn_x(p, 0.085, 0.012, flat_foot * w_foot);
		n = spin_x(n, flat_foot * w_foot);
		p = turn_x(p, 0.49, -0.010, -bend * w_knee);
		n = spin_x(n, -bend * w_knee);
		p = turn_x(p, 0.94, 0.0, hip * w_hip);
		n = spin_x(n, hip * w_hip);
		p.y -= drop;
		p.x += sway * (1.0 - w_knee) + (foot[i].x - (i == 0 ? -0.105 : 0.105)) * clamp((joint.y - p.y) / 0.85, 0.0, 1.0);
	} else {
		if (limb != 0 && limb != 6) {
			float aim = (COLOR.a - 0.5) * 3.0 - COLOR.b * 0.75;
			float bob = sin(beat * 2.0) * 0.05 * moving * COLOR.b;
			p = turn_x(p, 1.40, 0.0, aim + bob);
			n = spin_x(n, aim + bob);
			p.x -= COLOR.b * p.z * 0.35;
		}
		float high = smoothstep(0.90, 1.30, own.y);
		if (limb == 6) {                                   // the head looks where the gun points
			float nod = -(COLOR.a - 0.5) * 2.2 - 0.05 * (1.0 - COLOR.b);
			p = turn_x(p, 1.50, 0.01, -nod * 0.6);
			n = spin_x(n, -nod * 0.6);
		}
		float lean = -(0.05 + quick * moving * 0.24 + down * 0.26) * (limb == 0 ? smoothstep(0.86, 1.12, own.y) : 1.0);
		if (limb == 6) {
			p = turn_x(p, 1.48, 0.0, -lean * 0.75);            // and stays level
			n = spin_x(n, -lean * 0.75);
		}
		p = turn_x(p, 0.94, 0.0, lean);
		n = spin_x(n, lean);
		float round = twist * mix(-0.5, 0.6, high) * (limb == 6 ? 0.1 : 1.0);
		p = spin_y(p, round);
		n = spin_y(n, round);
		p.x += sway * mix(1.0, 0.5, high);
		p.y -= drop;
		p.y += sin(TIME * 1.7 + who * 40.0) * 0.003 * high * (1.0 - moving);                    // breathing
	}
	if (me) {                                              // looking down at yourself: no head or arms, they are drawn apart
		if (limb >= 5) p = vec3(0.0, -50.0, 0.0);
		if (own.y > 1.34) p = vec3(0.0, 1.30 - drop, 0.05);
		p.z += 0.24 + down * 0.16;
	}
	VERTEX = p;
	vec3 world = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
	look = world - CAMERA_POSITION_WORLD;
	way = mat3(MODEL_MATRIX) * n;
	lit = sunlight(world.xz);
}

void fragment() {
	ALBEDO = soldier_colour(normalize(look));
}
