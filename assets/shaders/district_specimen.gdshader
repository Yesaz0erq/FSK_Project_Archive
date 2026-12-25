shader_type spatial;

// Atlas layout follows DistrictProps.Paint. Each facet carries a second, painted
// colour: e.g. the ochre shrub and the green seedling share the canopy plate.
// The one material is shared across all districts. Wild specimens receive
// their seasonal colour per instance without making new shader variants.
instance uniform vec4 growing_season : source_color = vec4(1.0);
uniform sampler2D albedo_plates : source_color, filter_nearest_mipmap, repeat_disable;
varying vec2 paint_uv;
varying flat float plate;
varying flat float on_plot;
varying float sky_facing;
varying float local_height;
varying float foliage;
varying vec3 branch_pos;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 axis = abs(NORMAL);
	bool cap = axis.y > max(axis.x, axis.z);
	paint_uv = cap ? VERTEX.xz : (axis.x > axis.z ? vec2(VERTEX.z, -VERTEX.y) : vec2(VERTEX.x, -VERTEX.y));
	if (cap && UV.x > 0.5) { paint_uv = paint_uv.yx; }
	plate = floor(UV2.x + 0.5);
	sky_facing = (MODEL_NORMAL_MATRIX * NORMAL).y;
	local_height = VERTEX.y;
	branch_pos = VERTEX;
	// Test the instance origin, so all facets of a plant share one palette.
	// The rails and the crossing use world-sized meshes at the scene origin.
	vec2 root = abs(MODEL_MATRIX[3].xz);
	on_plot = 1.0 - step(8.8, max(root.x, root.y));
	float qt = floor(TIME * 8.0) / 8.0;
	float gust = sin(dot(world.xz, vec2(0.72, 0.35)) + qt * 1.18) + 0.32 * sin(world.y * 2.5 - qt * 1.67);
	float free_tip = smoothstep(0.0, 0.62, local_height);
	VERTEX.xz += vec2(0.045, 0.029) * gust * UV2.y * free_tip;
}

vec2 plate_uv(vec2 p) {
	vec2 fold = 1.0 - abs(mod(p, 2.0) - 1.0);
	vec2 origin = vec2(mod(plate, 4.0), floor(plate * 0.25)) * 0.25;
	return origin + (16.5 + fold * 31.0) / 256.0;
}

// Chisel broad flecks out of the green. The paired strokes sit in local
// space, so they travel with each branch even while the camera orbits.
vec2 leaf_marks(vec3 point) {
	vec2 p = (point.xz + point.y * vec2(0.45, 0.91)) * vec2(2.38, 3.05);
	p.x += floor(p.y) * 0.47;
	vec2 cell = floor(p);
	vec2 q = fract(p) - 0.5;
	vec3 seed = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	seed += dot(seed, seed.yzx + 31.41);
	float roll = fract((seed.x + seed.y) * seed.z);
	q.y += q.x * (step(0.5, roll) - 0.5);
	float cut = abs(q.x) + 1.55 * abs(q.y);
	float blade = 1.0 - smoothstep(0.32, 0.43, cut);
	return blade * vec2(step(0.71, roll), 1.0 - step(0.26, roll));
}

