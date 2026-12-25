shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;

// Composite opaque layers before translucent shafts, paint glints and labels.
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec4 horizon_tint : source_color;
uniform vec4 edge_tint : source_color;
uniform vec2 bridge_center;
uniform vec2 bridge_axis;
uniform float bridge_span;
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
// World direction towards the key light. Silhouette texels facing it take a
// rim highlight; the rest take a darker, hue-shifted selective outline.
uniform vec3 sun_direction = vec3(0.4, 0.6, 0.7);
uniform float outline_strength = 0.84;
uniform float rim_strength = 0.90;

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

vec3 reconstruct(vec2 uv, float depth, mat4 inv_vp) {
	vec4 w = inv_vp * vec4(uv * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth), 1.0);
	return w.xyz / w.w;
}

float field_distance(vec3 p) {
	return max(abs(p.x), abs(p.z)) - plot_edge;
}

// Sample a single, world-locked lattice per depth layer. The board and its
// rails use the native virtual grid. The two archive windows keep their leadwork.
float pitch_at(vec3 p, float along) {
	float edge = field_distance(p);
	if (edge < 0.48) { return 1.0; }
	vec3 a = (to_pane_0 * vec4(p, 1.0)).xyz;
	vec3 b = (to_pane_1 * vec4(p, 1.0)).xyz;
	if (min(dot(a.xz,a.xz),dot(b.xz,b.xz)) < 1.78 && p.y > 0.05) { return 1.0; }
	vec2 from_bridge = p.xz - bridge_center;
	if (abs(dot(from_bridge, bridge_axis)) < bridge_span &&
			abs(dot(from_bridge, vec2(-bridge_axis.y, bridge_axis.x))) < 0.85 && p.y > -0.06) { return 1.0; }
	// One exterior lattice everywhere beyond the rails. Depth is carried by
	// value, colour and haze, as in a layered 2D background, never by mosaic.
	return 2.0;
}

