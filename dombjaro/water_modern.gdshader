shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;
uniform vec3 sky_col : source_color = vec3(0.62, 0.78, 0.95);
uniform vec3 deep_col : source_color = vec3(0.04, 0.26, 0.40);
uniform vec3 shallow_col : source_color = vec3(0.12, 0.48, 0.52);
varying vec3 wp;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = wp.xz;
	float t = TIME;
	float e = 0.35;
	vec2 q1 = p * 0.30 + vec2(t * 0.25, t * 0.11);
	vec2 q2 = p * 0.85 + vec2(-t * 0.18, t * 0.31);
	float n0 = vnoise(q1) + 0.5 * vnoise(q2);
	float nx = vnoise(q1 + vec2(e, 0.0)) + 0.5 * vnoise(q2 + vec2(e, 0.0));
	float nz = vnoise(q1 + vec2(0.0, e)) + 0.5 * vnoise(q2 + vec2(0.0, e));
	vec3 wnrm = normalize(vec3((n0 - nx) * 0.9, 1.0, (n0 - nz) * 0.9));
	NORMAL = normalize((VIEW_MATRIX * vec4(wnrm, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mix(deep_col, shallow_col, 0.35 + 0.3 * n0);
	ROUGHNESS = 0.05;
	SPECULAR = 0.5;
	ALPHA = mix(0.68, 0.95, fres);
	EMISSION = sky_col * fres * 0.18;
}
