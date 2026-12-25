shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

// Atmospheric pixel-striated volumetric god rays (inspired by BV1Yb421e7UY 00:05 & 00:12).
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 radiance : source_color;
uniform float seed = 0.0;
varying vec3 local_position;
varying flat mat3 view_to_column;

void vertex() {
	local_position = VERTEX;
	view_to_column = inverse(mat3(MODELVIEW_MATRIX));
}

void fragment() {
	// Depth in an orthographic camera is affine. Clip the interval where
	// it intersects the bank or a tree, including the nonuniform model scale.
	vec3 view_ray = view_to_column * vec3(0.0, 0.0, -1.0);
	vec3 ray = normalize(view_ray);
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	float visibility = (FRAGCOORD.z - depth) * (1.0 - CLIP_SPACE_FAR)
		* abs(INV_PROJECTION_MATRIX[2][2]) * length(view_ray);
	float a = max(dot(ray.xz, ray.xz), 0.00001);
	float b = dot(local_position.xz, ray.xz);
	float c = dot(local_position.xz, local_position.xz) - 1.0;
	float far_side = (-b + sqrt(max(0.0, b * b - a * c))) / a;
	float end_y = ray.y < 0.0 ? -1.0 : 1.0;
	float far_cap = abs(ray.y) > 0.0001 ? (end_y - local_position.y) / ray.y : 10000.0;
	float length_inside = clamp(min(min(far_side, far_cap), visibility), 0.0, 2.85);
	vec3 mid = local_position + ray * length_inside * 0.5;

	float core = max(0.0, 1.0 - dot(mid.xz, mid.xz));
	float vertical = max(0.0, 1.0 - mid.y * mid.y);
	// Three differently sized slits, fading at the caps of the volume.
	float qt = floor(TIME * 10.0) / 10.0;
	// Project the slit pattern across the beam, even in quarter-turn views.
	vec2 across = normalize(vec2(ray.z, -ray.x) + vec2(0.0001));
	float axis = dot(mid.xz, across);
	float slit = 0.26 + 0.68 * (1.0 - smoothstep(0.08, 0.24, abs(axis + 0.22)))
		+ 0.58 * (1.0 - smoothstep(0.01, 0.07, abs(axis - 0.13)))
		+ 0.48 * (1.0 - smoothstep(0.02, 0.16, abs(axis - 0.44)));
	float shimmer = 0.95 + 0.05 * sin(seed + qt * 0.56 + mid.y * 3.0);
	ALBEDO = radiance.rgb;
	ALPHA = radiance.a * core * vertical * length_inside * slit * shimmer;
}
