shader_type spatial;

// UV.x tags slate, chased brass or glass. All three are opaque so the arch
// receives shadows and writes depth correctly through the drifting mist.
uniform vec4 pane_tint : source_color = vec4(0.25, 0.95, 0.78, 1.0);
uniform vec4 sky_tint : source_color = vec4(0.35, 0.38, 0.52, 1.0);
varying vec3 local;
varying flat float finish;

void vertex() {
	local = VERTEX;
	finish = UV.x;
}

float fleck(vec3 cell) {
	vec3 h = fract(cell * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

// Lead strips are about one pixel thick in the normal orthographic view.
vec3 stained_glass(vec2 p) {
	float x = abs(p.x);
	float y = p.y - 2.04;
	vec3 hue = pane_tint.rgb;
	vec3 jewel = hue.r > hue.g ? vec3(0.31, 1.0, 0.85) : vec3(1.0, 0.71, 0.20);
	vec3 fillet = vec3(0.91, 0.56, 0.22);
	vec3 ink = vec3(0.12, 0.075, 0.13);
	float seed = x * 1.55 + abs(y);
	float halo = length(vec2(x, y * 0.74));
	float leaf = p.y - 0.92 - 0.46 * x - 0.86 * x * x;
	float radii = abs(x - 0.31 * abs(y));
	float facet = 0.24 + 0.20 * step(x, 0.31 * abs(y)) + 0.12 * step(0.0, p.x * y);
	facet += 0.24 * (1.0 - smoothstep(0.16, 0.80, x)) + 0.18 * step(halo, 0.52);
	vec3 color = hue * facet * (0.81 + 0.46 * smoothstep(-1.0, 0.4, y));
	if (radii < 0.028 && halo > 0.52) { color *= 0.38; }
	if (abs(halo - 0.52) < 0.05) { color = halo < 0.52 ? fillet : ink; }

	// Open leaves gather at the foot of a faceted, floating seed.
	if (leaf > -0.08 && leaf < 0.40) {
		color = mix(hue, jewel, leaf > 0.16 ? 0.28 : 0.55) * (0.76 + 0.19 * step(0.16, leaf));
		if (abs(leaf - 0.15) < 0.036) { color = fillet; }
		if (leaf < -0.03 || leaf > 0.34 || x < 0.028) { color = ink; }
	}
	if (seed < 0.60) {
		float light = 0.64 + 0.22 * step(0.0, y) + 0.14 * step(p.x, 0.0);
		color = mix(jewel, vec3(1.0), 0.29 * step(0.0, y)) * light;
		color += jewel * (1.0 - smoothstep(0.0, 0.44, seed)) * 0.22;
		if (seed > 0.39 && p.x < 0.0 && y > 0.0) { color = vec3(1.0, 0.95, 0.76); }
		if (seed > 0.49) { color = ink; }
	}
	// The outer panes and the two shoulders of the halo catch transmitted light.
	float crown = abs(length(vec2(x + 0.42, max(0.0, p.y - 2.25))) - 0.96);
	if (crown < 0.033) { color = mix(hue, fillet, 0.40); }
	float diamond = abs(x - 0.46) + abs(y - 0.02);
	if (diamond < 0.105) { color = diamond < 0.067 ? vec3(1.0, 0.91, 0.58) : ink; }
	color *= 0.93 + 0.14 * fleck(floor(vec3(p.x + p.y * 0.38, p.y, 0.0) * 12.0));
	float pulse = sin(floor(TIME * 8.0) * 0.155 + p.y) * 0.04;
	return color * (1.02 + pulse);
}

void fragment() {
	bool glass = finish > 1.5;
	bool gilt = finish > 0.5 && !glass;
	float foot = smoothstep(-0.15, 0.52, local.y);
	float bounce = (1.0 - smoothstep(0.60, 0.82, abs(local.x))) * foot;
	// Broad chisel strokes and fine weathering remain fixed to the masonry.
	vec3 stone = local * vec3(13.0, 8.0, 14.0);
	float grain = fleck(floor(stone * 2.0));
	float wear = fleck(floor(stone)) * 0.59 + grain * 0.41;
	float patina = 0.74 + 0.13 * floor(wear * 4.0);
	float x = abs(local.x);
	if (local.y > 2.36 && !gilt) {
		vec2 arc = vec2(x + 0.42, local.y - 2.25);
		float angle = atan(arc.y, arc.x) * 5.0;
		patina *= 0.59 + 0.41 * step(0.14, fract(angle));
		if (length(arc) > 1.29) { patina += 0.20; }
	}
	vec3 stone_color = COLOR.rgb * patina;
	if (gilt) { stone_color = mix(stone_color, vec3(0.30, 0.43, 0.38), step(wear, 0.20) * 0.50); }
	ALBEDO = glass ? vec3(0.018) : stone_color * mix(0.56, 0.92, foot);
	METALLIC = gilt ? 0.53 : 0.03;
	ROUGHNESS = (gilt ? 0.28 : 0.79) + (grain - 0.5) * 0.16;
	SPECULAR = glass ? 0.0 : 0.30;
	EMISSION = glass ? stained_glass(local.xy)
		: stone_color * (sky_tint.rgb * 0.26 + (gilt ? 0.28 : 0.08) + pane_tint.rgb * bounce * 0.19);
}
