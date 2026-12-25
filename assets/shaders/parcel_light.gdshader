shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://assets/shaders/water_reflection.gdshaderinc"

uniform int family = 0;
uniform int district = 0;
uniform sampler2D paint : filter_nearest_mipmap, repeat_disable;
uniform vec2 atlas_corner;
uniform vec2 atlas_span;
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

// The dry parcel lip catches the key on two sides. Restrict the bright
// accent to broken corners so it reads at a distance without drawing a grid.
float parcel_lip(vec2 uv, vec2 p) {
	vec2 edge = vec2(uv.x, 1.0 - uv.y);
	float nearest = min(edge.x, edge.y);
	float along = max(edge.x, edge.y);
	float corner = 1.0 - smoothstep(0.08, 0.30, min(along, 1.0 - along));
	float wear = 0.51 + 0.49 * smoothstep(-0.64, 0.58, sin(p.x * 4.5 - p.y * 2.8));
	return (1.0 - smoothstep(0.019, 0.046, nearest)) * (0.24 + 0.76 * corner) * wear;
}

void fragment() {
	float qt = floor(TIME * 10.0) * 0.1;
	vec2 p = floor(ground * 14.0) / 14.0;
	vec2 atlas_uv = atlas_corner + UV * atlas_span;
	vec3 glow = vec3(0.0);
	if (family < 2 || family == 4) {
		float wet = 1.0;
		if (family != 0) {
			float depth = texture(paint, atlas_uv).a;
			wet = smoothstep(0.22, 0.82, depth) * (family == 4 ? 0.48 : 1.0);
		}
		glow = wet * water_light(ground, INV_VIEW_MATRIX[0].xz, TIME, district);
	} else {
		vec3 lip = district == 3 ? vec3(0.56, 0.82, 1.0) : vec3(1.0, 0.78, 0.46);
		glow = lip * parcel_lip(UV, p) * 0.30;
		if (family == 2) {
			vec3 rock = texture(paint, atlas_uv).rgb;
			float vein = smoothstep(0.05, 0.18, rock.r - rock.b);
			float ember = 0.58 + 0.42 * sin(qt * 1.1 + p.x * 3.7 - p.y * 1.8);
			glow += vec3(1.0, 0.42, 0.14) * vein * ember * 0.56;
		} else if (family == 3) {
			float blade = smoothstep(0.48, 0.74, texture(paint, atlas_uv).g);
			float gust = sin(p.x * 2.7 + p.y * 1.6 - qt * 1.03 + sin(p.y + qt * 0.21));
			glow += vec3(0.91, 1.0, 0.51) * blade * (0.035 + 0.12 * smoothstep(0.46, 1.0, gust));
		}
	}
	ALBEDO = glow;
	ALPHA = 1.0;
}
