shader_type canvas_item;
render_mode unshaded;

// The sprite and the two data maps use identical portrait or atlas UVs.
// orm_map contains emissive, roughness and metallic / glass response.
uniform sampler2D normal_map : filter_nearest, repeat_disable;
uniform sampler2D orm_map : filter_nearest, repeat_disable;
uniform vec3 key_dir = vec3(-0.48, 0.56, 0.67);
uniform vec4 key_color : source_color = vec4(1.0, 0.86, 0.68, 1.0);
uniform vec4 rim_color : source_color = vec4(0.34, 0.91, 0.85, 1.0);
uniform vec4 ambient_color : source_color = vec4(0.28, 0.33, 0.46, 1.0);
uniform float key_energy = 1.06;
uniform float rim_energy = 0.64;
varying vec4 modulate_color;

void vertex() {
	// COLOR in fragment() already includes the texture. Keep only the UI
	// modulation here so the albedo and alpha are each applied exactly once.
	modulate_color = COLOR;
}

void fragment() {
	vec4 base = textureLod(TEXTURE, UV, 0.0);
	if (base.a < 0.01) { discard; }
	vec3 raw = textureLod(normal_map, UV, 0.0).rgb * 2.0 - 1.0;
	vec3 n = normalize(vec3(raw.xy, max(raw.z, 0.05)));
	vec3 erm = textureLod(orm_map, UV, 0.0).rgb;
	float polished = erm.b;
	float rough = clamp(erm.g, 0.12, 0.96);
	vec3 l = normalize(key_dir);
	float angle = max(0.0, dot(n, l));
	float bands = 0.24 * smoothstep(0.03, 0.12, angle)
		+ 0.40 * smoothstep(0.31, 0.40, angle)
		+ 0.36 * smoothstep(0.68, 0.77, angle);
	float shade = mix(angle, bands, 0.76);
	vec3 tint = mix(vec3(0.67, 0.84, 1.07), vec3(1.06, 1.0, 0.92), shade);
	vec3 energy = key_color.rgb * key_energy;
	vec3 diffuse = base.rgb * (ambient_color.rgb + shade * tint * energy * (1.0 - 0.23 * polished));

	vec3 h = normalize(l + vec3(0.0, 0.0, 1.0));
	float ndh = max(dot(n, h), 0.0);
	float strip = smoothstep(0.88, 0.95, ndh) * 0.30 + smoothstep(0.972, 0.994, ndh) * 0.70;
	vec3 reflection = mix(vec3(0.70, 0.88, 0.96), base.rgb + vec3(0.20), polished);
	vec3 spec = energy * reflection * strip * mix(0.07, 1.12, polished) * (1.0 - 0.48 * rough);

	vec3 back = normalize(vec3(-l.x, 0.36, -0.10));
	float edge = (1.0 - smoothstep(0.09, 0.45, n.z)) * smoothstep(0.06, 0.76, dot(n, back));
	vec3 rim = rim_color.rgb * rim_energy * edge * mix(0.42, 0.90, polished);
	float pulse = 0.92 + 0.08 * sin(floor(TIME * 8.0) * 0.3875);
	vec3 radiance = diffuse + spec + rim + base.rgb * erm.r * 0.62 * pulse;
	// Compress only the bright shoulder so the enamel still has distinct tones.
	vec3 shoulder = max(radiance - vec3(0.78), vec3(0.0));
	vec3 color = min(radiance, vec3(0.78)) + shoulder / (1.0 + shoulder / 0.22);
	COLOR = vec4(color, base.a) * modulate_color;
}
