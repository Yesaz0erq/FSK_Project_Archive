// Both the board and the river beyond the fence sample the same field.
// The two world diagonals stay fixed as the camera turns between quarter views.
float ripple_hash(vec2 cell) {
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

vec2 ripple_strokes(vec2 p, float t) {
	// Stagger short, tapered crests. Keep a full virtual pixel at normal zoom.
	vec2 wave = p * vec2(0.64, 2.85);
	wave.x += ripple_hash(vec2(floor(wave.y), 5.7));
	vec2 tile = floor(wave);
	float seed = ripple_hash(tile);
	float phase = 6.28 * seed + t * (0.84 + 0.46 * seed);
	vec2 uv = fract(wave) - 0.5;
	uv += vec2(0.11 * sin(phase), 0.19 * cos(phase * 0.86));
	float width = 0.10 + 0.23 * ripple_hash(tile + 17.2);
	float d = abs(uv.x) / width + abs(uv.y) * 5.3;
	float crest = 1.0 - smoothstep(0.76, 1.04, d);
	float flash = smoothstep(-0.48, 0.90, sin(phase + seed));
	return vec2(crest * flash, (1.0 - smoothstep(0.32, 0.68, d)) * flash);
}

vec3 water_light(vec2 world_xz, vec2 right, float time, int district) {
	float t = floor(time * 10.0) * 0.1;
	vec2 p = vec2(world_xz.x - world_xz.y, world_xz.x + world_xz.y) * 0.70710678;
	float view_mix = smoothstep(-0.32, 0.32, right.x * right.y);
	vec2 glints = vec2(0.0);
	if (view_mix < 1.0) { glints += (1.0 - view_mix) * ripple_strokes(p, t); }
	if (view_mix > 0.0) { glints += view_mix * ripple_strokes(p.yx, t); }

	// Group small strokes into broader pools of reflected skylight, leaving
	// dark intervals between them instead of bright stripes across every tile.
	vec2 q = floor(world_xz * 9.0) / 9.0;
	float gleam = sin(q.x * 1.13 - q.y * 0.61 + 0.82 * sin(q.y * 1.52 + t * 0.25));
	gleam += 0.64 * sin(q.x * 0.46 + q.y * 1.20 - t * 0.19);
	float pool = smoothstep(-0.68, 1.5, gleam);
	// Faceted patches of caustic light, under the brighter short crests.
	vec2 caustic = floor(world_xz * 16.0) / 16.0;
	float ribbon = sin(dot(caustic, vec2(2.4, 1.6)) + t * 0.36 + 0.88 * sin(caustic.y * 2.9));
	ribbon += 0.62 * sin(dot(caustic, vec2(-2.3, 2.1)) - t * 0.28);
	float bend = (1.0 - smoothstep(0.035, 0.17, abs(ribbon - 0.31))) * pool;
	float pool_light = 0.10 * pool + 0.11 * smoothstep(0.71, 0.86, gleam) + 0.11 * bend;
	vec3 sky = vec3(0.16, 0.99, 0.94);
	if (district == 1) { sky = vec3(0.43, 0.87, 0.85); }
	if (district == 2) { sky = vec3(0.62, 0.52, 0.94); }
	if (district == 3) { sky = vec3(0.48, 0.79, 1.00); }
	vec3 tip = district == 2 ? vec3(1.0, 0.62, 0.30) : vec3(0.96, 1.0, 0.86);
	return sky * pool_light + (0.30 + 0.70 * pool) * (0.42 * sky * glints.x + 0.53 * tip * glints.y);
}
