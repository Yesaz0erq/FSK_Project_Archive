shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

// Dead Cells / BV1Yb421e7UY Pass 2 & 3 packed mask:
// R = Emissive core mask, G = Speckled grit Roughness, B = Sharp Metallic mask.
varying vec3 local_pos;
varying vec2 response;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	local_pos = VERTEX;
	response = UV2;
}

void fragment() {
	float metal = smoothstep(0.185, 0.235, response.x);
	float glass = smoothstep(0.135, 0.185, response.x) * (1.0 - metal);
	float grit = hash31(floor(local_pos * 46.0));
	float fine = hash31(floor(local_pos * 92.0) + 17.3);
	float speckle = grit * 0.65 + fine * 0.35;
	float rough = mix(0.76, 0.24, metal);
	rough = mix(rough, 0.18, glass);
	rough = clamp(rough + (speckle - 0.5) * mix(0.28, 0.16, metal), 0.12, 0.94);
	float emissive = clamp(response.y, 0.0, 1.0);
	ALBEDO = vec3(emissive, rough, max(metal, glass * 0.55));
}
