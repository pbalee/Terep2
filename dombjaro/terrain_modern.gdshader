shader_type spatial;
// Modern terep: az eredeti COL.PCX szineibol, finom reszletzajjal es meredek reszeken sziklaval.
uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_disable;
varying vec3 wp;
varying vec3 wn;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float a = 0.5; float s = 0.0;
	for (int i = 0; i < 4; i++) { s += a * vnoise(p); p *= 2.03; a *= 0.5; }
	return s;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 base = texture(albedo_map, UV).rgb;
	float d = fbm(wp.xz * 0.22) * 0.55 + fbm(wp.xz * 1.9) * 0.35 + vnoise(wp.xz * 8.0) * 0.10;
	float slope = 1.0 - wn.y;
	float sat = max(base.r, max(base.g, base.b)) - min(base.r, min(base.g, base.b));
	float asph = 1.0 - smoothstep(0.02, 0.06, sat);
	float fine = vnoise(wp.xz * 5.0) * 0.5 + vnoise(wp.xz * 1.4) * 0.5;
	float dv = mix(d, fine, asph);
	vec3 c = base * mix(0.70 + 0.62 * dv, 0.88 + 0.24 * dv, asph);
	vec3 rock = vec3(0.34, 0.30, 0.26) * (0.65 + 0.7 * fbm(wp.xz * 0.7 + wp.y * 0.3));
	float rm = smoothstep(0.30, 0.52, slope) * smoothstep(0.03, 0.10, sat);
	c = mix(c, rock, rm);
	// finom domborzat-reszlet: zajgradiensbol normal-perturbacio (a nap oldalfenye kiemeli)
	vec2 bp = wp.xz;
	float b0 = vnoise(bp * 2.6) * 0.6 + vnoise(bp * 7.0) * 0.4;
	float bx = vnoise((bp + vec2(0.12, 0.0)) * 2.6) * 0.6 + vnoise((bp + vec2(0.12, 0.0)) * 7.0) * 0.4;
	float bz = vnoise((bp + vec2(0.0, 0.12)) * 2.6) * 0.6 + vnoise((bp + vec2(0.0, 0.12)) * 7.0) * 0.4;
	float amp = mix(1.1, 0.35, asph);
	vec3 wn2 = normalize(wn + vec3(b0 - bx, 0.0, b0 - bz) * amp * 2.2);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn2, 0.0)).xyz);
	ALBEDO = c;
	ROUGHNESS = mix(1.0, 0.62, asph);
	SPECULAR = asph * 0.45;
}
