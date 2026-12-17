shader_type sky;
// Terep2GTA: gradiens eg, nap-korong + fenylo, felhok (fbm), csillagok ejjel
uniform vec3 top_col : source_color = vec3(0.14, 0.38, 0.85);
uniform vec3 hor_col : source_color = vec3(0.62, 0.78, 0.95);
uniform vec3 ground_col : source_color = vec3(0.3, 0.3, 0.3);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.95, 0.9);
uniform vec3 cloud_dark : source_color = vec3(0.45, 0.5, 0.6);
uniform float cloud_cover = 0.5;
uniform float star_amt = 0.0;
uniform float sun_boost = 1.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float a = 0.5; float s = 0.0;
	for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = p * 2.02 + vec2(7.3, 1.7); a *= 0.5; }
	return s;
}

void sky() {
	vec3 dir = EYEDIR;
	float h = dir.y;
	vec3 col;
	if (h >= 0.0) col = mix(hor_col, top_col, pow(clamp(h, 0.0, 1.0), 0.5));
	else col = mix(hor_col, ground_col, clamp(-h * 5.0, 0.0, 1.0));
	vec3 sd = LIGHT0_DIRECTION;
	float sdot = max(dot(dir, sd), 0.0);
	vec3 sunc = LIGHT0_COLOR * sun_boost;
	col += sunc * (pow(sdot, 900.0) * 14.0 + pow(sdot, 60.0) * 0.45 + pow(sdot, 6.0) * 0.16);
	if (!AT_CUBEMAP_PASS && h > 0.0) {
		vec2 uv = dir.xz / (h + 0.18) * 0.9 + vec2(TIME * 0.012, TIME * 0.004);
		float d = fbm(uv);
		float c = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.28, d);
		float d2 = fbm(uv + sd.xz * 0.07 / (h + 0.3));
		float lit = clamp(0.55 + (d - d2) * 5.0, 0.0, 1.0);
		vec3 cc = mix(cloud_dark, cloud_lit, lit) ;
		cc += sunc * pow(sdot, 8.0) * 0.35 * (1.0 - c * 0.4);
		float fade = smoothstep(0.0, 0.22, h);
		col = mix(col, cc, c * fade * 0.92);
		if (star_amt > 0.0) {
			vec3 q = floor(dir * 260.0);
			float st = step(0.9988, hash(q.xy + q.z * 17.0));
			col += vec3(st) * star_amt * (1.0 - c) * smoothstep(0.03, 0.3, h);
		}
	}
	COLOR = col;
}
