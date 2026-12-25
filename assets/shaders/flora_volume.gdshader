shader_type spatial;
render_mode cull_disabled;

// Rigid organ meshes share a padded 4x4 paint atlas. UV2 stores the finish
// code from build_volumes.gd and a mask for the illuminated core.
uniform sampler2D paint : source_color, filter_nearest_mipmap, repeat_disable;
uniform vec4 finish : source_color = vec4(1.0);
varying vec3 local_pos;
varying float polished;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float brass = smoothstep(0.185, 0.210, UV2.x);
	float glass = smoothstep(0.135, 0.150, UV2.x) * (1.0 - brass);
	polished = max(brass, glass * 0.74);
	// Preserve the engraved strokes at close range. Small fittings use whole
	// mips so their colour is stable on the low-resolution orthographic grid.
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	float span = max(length(dx), length(dy)) * 128.0;
	float lod = step(2.3, span) + step(5.0, span);
	vec2 delta = vec2(exp2(lod) / 128.0, 0.0);
	vec3 pigment = textureLod(paint, UV, lod).rgb;
	// Keep the offset taps in the same swatch even on mip 2.
	vec2 limit = (floor(UV * 4.0) + 1.0) * 0.25 - 0.5 * delta.xx;
	vec3 du = textureLod(paint, min(UV + delta.xy, limit), lod).rgb - pigment;
	vec3 dv = textureLod(paint, min(UV + delta.yx, limit), lod).rgb - pigment;
	vec3 weights = vec3(0.299, 0.587, 0.114);
	vec2 slope = vec2(dot(du, weights), dot(dv, weights));

	// Project the texture gradient onto the actual surface. This also handles
	// mirrored UV islands and cylinders without a stored tangent stream.
	vec3 n = normalize(NORMAL);
	vec3 right = cross(dFdy(VERTEX), n);
	vec3 up = cross(n, dFdx(VERTEX));
	vec3 u = right * dx.x + up * dy.x;
	vec3 v = right * dx.y + up * dy.y;
	float side = sign(dot(dFdx(VERTEX), right));
	float relief = side * mix(0.34, 0.48, brass) * (1.0 - 0.37 * lod);
	NORMAL = normalize(n - relief * (u * slope.x + v * slope.y) / max(max(length(u), length(v)), 0.000001));

	float raised = smoothstep(-0.12, 0.48, local_pos.y);
	ALBEDO = pigment * finish.rgb * mix(0.84, 1.0, raised);
	// Retain diffuse colour on brass even when it only reflects the night sky.
	METALLIC = brass * 0.44;
	ROUGHNESS = mix(0.70, 0.24, max(brass, glass)) + 0.12 * min(1.0, length(slope));
	SPECULAR = mix(0.22, 0.62, polished);
	float pulse = 0.92 + 0.08 * sin(floor(TIME * 8.0) * 0.3875 + local_pos.y * 2.5);
	vec3 bounce = vec3(0.16, 0.21, 0.32) + brass * vec3(0.10, 0.075, 0.03);
	EMISSION = ALBEDO * (bounce + UV2.y * 0.54 * pulse);
}

void light() {
	float angle = max(0.0, dot(NORMAL, LIGHT));
	// Toon ramp with hard steps: curved brass and enamel resolve into flat
	// planes of light, mid-tone and shadow on the low-resolution grid.
	float bands = 0.24 * smoothstep(0.04, 0.08, angle)
		+ 0.40 * smoothstep(0.33, 0.37, angle)
		+ 0.36 * smoothstep(0.70, 0.74, angle);
	float shade = mix(angle, bands, 0.92);
	vec3 energy = LIGHT_COLOR * ATTENUATION / PI;
	vec3 tint = mix(vec3(0.67, 0.84, 1.07), vec3(1.06, 1.0, 0.92), shade);
	DIFFUSE_LIGHT += energy * tint * shade;
	// A wide reflected strip and a narrow hot centre separate curved brass
	// and glass from matte enamel. Only the light-facing edge glints.
	float ndh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	float strip = smoothstep(0.88, 0.95, ndh) * 0.30 + smoothstep(0.972, 0.994, ndh) * 0.70;
	float edge = (1.0 - smoothstep(0.10, 0.36, dot(NORMAL, VIEW))) * smoothstep(0.08, 0.50, angle);
	vec3 reflected = mix(vec3(0.46, 0.90, 0.95), ALBEDO + vec3(0.22, 0.19, 0.18), METALLIC * 2.0);
	float glint = strip * mix(0.068, 0.90, polished) + edge * mix(0.21, 0.52, polished);
	SPECULAR_LIGHT += energy * SPECULAR_AMOUNT * reflected * glint * finish.rgb;
}
