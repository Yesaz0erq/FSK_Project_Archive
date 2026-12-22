shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

// Dead Cells / BV1Yb421e7UY Pass 4: View-space Normal Map sprite pass (with micro-relief).
uniform sampler2D paint : source_color, filter_nearest, repeat_disable;
varying vec3 local_pos;
varying vec2 response;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void vertex() {
	local_pos = VERTEX;
	response = UV2;
}

void fragment() {
	vec2 px = vec2(1.0 / 128.0);
	float metal = smoothstep(0.185, 0.235, response.x);
	float grit = hash31(floor(local_pos * 46.0));
	float fine = hash31(floor(local_pos * 92.0) + 17.3);
	float h0 = luma(textureLod(paint, UV, 0.0).rgb);
	float hx = luma(textureLod(paint, UV + vec2(px.x, 0.0), 0.0).rgb) - h0;
	float hy = luma(textureLod(paint, UV + vec2(0.0, px.y), 0.0).rgb) - h0;
	vec3 dpx = dFdx(VERTEX);
	vec3 dpy = dFdy(VERTEX);
	vec2 duvx = dFdx(UV);
	vec2 duvy = dFdy(UV);
	vec3 n_view = normalize(NORMAL);
	vec3 t_dir = normalize(dpx * duvy.y - dpy * duvx.y + vec3(0.0001));
	vec3 b_dir = normalize(cross(n_view, t_dir) + vec3(0.0001));
	float relief_amp = mix(1.35, 2.25, metal) * 0.26;
	vec3 n = normalize(
		n_view
		- t_dir * (hx * relief_amp + (grit - 0.5) * 0.09)
		- b_dir * (hy * relief_amp + (fine - 0.5) * 0.09)
	);
	// Encode view-space normal (+X right, +Y up, +Z toward camera) into RGB [0,1].
	ALBEDO = clamp(n * 0.5 + 0.5, 0.0, 1.0);
}
