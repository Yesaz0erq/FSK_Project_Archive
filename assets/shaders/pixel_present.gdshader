shader_type canvas_item;
render_mode unshaded;

// Physical pixels for the world, logical canvas coordinates for the HUD.
uniform float pixel_scale = 2.0;
uniform vec2 vp_size = vec2(802.0, 482.0);
uniform vec2 texel_offset = vec2(0.0);
uniform vec4 shadow_tint : source_color;
uniform vec4 mid_tint : source_color;
uniform vec4 highlight_tint : source_color;
uniform float bloom_strength : hint_range(0.0, 1.0) = 0.28;
uniform float vignette_strength : hint_range(0.0, 0.6) = 0.24;
// Texel-level local contrast and a gentle S-curve: crisp cluster edges and
// deeper darks without blurring or adding new colours between texels.
uniform float crispness : hint_range(0.0, 0.6) = 0.20;
uniform float contrast : hint_range(0.0, 0.6) = 0.24;

float luma(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

vec2 sample_uv(vec2 xy) {
	return clamp(xy, vec2(0.5), vp_size - 0.5) / vp_size;
}

vec3 highlights(vec3 c) {
	float peak = mix(luma(c), max(max(c.r, c.g), c.b), 0.46);
	return c * smoothstep(0.65, 0.94, peak);
}

void fragment() {
	// Snap residual pan in output space, then crop guard texels. Odd window
	// sizes may clip the outside cells but never stretch an interior cell.
	vec2 border = (vp_size * pixel_scale - round(1.0 / SCREEN_PIXEL_SIZE)) * 0.5;
	vec2 crop = floor(border + texel_offset * vec2(1.0, -1.0) * pixel_scale + 0.5);
	vec2 cell = floor((FRAGCOORD.xy + crop) / pixel_scale) + 0.5;
	vec3 base = textureLod(TEXTURE, cell / vp_size, 0.0).rgb;
	vec3 cross4 = textureLod(TEXTURE, sample_uv(cell + vec2(1.0, 0.0)), 0.0).rgb
		+ textureLod(TEXTURE, sample_uv(cell - vec2(1.0, 0.0)), 0.0).rgb
		+ textureLod(TEXTURE, sample_uv(cell + vec2(0.0, 1.0)), 0.0).rgb
		+ textureLod(TEXTURE, sample_uv(cell - vec2(0.0, 1.0)), 0.0).rgb;
	// Sharpen value only, so edges gain contrast without chromatic fringes.
	float edge = luma(base) - luma(cross4) * 0.25;
	base = max(vec3(0.0), base + vec3(clamp(edge, -0.12, 0.12) * crispness));
	vec3 glow = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		vec2 dir = vec2(i < 2 ? 1.0 : -1.0, i % 2 == 0 ? 1.0 : -1.0);
		glow += highlights(textureLod(TEXTURE, sample_uv(cell + dir), 0.0).rgb) * 0.0675;
		dir = vec2(dir.x + dir.y, dir.x - dir.y) * 0.5;
		glow += highlights(textureLod(TEXTURE, sample_uv(cell + dir), 0.0).rgb) * 0.135;
		glow += highlights(textureLod(TEXTURE, sample_uv(cell + 3.0 * dir), 0.0).rgb) * 0.0475;
	}

	// Preserve hue within a value band. Rounding each channel independently
	// produces coloured freckles in shaded slopes and moving fog.
	float value = luma(base);
	float lift = smoothstep(0.10, 0.53, value);
	float bright = smoothstep(0.46, 0.91, value);
	vec3 pigment = mix(vec3(value), base, mix(0.70, 1.03, lift)) * mid_tint.rgb;
	pigment *= 0.82 + 0.29 * lift;
	pigment += shadow_tint.rgb * (1.0 - lift) * 0.42;
	pigment += (highlight_tint.rgb - vec3(luma(highlight_tint.rgb))) * 0.13 * bright;
	float band = luma(pigment);
	float curved = mix(band, band * band * (3.0 - 2.0 * band), contrast);
	pigment *= curved / max(band, 0.002);
	band = curved;
	float relief = floor(band * 28.0 + 0.5) / 28.0 - band;
	pigment += relief * 0.42 * smoothstep(0.045, 0.20, band);

	vec3 color = max(vec3(0.0), pigment + glow * bloom_strength * (1.0 - 0.8 * bright));
	color /= 1.0 + max(vec3(0.0), color - vec3(0.83)) * 0.64;
	vec2 p = (cell / vp_size - 0.5) * vec2(1.75, 1.52);
	color *= 1.0 - vignette_strength * smoothstep(0.26, 1.24, dot(p, p));
	COLOR = vec4(clamp(color, 0.0, 1.0), 1.0);
}
