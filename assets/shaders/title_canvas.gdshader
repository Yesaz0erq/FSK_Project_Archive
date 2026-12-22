shader_type canvas_item;
render_mode unshaded;

// All ornament is cut on a two-unit grid in the menu's own coordinate system.
// The center is shared with the real controls, even on ultrawide monitors.
uniform vec2 surface_size = vec2(680.0, 960.0);
uniform float panel_center = 263.0;
uniform vec4 glass_color : source_color = vec4(0.42, 0.90, 0.81, 1.0);

float line_at(float distance_to_line) {
	return 1.0 - step(1.1, abs(distance_to_line));
}

void fragment() {
	vec2 px = floor(UV * surface_size * 0.5) * 2.0 + 1.0;
	vec2 p = px - vec2(panel_center, floor(surface_size.y * 0.25) * 2.0);
	float x = abs(p.x);
	float time = floor(TIME * 8.0) * 0.125;
	float pulse = 0.92 + 0.08 * sin(time * 1.5);

	// Indigo glass in shadow. Light falls through two slits onto the arch.
	float arch = -p.y - 430.0 + x * (0.23 + 0.0018 * x);
	float base = p.y - 384.0 + x * (0.12 + 0.0004 * x);
	float rim = max(x - 238.0, max(arch, base));
	float slit = p.x + 0.48 * (p.y + 330.0) - 54.0;
	float rays = 0.34 * (1.0 - smoothstep(24.0, 100.0, abs(slit)))
		+ 0.26 * (1.0 - smoothstep(4.0, 16.0, abs(slit + 66.0)));
	float sky = (1.0 - smoothstep(0.0, 260.0, abs(p.y + 345.0))) * (1.0 - smoothstep(0.0, 250.0, x));
	vec3 ink = vec3(0.037, 0.047, 0.088) + vec3(0.026, 0.040, 0.058) * (1.0 - smoothstep(0.0, 238.0, x));
	ink += (glass_color.rgb * 0.065 + vec3(0.10, 0.071, 0.04) * rays) * sky;
	ink *= 0.68 + 0.32 * (1.0 - smoothstep(-12.0, 2.0, rim));

	// Aged brass surround, stepped flutes and rare polished edges.
	float gleam = smoothstep(0.70, 1.0, sin(p.y * 0.015 - p.x * 0.010 - time * 0.48));
	vec3 brass = mix(vec3(0.31, 0.24, 0.19), vec3(0.97, 0.77, 0.45), 0.35 * sky + 0.48 * gleam);
	ink = mix(ink, brass, line_at(rim) * 0.78);
	ink = mix(ink, brass, line_at(rim + 8.0) * 0.41);
	float clasp = abs(x - 234.0) + abs(abs(p.y) - 258.0) * 0.5;
	ink = mix(ink, brass * 1.25, line_at(clasp - 8.0));
	ink = mix(ink, glass_color.rgb, 1.0 - step(4.0, clasp));

	// Three cut panes on each side of the floating seed echo the archive folios.
	float y = p.y + 350.0;
	float halo = length(vec2(x, y));
	ink += glass_color.rgb * (1.0 - smoothstep(12.0, 88.0, halo)) * 0.17 * pulse;
	float page = y + x * 0.32 - 29.0;
	float panes = step(50.0, halo) * (1.0 - smoothstep(86.0, 130.0, x)) * (1.0 - step(24.0, abs(page)));
	panes *= 1.0 - smoothstep(-30.0, -10.0, arch);
	float facet = floor((page + 24.0) / 16.0);
	vec3 glass = mix(glass_color.rgb, vec3(1.0, 0.68, 0.26), step(1.5, facet));
	ink += glass * panes * (0.12 + 0.065 * facet) * pulse;
	ink = mix(ink, brass * 1.18, panes * line_at(mod(page + 25.0, 16.0) - 1.0));
	ink = mix(ink, brass * 1.2, line_at(halo - 50.0));
	ink = mix(ink, brass * 0.67, line_at(halo - 43.0));
	ink = mix(ink, vec3(1.0, 0.85, 0.60), 1.0 - step(6.0, abs(y) + abs(x - 50.0)));

	// The small lower finial closes the frame without crossing the controls.
	float finial = x + abs(p.y - 332.0);
	ink = mix(ink, brass * 1.28, max(line_at(finial - 16.0), line_at(p.y - 332.0) * step(26.0, x) * (1.0 - smoothstep(40.0, 160.0, x))));
	ink = mix(ink, glass_color.rgb * pulse, 1.0 - step(8.0, finial));

	float alpha = 1.0 - smoothstep(-12.0, 175.0, rim);
	alpha *= 1.0 - smoothstep(panel_center + 244.0, surface_size.x, px.x);
	COLOR = vec4(ink, alpha * 0.966);
}
