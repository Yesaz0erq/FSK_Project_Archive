shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 ink : source_color = vec4(1.0, 0.85, 0.52, 1.0);
uniform bool selected = false;

void fragment() {
	// Keep both sides of a bracket above a single screen texel in distant views.
	vec2 edge = min(UV, 1.0 - UV);
	float width = clamp(0.78 * max(fwidth(UV.x), fwidth(UV.y)), 0.026, 0.074);
	float near = min(edge.x, edge.y);
	float far = max(edge.x, edge.y);
	float corner = 1.0 - step(selected ? 0.24 : 0.15, far);
	float rim = 1.0 - step(width, near);
	float mark = max(corner, selected ? 0.53 : 0.16) * rim;
	float notch = (1.0 - step(width * 1.8, near)) * (1.0 - step(width * 1.8, far));
	float keyline = corner * (1.0 - step(width * 1.94, near));
	ALBEDO = mix(vec3(0.04, 0.06, 0.12), mix(ink.rgb, vec3(1.0), notch * 0.52), rim);
	ALPHA = max(mark, 0.68 * keyline) * (0.94 + 0.06 * sin(TIME * 2.8));
}
