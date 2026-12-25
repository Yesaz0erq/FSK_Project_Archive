shader_type spatial;
render_mode cull_disabled;
#include "res://assets/shaders/water_reflection.gdshaderinc"

uniform sampler2D paint_0 : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D paint_1 : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D paint_2 : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D paint_3 : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D paint_4 : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D paint_5 : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D paint_6 : source_color, filter_nearest_mipmap, repeat_disable;
// Each arm carries up to eleven lanes, ordered west to east in river space.
uniform float river_levels[22];
uniform ivec2 mouth_widths = ivec2(1, 1);
uniform int district = 0;

varying vec3 ground;
varying vec3 face;
varying float water_mask;
varying float grit_rough;

float water_level(float reach) {
	int arm = reach < 0.0 ? 0 : 1;
	int width = mouth_widths[arm];
	float lane = clamp((abs(reach) - 3.0) * float(width) - 0.5, 0.0, float(width - 1));
	int left = int(floor(lane));
	return mix(river_levels[arm * 11 + left], river_levels[arm * 11 + int(ceil(lane))], fract(lane));
}

void vertex() {
	if (abs(UV2.y) > 1.0) {
		float u = abs(UV2.y) - 3.0;
		float bank = 1.0 - smoothstep(0.0, 0.5, max(-u, u - 1.0));
		float level = water_level(UV2.y);
		float drop = level < 0.5 ? mix(-0.14, -0.08, level * 2.0) : mix(-0.08, 0.0, level * 2.0 - 1.0);
		VERTEX.y += drop * bank * smoothstep(0.0, 1.5, abs(VERTEX.z) - 8.8);
	}
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face = MODEL_NORMAL_MATRIX * NORMAL;
}

float noise2(vec2 p) {
	vec2 cell = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(ripple_hash(cell), ripple_hash(cell + vec2(1, 0)), f.x),
		mix(ripple_hash(cell + vec2(0, 1)), ripple_hash(cell + vec2(1, 1)), f.x), f.y);
}

vec3 edge_paint(float which, vec2 uv, float lod) {
	if (which < 0.5) { return textureLod(paint_0, uv, lod).rgb; }
	if (which < 1.5) { return textureLod(paint_1, uv, lod).rgb; }
	if (which < 2.5) { return textureLod(paint_2, uv, lod).rgb; }
	if (which < 3.5) { return textureLod(paint_3, uv, lod).rgb; }
	if (which < 4.5) { return textureLod(paint_4, uv, lod).rgb; }
	if (which < 5.5) { return textureLod(paint_5, uv, lod).rgb; }
	return textureLod(paint_6, uv, lod).rgb;
}

// Use the unwrapped UV footprint at repeat seams. Broken strokes stay sharp
// at close range and resolve into clusters when the player zooms out.
float paint_lod(vec2 uv) {
	vec2 extent = max(abs(dFdx(uv)), abs(dFdy(uv))) * vec2(textureSize(paint_0, 0));
	return clamp(log2(max(1.0, max(extent.x, extent.y))) - 0.25, 0.0, 4.0);
}