void fragment() {
	vec2 density = vec2(0.62);
	if (plate == 1.0) { density = vec2(0.58, 0.64); }
	if (plate == 2.0 || plate == 11.0 || plate == 13.0 || plate == 15.0) { density = vec2(1.15); }
	if (plate == 3.0) { density = vec2(0.94, 0.54); }
	if (plate == 4.0) { density = vec2(0.46, 0.60); }
	if (plate == 5.0) { density = vec2(0.91, 0.43); }
	if (plate == 7.0 || plate == 14.0) { density = vec2(0.69, 1.58); }
	if (plate == 9.0 || plate == 10.0) { density = vec2(1.08, 0.95); }

	// Select a whole mip before mirroring. Nearest samples preserve the facet
	// boundaries, while zoomed-out ridges no longer alias into white specks.
	// Fit most of a painted motif onto the smaller leaves and ore faces.
	if (plate == 8.0) { density = vec2(1.32, 0.84); }
	if (plate == 1.0) { density *= 1.0 + on_plot * 0.88; }
	vec2 p = paint_uv * density;
	vec2 dpdx = dFdx(p);
	vec2 dpdy = dFdy(p);
	float span = 31.0 * max(length(dpdx), length(dpdy));
	float lod = step(2.15, span) + step(4.4, span);
	vec3 paint = textureLod(albedo_plates, plate_uv(p), lod).rgb;

	bool bronze = plate == 12.0;
	bool crystal = plate == 5.0 || plate == 11.0 || plate == 13.0;
	bool leaf = plate == 1.0 || plate == 9.0 || plate == 10.0;
	bool luminous = plate == 2.0 || plate == 8.0 || plate == 15.0;
	bool rock = plate == 0.0 || plate == 4.0;
	foliage = leaf ? 1.0 : 0.0;
	float rough = bronze ? 0.29 : (crystal ? 0.23 : (rock ? 0.64 : 0.79));
	if (plate == 6.0 || luminous) { rough = 0.47; }

	// Finite differences in unfolded paint coordinates follow the grain even
	// when the camera turns. Use UV gradients projected on the geometric plane.
	vec2 delta = vec2(exp2(lod) / 31.0, 0.0);
	vec3 du = textureLod(albedo_plates, plate_uv(p + delta.xy), lod).rgb - paint;
	vec3 dv = textureLod(albedo_plates, plate_uv(p + delta.yx), lod).rgb - paint;
	vec3 weights = vec3(0.299, 0.587, 0.114);
	vec2 slope = vec2(dot(du, weights), dot(dv, weights));
	vec3 n = normalize(NORMAL);
	vec3 right = cross(dFdy(VERTEX), n);
	vec3 up = cross(n, dFdx(VERTEX));
	vec3 u = right * dpdx.x + up * dpdy.x;
	vec3 v = right * dpdx.y + up * dpdy.y;
	float side = sign(dot(dFdx(VERTEX), right));
	float relief = side * (leaf ? 0.13 : 0.40) * (1.0 - 0.38 * lod);
	NORMAL = normalize(n - relief * (u * slope.x + v * slope.y) / max(max(length(u), length(v)), 0.000001));

	float top = smoothstep(-0.25, 0.72, sky_facing);
	float raised = smoothstep(-0.08, 0.33, local_height);
	float accent = on_plot * (leaf || luminous || crystal ? 1.0 : 0.0);
	float tint_amount = leaf ? 0.42 : 0.26;
	vec3 pigment = mix(paint, COLOR.rgb, 0.22 + tint_amount * accent);
	// The opaque rock cap carries the colour of the ore underneath it.
	if (plate == 0.0) {
		pigment = mix(pigment, COLOR.rgb, smoothstep(0.24, 0.48, COLOR.r - COLOR.b) * 0.60);
	}
	// The herb and the shrub should remain distinct against warm sand. Keep
	// the shrub's amber tips but shift the sheltered leaves towards burgundy.
	float ochre = leaf ? smoothstep(0.10, 0.25, COLOR.r - COLOR.g) : 0.0;
	pigment = mix(pigment, pigment * vec3(0.95, 0.59, 1.18), ochre * (1.0 - 0.73 * top));
	// Inky undersides, teal reflected light under the leaves, warm cut tips.
	pigment *= mix(vec3(0.68, 0.76, 0.97), vec3(1.0, 1.0, 0.97), top);
	pigment *= mix(0.74, 1.0, raised);
	vec3 bounce = vec3(0.0);
	if (on_plot < 0.5) {
		if (leaf) {
			// Deep blue undersides, jade shoulders and flecks of yellow
			// along the shelf. Bark and flower centres keep a warmer ink.
			vec2 marks = leaf_marks(branch_pos);
			vec3 green = mix(paint, COLOR.rgb, 0.73);
			green *= mix(vec3(0.31, 0.54, 0.84), vec3(1.08, 1.07, 0.99), top);
			green *= 1.0 - 0.33 * marks.y;
			green += vec3(0.23, 0.20, 0.045) * marks.x * top;
			pigment = green * mix(0.65, 1.0, raised);
			bounce = green * vec3(0.055, 0.105, 0.135) * raised * top;
		} else if (plate == 2.0 || plate == 15.0) {
			pigment = mix(pigment, COLOR.rgb, 0.71) * (0.5 + 0.55 * top);
		} else if (plate == 3.0) {
			float seam = fract(p.x * 4.0 + 0.26 * paint.g + p.y * 0.41);
			pigment *= mix(vec3(0.59, 0.55, 0.77), vec3(1.20, 1.12, 1.06), smoothstep(0.08, 0.29, seam));
		}
	}
	if (leaf && on_plot > 0.5) {
		pigment *= growing_season.rgb;
		float frost = (1.0 - growing_season.a) * top * raised;
		pigment = mix(pigment, vec3(0.76, 0.91, 1.0), 0.58 * frost);
		bounce += pigment * vec3(0.17, 0.12, 0.08) * top;
	}
	ALBEDO = pigment;
	METALLIC = bronze ? 0.50 : 0.0;
	ROUGHNESS = clamp(rough + 0.20 * length(slope), 0.18, 0.92);
	SPECULAR = bronze || crystal ? 0.62 : 0.22;
	EMISSION = bounce + pigment * (vec3(0.058, 0.095, 0.165) + accent * vec3(0.06, 0.11, 0.17)) * raised;
	if (luminous) {
		float pulse = sin(floor(TIME * 8.0) * 0.225 + paint_uv.y * 2.0);
		float glow = plate == 8.0 ? 0.56 : (plate == 15.0 ? 0.40 : 0.28);
		// Let the hand-painted fissures carry the hottest part of the glow.
		float core = smoothstep(0.2, 0.88, max(pigment.r, pigment.g));
		if (plate == 8.0) {
			core = max(core, 0.24) * (0.65 + 1.20 * smoothstep(0.34, 0.67, paint.g));
			EMISSION += paint * vec3(0.21, 0.075, 0.06) * raised;
		}
		EMISSION += pigment * core * glow * (1.0 + 0.08 * pulse);
	} else if (plate == 5.0) {
		EMISSION += pigment * vec3(0.06, 0.16, 0.21) * smoothstep(0.25, 1.4, local_height);
	}
}

