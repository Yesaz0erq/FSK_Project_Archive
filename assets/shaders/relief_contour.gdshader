shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;

// The depth pass runs once per virtual pixel before particles and labels.
uniform float plot_edge = 8.8;
uniform mat4 to_pane_0;
uniform mat4 to_pane_1;
uniform vec4 glass_0 : source_color;
uniform vec4 glass_1 : source_color;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 shade_tint : source_color = vec4(0.055, 0.08, 0.14, 1.0);
uniform vec4 mist_tint : source_color = vec4(0.46, 0.84, 0.82, 1.0);
uniform vec2 cloud_phase;
uniform float cloud_opacity = 0.24;
uniform float mist_density = 0.34;
uniform float mist_ceiling = 0.95;

float hash21(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p), t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(
		mix(hash21(cell), hash21(cell + vec2(1.0, 0.0)), t.x),
		mix(hash21(cell + vec2(0.0, 1.0)), hash21(cell + vec2(1.0, 1.0)), t.x),
		t.y
	);
}

// Project the window opening onto the actual terrain at the slope of the ray.
// The lead strips, bright seed and lower amber facet share its local frame.
vec4 projection(vec3 p, vec3 tint) {
	float z = p.z;
	float y = p.y + z * 0.494;
	float x = abs(p.x) / (1.0 + 0.08 * z);
	float arch = length(vec2(x + 0.42, max(0.0, y - 2.25)));
	float fade = smoothstep(0.1, 1.15, z) * (1.0 - smoothstep(4.5, 7.25, z));
	float pane = (1.0 - smoothstep(0.88, 1.11, arch)) * smoothstep(0.40, 0.78, y);
	float jewel = 1.0 - smoothstep(0.37, 0.60, x * 1.55 + abs(y - 2.04));
	float mullion = smoothstep(0.01, 0.065, abs(x - abs(y - 2.04) * 0.32));
	float base = 1.0 - smoothstep(0.05, 0.15, abs(y - 1.08 - 0.68 * x));
	float spill = max(0.0, 1.0 - 0.3 * x * x - 0.38 * (y - 1.7) * (y - 1.7));
	float alpha = fade * (0.16 * spill + pane * (0.15 + 0.20 * mullion + 0.14 * jewel + 0.12 * base));
	return vec4(mix(tint, vec3(1.0, 0.93, 0.68), jewel * 0.64 + base * 0.48), alpha);
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float here = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	float valid_geo = step(0.0001, here);

	// 1. Subtle depth crevice AO only in tight recessed steps (NOT cartoon silhouette outlines).
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float d_scale = abs(INV_PROJECTION_MATRIX[2][2]) * (1.0 - CLIP_SPACE_FAR);
	float occ = 0.0;
	vec2 dirs[4] = vec2[4](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0));
	for (int i = 0; i < 4; i++) {
		float near_d = (textureLod(scene_depth, SCREEN_UV + dirs[i] * px, 0.0).r - here) * d_scale;
		float mid_d = (textureLod(scene_depth, SCREEN_UV + dirs[i] * px * 2.0, 0.0).r - here) * d_scale;
		// Only darken true small cavities (0.08..0.85m), ignore large open silhouette drops.
		occ += smoothstep(0.07, 0.34, near_d) * (1.0 - smoothstep(0.65, 1.65, near_d)) * 0.085;
		occ += smoothstep(0.14, 0.55, mid_d) * (1.0 - smoothstep(1.10, 2.40, mid_d)) * 0.055;
	}
	float crevice = clamp(occ, 0.0, 0.28) * valid_geo;

	// Reconstruct exact world 3D coordinate from orthographic reversed depth.
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, here));
	vec4 eye = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(eye.xyz / eye.w, 1.0)).xyz;

	// 2. Slow world-anchored pixel-dappled cloud shadows (10 FPS stepped drift).
	float qt = floor(TIME * 10.0) / 10.0;
	vec2 cp = floor((world.xz + world.y * vec2(0.64, -0.53)) * 18.0) / 18.0;
	cp = cp * vec2(0.125, 0.085) + cloud_phase + qt * vec2(0.009, 0.003);
	float veil = value_noise(cp) * 0.72 + value_noise(cp * 2.35) * 0.28;
	float cloud_shade = (0.62 * smoothstep(0.38, 0.52, veil) + 0.38 * smoothstep(0.55, 0.64, veil))
		* cloud_opacity * valid_geo;

	// 3. Drifting translucent ground mist hugging low riverbanks & dark valley edges.
	vec2 mp = floor(world.xz * 12.0) / 12.0;
	float drift1 = value_noise(mp * 0.14 + vec2(qt * 0.045, -qt * 0.024) + cloud_phase * 0.7);
	float drift2 = value_noise(mp * 0.34 + vec2(-qt * 0.032, qt * 0.041) + vec2(drift1 * 0.85));
	float wisp = smoothstep(0.32, 0.78, drift1 * 0.58 + drift2 * 0.42);
	float low_ground = 1.0 - smoothstep(-0.28, mist_ceiling, world.y);
	float board_dist = max(abs(world.x), abs(world.z)) - plot_edge;
	// Ease the valley into blue shadow. Retain readable walls around each pane
	// and let the near trees frame the more brightly lit work area.
	vec3 p0 = (to_pane_0 * vec4(world, 1.0)).xyz;
	vec3 p1 = (to_pane_1 * vec4(world, 1.0)).xyz;
	float clearing = smoothstep(0.75, 3.8, min(length(p0.xz), length(p1.xz)));
	float valley = smoothstep(0.18, 6.4, board_dist);
	float foreground = smoothstep(3.0, 18.0, dot(world.xz, INV_VIEW_MATRIX[2].xz));
	float surround = valley * (0.36 + 0.18 * foreground) * clearing;
	float dark = 1.0 - (1.0 - crevice) * (1.0 - cloud_shade * mix(0.65, 1.0, clearing)) * (1.0 - surround);
	vec3 premul = shade_tint.rgb * dark;
	float alpha = dark;

	// Keep the far mist below the local canopy and leave the plots clear.
	float water = 1.0 - smoothstep(-0.25, 0.02, world.y);
	float mist = wisp * low_ground * mist_density * max(0.80 * valley, water * 0.60);
	mist *= (1.0 - 0.58 * foreground) * clearing;
	premul = mix(premul, mist_tint.rgb, mist);
	alpha = mix(alpha, 1.0, mist);

	vec4 a = projection(p0, glass_0.rgb);
	vec4 b = projection(p1, glass_1.rgb);
	vec4 light = a.a > b.a ? a : b;
	premul = mix(premul, light.rgb, light.a);
	alpha = mix(alpha, 1.0, light.a);
	ALBEDO = premul / max(alpha, 0.0001);
	ALPHA = alpha * valid_geo;
}