void fragment() {
	vec2 p = ground.xz;
	float patches = noise2(p * 0.13);
	float flecks = noise2(p * 0.61);
	vec2 slot = vec2(float(district % 2), floor(float(district) / 2.0)) * 0.5 + 2.0 / 512.0;
	vec2 warped = p * vec2(0.085, 0.11) + vec2(0.27 * patches, 0.19 * flecks);
	float span = 252.0 / 512.0;
	vec2 uv = slot + fract(warped) * span;
	float lod = paint_lod(warped * span);

	vec3 earth = textureLod(paint_0, uv, lod).rgb;
	vec3 cover = textureLod(paint_1, uv, lod).rgb;
	vec3 stone = textureLod(paint_4, uv, lod).rgb;
	float slope = 1.0 - clamp(face.y, 0.0, 1.0);
	float vegetation = patches * 0.75 + flecks * 0.25;
	float stream = 0.0;
	float threshold = 0.52;
	if (district == 0) { threshold = 0.32; }
	if (district == 1) { threshold = 0.80; }
	if (district == 2) {
		earth = mix(earth, textureLod(paint_2, uv, lod).rgb, 0.80);
		threshold = 0.82;
	}
	if (district == 3) { threshold = 0.58; }

	vec2 brush = floor(p * 18.0) / 18.0;
	float fringe = vegetation + 0.036 * (noise2(brush * 2.1) - 0.5);
	vec3 pigment = mix(earth, cover, smoothstep(threshold - 0.032, threshold + 0.038, fringe));
	float strata = 0.5 + 0.5 * sin(ground.y * 4.2 + noise2(p * 0.24) * 3.0);
	stone *= 0.82 + 0.18 * step(0.50, strata);
	pigment = mix(pigment, stone, smoothstep(0.08, 0.30, slope));

	// Relief follows broad sediment shelves, leaving painted accents intact.
	float grain = noise2(brush * vec2(1.5, 2.8));
	pigment *= 0.88 + 0.04 * floor(5.0 * flecks);
	// Broken shelves of moss, rock and exposed sand. Both faces of the
	// same shelf share a ridge so the highlights don't float above the soil.
	vec2 shelf_uv = brush * vec2(0.44, 0.89);
	shelf_uv.y += 0.35 * patches + 0.12 * flecks;
	float shelf = noise2(shelf_uv) + 0.16 * (grain - 0.5);
	float cut = smoothstep(0.45, 0.48, shelf);
	float seam = cut * (1.0 - smoothstep(0.49, 0.52, shelf));
	float lip = smoothstep(0.52, 0.54, shelf) * (1.0 - smoothstep(0.54, 0.59, shelf));
	float flint = smoothstep(0.52, 0.79, grain) * smoothstep(0.25, 0.65, flecks);
	vec3 lit = district == 3 ? vec3(0.53, 0.85, 1.0) : vec3(1.0, 0.81, 0.44);
	pigment *= mix(vec3(0.71, 0.80, 0.92), vec3(1.07, 1.04, 0.97), cut);
	pigment *= 1.0 - 0.23 * seam;
	pigment += lit * (0.085 * lip + 0.11 * flint);
	pigment *= 0.92 + 0.13 * grain;

	float across = abs(UV2.y) - 3.0;
	vec2 flow = p * vec2(0.20, 0.22) + vec2(patches * 0.12, 0.0);
	float wet_bank = 0.0;
	float shore_foam = 0.0;
	float water_lod = paint_lod(flow * span);
	float margin_lod = paint_lod(UV);
	if (across >= 0.0 && across <= 1.0) {
		float level = water_level(UV2.y);
		vec2 water_uv = slot + fract(flow) * span;
		vec4 shallow = textureLod(paint_6, water_uv, water_lod);
		vec3 deep = textureLod(paint_3, water_uv, water_lod).rgb;
		float edge_distance = min(across, 1.0 - across);
		float waterline = edge_distance + (flecks - 0.5) * 0.035;
		float shore = smoothstep(0.018, 0.085, waterline);
		shore_foam = smoothstep(0.012, 0.036, waterline) * (1.0 - smoothstep(0.043, 0.068, waterline));
		shore_foam *= smoothstep(0.34, 0.64, grain + 0.26 * flecks);
		float flooded = smoothstep(0.52, 0.99, level);
		float wet = smoothstep(0.12, 0.33, level) * mix(shore, 1.0, flooded);
		// Dampen the stone close to the waterline as the tide falls.
		wet_bank = smoothstep(0.0, 0.18, 0.18 - edge_distance) * (1.0 - wet);
		vec3 dark_water = mix(shallow.rgb, deep, flooded) * 0.84;
		pigment = mix(stone * (1.0 - 0.28 * wet_bank), dark_water, wet);
		stream = wet * mix(0.48 * smoothstep(0.22, 0.82, shallow.a), 1.0, flooded);
	}

	float margin = max(abs(ground.x), abs(ground.z)) - 8.8;
	float transition = smoothstep(0.03, 2.25 + 0.60 * patches, margin);
	if (UV2.x > -0.5) {
		vec3 border = edge_paint(UV2.x, UV, margin_lod);
		pigment = mix(border, pigment, transition);
		float edge_stream = 1.0 - step(0.4, abs(UV2.x - 3.0));
		if (abs(UV2.x - 5.0) < 0.4) { edge_stream = smoothstep(0.22, 0.82, textureLod(paint_5, UV, margin_lod).a); }
		if (UV2.x > 5.5) { edge_stream = 0.48 * smoothstep(0.22, 0.82, textureLod(paint_6, UV, margin_lod).a); }
		stream = mix(edge_stream, stream, transition);
	}

	// Vary the banks in world space. Animate only the wet part of the channel.
	vec2 tilt = vec2((grain - 0.5) * 0.09, (strata - 0.5) * 0.13 * slope);
	vec3 reflection = vec3(0.0);
	if (stream > 0.0) {
		float t = floor(TIME * 10.0) * 0.1;
		vec2 wave = floor(p * 9.0) / 9.0;
		float roll = noise2(wave * vec2(1.2, 2.4) + vec2(0.0, -t * 0.49));
		float chop = noise2(wave * vec2(1.9, 3.6) + vec2(roll - t * 0.28, 0.0));
		tilt = mix(tilt, (vec2(roll, chop) - 0.5) * 0.11, stream);
		reflection = water_light(p, INV_VIEW_MATRIX[0].xz, TIME, district);
	}
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(tilt.x, 0.0, tilt.y));
	float rough = mix(0.88 - 0.15 * grain - 0.24 * wet_bank, 0.54, stream);
	ALBEDO = pigment;
	EMISSION = (reflection + vec3(0.35, 0.74, 0.68) * shore_foam * 0.60 * transition) * stream;
	ROUGHNESS = rough;
	METALLIC = mix(0.05 + 0.12 * wet_bank, 0.12, stream);
	SPECULAR = mix(0.24, 0.16, stream);
	water_mask = stream;
	grit_rough = rough;
}

void light() {
	vec3 n = normalize(NORMAL);
	vec3 l = normalize(LIGHT);
	vec3 v = normalize(VIEW);
	vec3 h = normalize(l + v);

	float ndl = max(0.0, dot(n, l));
	// Terraced toon ramp: hills break into readable planes of value.
	float stepped = 0.25 * smoothstep(0.06, 0.11, ndl)
		+ 0.35 * smoothstep(0.33, 0.39, ndl)
		+ 0.25 * smoothstep(0.61, 0.67, ndl)
		+ 0.15 * smoothstep(0.82, 0.87, ndl);
	float shade = mix(ndl, stepped, 0.80);
	vec3 temp = mix(vec3(0.72, 0.81, 1.12), vec3(1.06, 1.01, 0.95), shade);
	DIFFUSE_LIGHT += shade * temp * LIGHT_COLOR * ATTENUATION / PI;

	// Silky atmospheric specular reflection across wet water & damp stone banks.
	float ndh = max(0.0, dot(n, h));
	float power = mix(16.0, 46.0, 1.0 - grit_rough);
	float spec = pow(ndh, power);
	float crisp = mix(spec, smoothstep(0.22, 0.58, spec), 0.22);
	vec3 f0 = mix(vec3(0.04), vec3(0.038, 0.080, 0.112), water_mask);
	SPECULAR_LIGHT += f0 * crisp * mix(0.20, 0.54, water_mask) * LIGHT_COLOR * ATTENUATION;
}
