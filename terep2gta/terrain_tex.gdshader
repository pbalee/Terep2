shader_type spatial;
render_mode unshaded, cull_disabled;
// Az eredeti textúrázott terep: COL.PCX index = 16*sáv + árnyalat; a MAPTEX.PCX 16x16-os blokkjából pixeles zaj.
uniform sampler2D col_idx : filter_nearest, repeat_disable;
uniform sampler2D tex_idx : filter_nearest, repeat_disable;
uniform sampler2D pal : source_color, filter_nearest, repeat_disable;
uniform float map_size = 256.0;
uniform float ss = 6.0;

void fragment() {
	vec2 p = UV * map_size;
	// a SAV (anyag: aszfalt/fu/fold/sziklak) haromszogenkent egyetlen - a haromszog kozeppontjanak terkepi pontjabol
	// (mint a lapos szinezesnel), igy az aszfalt nem 'folyik le' a meredek oldalakon.
	// Az ARNYALAT viszont pixelenkent a terkepbol jon (finom szemcsezes marad).
	ivec2 cell = ivec2(clamp(floor(p), vec2(0.0), vec2(map_size - 1.0)));
	int ci = int(texelFetch(col_idx, cell, 0).r * 255.0 + 0.5);
	int band = int(COLOR.r * 15.0 + 0.5);
	int shade = ci & 15;
	ivec2 sub = ivec2(floor(p * ss)) & ivec2(15);
	int idx = int(texelFetch(tex_idx, ivec2(shade * 16 + sub.x, band * 16 + sub.y), 0).r * 255.0 + 0.5);
	ALBEDO = texelFetch(pal, ivec2(idx, 0), 0).rgb;
}
