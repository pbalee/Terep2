shader_type spatial;
render_mode cull_disabled;
// Fak / fu: szelben lengo lombozat (a lengés a magassaggal no), csucs-szin + peldany-szin
uniform float sway = 0.03;
uniform float h_ref = 7.0;
uniform float backlight = 0.12;
varying vec3 vcol;
void vertex() {
	vec3 o = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float w = TIME * 1.5 + o.x * 0.21 + o.z * 0.17;
	float k = pow(clamp(VERTEX.y / h_ref, 0.0, 1.0), 1.6);
	VERTEX.x += sin(w) * sway * k * h_ref;
	VERTEX.z += cos(w * 0.83) * sway * 0.7 * k * h_ref;
	vcol = COLOR.rgb;
}
void fragment() {
	ALBEDO = pow(vcol, vec3(2.2));
	ROUGHNESS = 0.95;
	BACKLIGHT = ALBEDO * backlight * 3.0;
}