void light() {
	float facing = dot(NORMAL, LIGHT);
	float angle = max(facing, 0.0);
	// Dead Cells style toon ramp: three hard value steps driven by the
	// painted normal, so relief reads as clean pixel clusters, not gradients.
	float bands = 0.24 * smoothstep(0.04, 0.08, angle)
		+ 0.40 * smoothstep(0.33, 0.37, angle)
		+ 0.36 * smoothstep(0.70, 0.74, angle);
	float shade = mix(angle, bands, 0.92);
	vec3 tint = mix(vec3(0.63, 0.81, 1.08), vec3(1.0, 0.98, 0.90), shade);
	vec3 energy = LIGHT_COLOR * ATTENUATION / PI;
	// Thin leaves transmit a little green light even on the unlit face.
	DIFFUSE_LIGHT += energy * (shade * tint + vec3(0.14, 0.19, 0.10) * foliage * max(-facing, 0.0));

	float gloss = 1.0 - smoothstep(0.28, 0.71, ROUGHNESS);
	float ndh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	float glint = smoothstep(0.90, 0.98, ndh) * 0.24 + smoothstep(0.973, 0.996, ndh) * 0.76;
	float edge = (1.0 - smoothstep(0.09, 0.37, dot(NORMAL, VIEW))) * smoothstep(0.10, 0.55, angle);
	vec3 reflectance = mix(vec3(0.68, 0.88, 1.0), vec3(1.0, 0.79, 0.48), METALLIC * 2.0);
	reflectance = mix(reflectance, vec3(0.70, 0.92, 0.42), foliage);
	SPECULAR_LIGHT += energy * SPECULAR_AMOUNT * reflectance *
		(glint * mix(0.091, 0.57, gloss) + edge * mix(0.19, 0.35, gloss));
}