void fragment() {
	mat4 inv_vp = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX;
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec3 surface = reconstruct(SCREEN_UV, depth, inv_vp);
	// Pixel pitch is chosen at the visible surface, independent of screen Y.
	vec2 facing = normalize(INV_VIEW_MATRIX[2].xz);
	float pitch = pitch_at(surface, dot(surface.xz, facing));
	// Preserve the cut edge of each occluder. Use a finer accent only at
	// depth discontinuities, leaving the bulk of each mass on its own grid.
	float depth_units = abs(INV_PROJECTION_MATRIX[2][2]) * (1.0 - CLIP_SPACE_FAR);
	float ledge = 0.0;
	vec2 uv = SCREEN_UV;
	float here = depth;
	vec3 world = surface;
	vec2 texel = 1.0 / VIEWPORT_SIZE;
	if (pitch > 1.0) {
		vec2 top_left = texel * vec2(-1.0, 1.0);
		float back = (depth - textureLod(scene_depth, SCREEN_UV + top_left, 0.0).r) * depth_units;
		float front = (depth - textureLod(scene_depth, SCREEN_UV - top_left, 0.0).r) * depth_units;
		ledge = smoothstep(0.44, 1.06, back) - 0.75 * smoothstep(0.36, 1.24, -front);
		vec2 anchor = floor((PROJECTION_MATRIX * VIEW_MATRIX[3]).xy * 0.5 * VIEWPORT_SIZE + 0.5 * VIEWPORT_SIZE + 0.5);
		vec2 corner = floor((SCREEN_UV * VIEWPORT_SIZE - anchor) / pitch) * pitch + anchor;
		vec2 center = clamp((corner + floor(pitch * 0.5) + 0.5) * texel, 0.5 * texel, 1.0 - 0.5 * texel);
		float d = textureLod(scene_depth, center, 0.0).r;
		vec3 candidate = reconstruct(center, d, inv_vp);
		// Never bleed a tile over the fence when a block crosses the boundary.
		if (pitch_at(candidate, dot(candidate.xz, facing)) == pitch) {
			uv = center;
			here = d;
			world = candidate;
		} else {
			pitch = 1.0;
		}
	}
	vec3 paint = textureLod(scene_color, uv, 0.0).rgb;
	if (pitch > 1.0) {
		// Four taps within the chosen block retain little painted lights
		// while suppressing aliasing on branches during an orbit.
		vec2 lo = floor(pitch * 0.5) * texel;
		vec2 hi = (pitch - 1.0) * texel - lo;
		vec3 cluster = textureLod(scene_color, uv - lo, 0.0).rgb
			+ textureLod(scene_color, uv + hi, 0.0).rgb
			+ textureLod(scene_color, uv + vec2(-lo.x, hi.y), 0.0).rgb
			+ textureLod(scene_color, uv + vec2(hi.x, -lo.y), 0.0).rgb;
		paint = mix(paint, cluster * 0.25, 0.22);
		vec3 detail = textureLod(scene_color, SCREEN_UV, 0.0).rgb;
		float ink = max(abs(ledge), smoothstep(0.42, 1.35, abs(here - depth) * depth_units));
		paint = mix(paint, detail, 0.87 * ink);
		float lit = smoothstep(0.12, 0.46, dot(detail, vec3(0.24,0.65,0.11)));
		paint += max(ledge, 0.0) * mix(mist_tint.rgb, edge_tint.rgb, lit) * (0.066 + 0.13 * lit);
		paint *= 1.0 + 0.27 * min(ledge, 0.0);
	}
	float valid_geo = step(0.0001, here);

	// 1. Subtle depth crevice AO only in tight recessed steps (NOT cartoon silhouette outlines).
	vec2 px = pitch * texel;
	float contour = 0.0;
	float crest = 0.0;
	float d_scale = depth_units;
	float occ = 0.0;
	// Screen-space direction of the key light (view space shares the UV axes).
	vec2 sun_screen = (VIEW_MATRIX * vec4(sun_direction, 0.0)).xy;
	sun_screen /= max(length(sun_screen), 0.0001);
	float outline = 0.0;
	float rim = 0.0;
	vec2 dirs[4] = vec2[4](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0));
	for (int i = 0; i < 4; i++) {
		float near_d = (textureLod(scene_depth, uv + dirs[i] * px, 0.0).r - here) * d_scale;
		float mid_d = (textureLod(scene_depth, uv + dirs[i] * px * 2.0, 0.0).r - here) * d_scale;
		// Reversed depth: a negative step means the neighbour lies behind this
		// texel, so this texel is the outer edge of the nearer silhouette.
		float silhouette = smoothstep(0.26, 0.78, -near_d);
		outline = max(outline, silhouette);
		rim = max(rim, silhouette * smoothstep(0.10, 0.70, dot(dirs[i], sun_screen)));
		contour = max(contour, smoothstep(0.36, 1.20, near_d));
		crest = max(crest, smoothstep(0.46, 1.38, -near_d) * (i == 2 ? 1.0 : 0.0));
		// Only darken true small cavities (0.08..0.85m), ignore large open silhouette drops.
		occ += smoothstep(0.07, 0.34, near_d) * (1.0 - smoothstep(0.65, 1.65, near_d)) * 0.085;
		occ += smoothstep(0.14, 0.55, mid_d) * (1.0 - smoothstep(1.10, 2.40, mid_d)) * 0.055;
	}
	float crevice = clamp(occ, 0.0, 0.28) * valid_geo;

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
	float range_z = dot(world.xz, facing);
	float foreground = smoothstep(4.0, 17.5, range_z);
	float backdrop = smoothstep(6.0, 24.0, -range_z);
	float surround = valley * (0.19 + 0.21 * foreground) * clearing;
	// Pixel-art silhouette treatment (Dead Cells: crisp cel-shaded sprites).
	// The key-light side of each mass takes a one-texel rim of warm light; the
	// shaded sides take a selective outline in a deeper, cooler shade of the
	// object's own colour rather than flat black.
	float value = dot(paint, vec3(0.24, 0.65, 0.11));
	float near_field = 1.0 - 0.62 * valley;
	outline *= valid_geo;
	rim *= valid_geo;
	vec3 ink = mix(paint * vec3(0.50, 0.47, 0.64), shade_tint.rgb * 1.6, 0.20);
	paint = mix(paint, ink, outline * (1.0 - rim) * outline_strength * near_field);
	float rim_light = rim * rim_strength * near_field * (0.55 + 0.45 * smoothstep(0.08, 0.40, value));
	paint = mix(paint, paint * 1.34 + edge_tint.rgb * 0.24, rim_light);
	float spark = crest * (1.0 - rim) * smoothstep(0.16, 0.62, value) * (1.0 - 0.72 * valley);
	paint += edge_tint.rgb * spark * 0.10;
	paint *= 1.0 - contour * mix(0.14, 0.08, valley);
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
	vec3 composite = paint * (1.0 - alpha) + premul;
	// Separate the silhouettes with a veil of cool skylight behind the field.
	float distance_fog = valley * clearing * backdrop * (1.0 - 0.30 * smoothstep(0.3, 3.4, surface.y));
	float aerial = distance_fog * (0.36 + 0.18 * wisp);
	composite = mix(composite, horizon_tint.rgb, aerial);
	composite += mist_tint.rgb * 0.09 * distance_fog * low_ground;
	composite *= mix(vec3(1.0), vec3(0.83, 0.91, 1.05), valley * foreground * clearing);
	// Keep broad masses in the periphery painterly at the coarser pitch.
	float luma = dot(composite, vec3(0.24, 0.65, 0.11));
	float tone = floor(luma * 18.0 + 0.5) / 18.0;
	composite += (tone - luma) * 0.46 * valley;
	ALBEDO = max(vec3(0.0), composite);
	ALPHA = valid_geo;
}
