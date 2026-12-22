shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

// Dead Cells / BV1Yb421e7UY Pass 1: Pure nearest-neighbor Base Albedo sprite pass.
uniform sampler2D paint : source_color, filter_nearest, repeat_disable;
varying vec3 local_pos;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec3 pigment = textureLod(paint, UV, 0.0).rgb;
	float grit = hash31(floor(local_pos * 46.0));
	float fine = hash31(floor(local_pos * 92.0) + 17.3);
	float speckle = grit * 0.65 + fine * 0.35;
	float root_ao = smoothstep(-0.08, 0.55, local_pos.y);
	ALBEDO = pigment * mix(0.84, 1.04, root_ao) * (0.93 + 0.14 * speckle);
}
