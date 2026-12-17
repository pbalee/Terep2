extends "res://main.gd"
# Dombjaro - MODERN (GTA) grafika: ugyanaz a palya (MAP.PCX magassag, COL.PCX szinek), de valodi vilagitassal,
# arnyekokkal, egboltal, koddal, vizzel, fakkal es szikla-tereptargyakkal.

const POOL_SIZE := 48
const SPAWN_PX := Vector2(118, 112)

var sun: DirectionalLight3D
var env: Environment
var obst_pos := PackedVector3Array()      # fak/sziklak helye (x, y, z)
var obst_rad := PackedFloat32Array()      # utkozesi sugar
var pool: Array[CollisionShape3D] = []
var coll_timer := 0.0
var scenery: Array[MultiMeshInstance3D] = []
var grass_nodes: Array[Node] = []
var sky_mat: ShaderMaterial
var water_mat: ShaderMaterial
var lamp_head_mat: StandardMaterial3D
var headlights: Array[SpotLight3D] = []
var tod := 2                                   # 0 hajnal, 1 delben, 2 naplemente, 3 ejszaka
const TOD_NAMES := ["HAJNAL", "DELBEN", "NAPLEMENTE", "EJSZAKA"]
# nap-magassag(fok), nap-szin, nap-energia, eg-teteje, horizont, talaj, felho-vilagos, felho-sotet, felhozet, csillag,
# ambiens szin, ambiens energia, kod szin, kod suruseg, expozicio, glow, fenyszoro, lampa-emisszio, telitettseg
const TODS := [
	[-9.0, Color(1.0, 0.64, 0.45), 1.05, Color(0.16, 0.26, 0.56), Color(1.0, 0.60, 0.44), Color(0.26, 0.2, 0.2), Color(1.0, 0.78, 0.65), Color(0.42, 0.40, 0.55), 0.5, 0.0,
		Color(0.58, 0.55, 0.62), 0.50, Color(0.92, 0.66, 0.56), 0.0010, 1.0, 0.55, false, 1.5, 1.12],
	[-58.0, Color(1.0, 0.96, 0.88), 1.05, Color(0.13, 0.36, 0.84), Color(0.64, 0.79, 0.96), Color(0.34, 0.36, 0.34), Color(1.0, 1.0, 1.0), Color(0.55, 0.62, 0.74), 0.55, 0.0,
		Color(0.58, 0.66, 0.80), 0.50, Color(0.72, 0.82, 0.94), 0.0005, 0.88, 0.0, false, 0.2, 1.14],
	[-13.0, Color(1.0, 0.66, 0.34), 1.40, Color(0.14, 0.24, 0.56), Color(1.0, 0.55, 0.28), Color(0.3, 0.22, 0.2), Color(1.0, 0.72, 0.5), Color(0.38, 0.34, 0.5), 0.55, 0.0,
		Color(0.66, 0.58, 0.52), 0.52, Color(0.96, 0.62, 0.40), 0.0008, 1.02, 0.7, false, 1.5, 1.14],
	[-28.0, Color(0.55, 0.66, 1.0), 0.55, Color(0.008, 0.016, 0.06), Color(0.05, 0.08, 0.18), Color(0.02, 0.03, 0.05), Color(0.32, 0.38, 0.55), Color(0.05, 0.07, 0.14), 0.35, 1.0,
		Color(0.20, 0.27, 0.46), 0.85, Color(0.05, 0.07, 0.15), 0.0009, 1.3, 0.9, true, 7.0, 1.0],
]

func _init() -> void:
	is_modern = true
	baked_shade = false

func _ready() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_2X
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	super()

# ---------------------------------------------------------------- terep
func _build_heights(mp: Dictionary) -> void:
	super(mp)
	for _i in 2:                       # finom simitas: nincs lepcsos terasz, az elrendezes marad
		var out := hmap.duplicate()
		for y in range(1, MAP_H - 1):
			for x in range(1, MAP_W - 1):
				var sm := 0.0
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						sm += hmap[(y + dy) * MAP_W + x + dx]
				out[y * MAP_W + x] = sm / 9.0
		hmap = out

func _build_world() -> void:
	_setup_environment()
	_build_terrain()
	_build_water()
	_build_walls()
	_scatter_scenery()
	_scatter_grass()
	_scatter_lamps()
	_make_pool()
	_apply_mode()

func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new(); sky_mat = ShaderMaterial.new(); sky_mat.shader = load("res://sky_gta.gdshader")
	sky.sky_material = sky_mat; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.glow_hdr_threshold = 1.0; env.glow_bloom = 0.04; env.glow_intensity = 0.8; env.glow_strength = 1.0
	env.fog_enabled = true; env.fog_sky_affect = 0.35
	env.fog_sun_scatter = 0.25
	env.adjustment_enabled = true; env.adjustment_contrast = 1.06
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-13, -50, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 210.0
	sun.shadow_bias = 0.03; sun.shadow_normal_bias = 0.9
	add_child(sun)

	# vignetta: finom sotetedes a kep szelen (filmes hatas)
	var vl := CanvasLayer.new(); vl.layer = -1; add_child(vl)
	var vr := ColorRect.new(); vr.set_anchors_preset(Control.PRESET_FULL_RECT); vr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vm := ShaderMaterial.new(); vm.shader = load("res://vignette.gdshader"); vr.material = vm
	vl.add_child(vr)

	if FileAccess.file_exists("user://tod.txt"):
		tod = clampi(int(FileAccess.get_file_as_string("user://tod.txt")), 0, 3)
	if OS.has_environment("TEREP_TOD"): tod = int(OS.get_environment("TEREP_TOD"))
	_apply_tod()

# napszak valtas (T / IDO gomb)
func _cycle_tod() -> void:
	tod = (tod + 1) % TODS.size()
	var f := FileAccess.open("user://tod.txt", FileAccess.WRITE)
	if f: f.store_string(str(tod))
	_apply_tod()

func _apply_tod() -> void:
	var p: Array = TODS[tod]
	sun.rotation_degrees = Vector3(p[0], -50, 0)
	sun.light_color = p[1]; sun.light_energy = p[2]
	sky_mat.set_shader_parameter("top_col", p[3]); sky_mat.set_shader_parameter("hor_col", p[4]); sky_mat.set_shader_parameter("ground_col", p[5])
	sky_mat.set_shader_parameter("cloud_lit", p[6]); sky_mat.set_shader_parameter("cloud_dark", p[7])
	sky_mat.set_shader_parameter("cloud_cover", p[8]); sky_mat.set_shader_parameter("star_amt", p[9])
	env.ambient_light_color = p[10]; env.ambient_light_energy = p[11]
	env.fog_light_color = p[12]; env.fog_density = p[13]
	env.tonemap_exposure = p[14]
	env.glow_enabled = textured and float(p[15]) > 0.0
	env.glow_intensity = 0.8 * float(p[15])
	env.adjustment_saturation = p[18]
	for hl in headlights: hl.visible = p[16]
	if lamp_head_mat != null: lamp_head_mat.emission_energy_multiplier = p[17]
	if water_mat != null: water_mat.set_shader_parameter("sky_col", (p[4] as Color).lerp(p[3], 0.4))

func _make_albedo() -> ImageTexture:
	var n := MAP_W * MAP_H
	var r := PackedFloat32Array(); var g := PackedFloat32Array(); var b := PackedFloat32Array()
	r.resize(n); g.resize(n); b.resize(n)
	for y in MAP_H:
		for x in MAP_W:
			var c := Pcx.color_of(col, _col_idx(x, y))
			match surf[y * MAP_W + x]:
				1: c = c.lerp(Color(0.15, 0.30, 0.09), 0.40)
				2: c = c.lerp(Color(0.36, 0.29, 0.20), 0.30)
				3: c = Color(0.30, 0.33, 0.28)           # tomeder (viz alatt latszik)
			r[y * MAP_W + x] = c.r; g[y * MAP_W + x] = c.g; b[y * MAP_W + x] = c.b
	var out := PackedByteArray(); out.resize(n * 3)
	for y in MAP_H:
		for x in MAP_W:
			var sr := 0.0; var sg := 0.0; var sb := 0.0; var cnt := 0.0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var xx := clampi(x + dx, 0, MAP_W - 1); var yy := clampi(y + dy, 0, MAP_H - 1)
					var w := 2.0 if (dx == 0 and dy == 0) else 1.0
					sr += r[yy * MAP_W + xx] * w; sg += g[yy * MAP_W + xx] * w; sb += b[yy * MAP_W + xx] * w; cnt += w
			var o := (y * MAP_W + x) * 3
			out[o] = int(clampf(sr / cnt, 0, 1) * 255.0); out[o + 1] = int(clampf(sg / cnt, 0, 1) * 255.0); out[o + 2] = int(clampf(sb / cnt, 0, 1) * 255.0)
	var img := Image.create_from_data(MAP_W, MAP_H, false, Image.FORMAT_RGB8, out)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _build_terrain() -> void:
	var verts := PackedVector3Array(); var norms := PackedVector3Array(); var uvs := PackedVector2Array()
	verts.resize(MAP_W * MAP_H); norms.resize(MAP_W * MAP_H); uvs.resize(MAP_W * MAP_H)
	for y in MAP_H:
		for x in MAP_W:
			var i := y * MAP_W + x
			verts[i] = Vector3((x - MAP_W * 0.5) * CELL, hmap[i], (y - MAP_H * 0.5) * CELL)
			var hl := hmap[y * MAP_W + maxi(x - 1, 0)]; var hr := hmap[y * MAP_W + mini(x + 1, MAP_W - 1)]
			var hu := hmap[maxi(y - 1, 0) * MAP_W + x]; var hd := hmap[mini(y + 1, MAP_H - 1) * MAP_W + x]
			norms[i] = Vector3(hl - hr, 2.0 * CELL, hu - hd).normalized()
			uvs[i] = Vector2((x + 0.5) / MAP_W, (y + 0.5) / MAP_H)
	var idx := PackedInt32Array(); idx.resize((MAP_W - 1) * (MAP_H - 1) * 6)
	var k := 0
	for y in MAP_H - 1:
		for x in MAP_W - 1:
			var a := y * MAP_W + x; var b := a + 1; var c := a + MAP_W; var d := c + 1
			idx[k] = a; idx[k + 1] = b; idx[k + 2] = d
			idx[k + 3] = a; idx[k + 4] = d; idx[k + 5] = c
			k += 6
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_NORMAL] = norms; arr[Mesh.ARRAY_TEX_UV] = uvs; arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var m := ShaderMaterial.new(); m.shader = load("res://terrain_modern.gdshader")
	m.set_shader_parameter("albedo_map", _make_albedo())
	var mi := MeshInstance3D.new(); mi.mesh = mesh; mi.material_override = m
	add_child(mi)

	# utkozes: magassagterkep-alak, ugyanabbol az (simitott) adatbol
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new(); var hs := HeightMapShape3D.new()
	hs.map_width = MAP_W; hs.map_depth = MAP_H; hs.map_data = hmap
	cs.shape = hs; cs.scale = Vector3(CELL, 1.0, CELL)
	body.add_child(cs); body.position = Vector3(-0.5 * CELL, 0, -0.5 * CELL)
	var pm := PhysicsMaterial.new(); pm.friction = 1.0; body.physics_material_override = pm
	add_child(body)

func _build_walls() -> void:
	var half := Vector2(MAP_W, MAP_H) * CELL * 0.5
	for s in [[Vector3(half.x, 100, 0), Vector3(1, 400, MAP_H * CELL)], [Vector3(-half.x, 100, 0), Vector3(1, 400, MAP_H * CELL)],
			  [Vector3(0, 100, half.y), Vector3(MAP_W * CELL, 400, 1)], [Vector3(0, 100, -half.y), Vector3(MAP_W * CELL, 400, 1)]]:
		var wb := StaticBody3D.new(); var wc := CollisionShape3D.new(); var bs := BoxShape3D.new()
		bs.size = s[1]; wc.shape = bs; wb.add_child(wc); wb.position = s[0]; add_child(wb)

# ---------------------------------------------------------------- viz
func _build_water() -> void:
	water_mat = null
	var lake := PackedInt32Array(); lake.resize(MAP_W * MAP_H); lake.fill(-1)
	var levels: Array[float] = []
	var id := 0
	for sy in MAP_H:
		for sx in MAP_W:
			if surf[sy * MAP_W + sx] != 3 or lake[sy * MAP_W + sx] != -1: continue
			var stack: Array[Vector2i] = [Vector2i(sx, sy)]; lake[sy * MAP_W + sx] = id
			var minh := hmap[sy * MAP_W + sx]
			while not stack.is_empty():
				var p: Vector2i = stack.pop_back()
				minh = minf(minh, hmap[p.y * MAP_W + p.x])
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = p + d
					if q.x < 0 or q.y < 0 or q.x >= MAP_W or q.y >= MAP_H: continue
					if surf[q.y * MAP_W + q.x] == 3 and lake[q.y * MAP_W + q.x] == -1:
						lake[q.y * MAP_W + q.x] = id; stack.append(q)
			levels.append(minh + 0.5); id += 1
	if id == 0: return
	# celle jeloles + 1 cellas bovites (a part alatt eltunik)
	var cell_lake := PackedInt32Array(); cell_lake.resize(MAP_W * MAP_H); cell_lake.fill(-1)
	for y in MAP_H:
		for x in MAP_W:
			var l := lake[y * MAP_W + x]
			if l < 0: continue
			for dy in range(-1, 1):
				for dx in range(-1, 1):
					var cx := x + dx; var cy := y + dy
					if cx < 0 or cy < 0 or cx >= MAP_W - 1 or cy >= MAP_H - 1: continue
					if cell_lake[cy * MAP_W + cx] == -1: cell_lake[cy * MAP_W + cx] = l
	var vs := PackedVector3Array(); var ns := PackedVector3Array()
	for y in MAP_H - 1:
		for x in MAP_W - 1:
			var l := cell_lake[y * MAP_W + x]
			if l < 0: continue
			var h := levels[l]
			var lo := minf(minf(hmap[y * MAP_W + x], hmap[y * MAP_W + x + 1]), minf(hmap[(y + 1) * MAP_W + x], hmap[(y + 1) * MAP_W + x + 1]))
			if lo > h - 0.05: continue
			var p00 := Vector3((x - MAP_W * 0.5) * CELL, h, (y - MAP_H * 0.5) * CELL)
			var p10 := p00 + Vector3(CELL, 0, 0); var p01 := p00 + Vector3(0, 0, CELL); var p11 := p00 + Vector3(CELL, 0, CELL)
			for v in [p00, p10, p11, p00, p11, p01]:
				vs.append(v); ns.append(Vector3.UP)
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs; arr[Mesh.ARRAY_NORMAL] = ns
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var m := ShaderMaterial.new(); m.shader = load("res://water_modern.gdshader"); water_mat = m
	var mi := MeshInstance3D.new(); mi.mesh = mesh; mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

# ---------------------------------------------------------------- tereptargyak
func _add_cone(st: SurfaceTool, y0: float, r0: float, y1: float, r1: float, segs: int, c0: Color, c1: Color) -> void:
	for i in segs:
		var a0 := TAU * i / segs; var a1 := TAU * (i + 1) / segs
		var p00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0); var p01 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
		var p10 := Vector3(cos(a0) * r1, y1, sin(a0) * r1); var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
		for t in [[p00, p01, p11, c0, c0, c1], [p00, p11, p10, c0, c1, c1]]:
			for j in 3:
				st.set_color(t[3 + j]); st.add_vertex(t[j])

func _hash3(a: int, b: int, c: int) -> float:
	return fposmod(sin(float(a) * 12.9898 + float(b) * 78.233 + float(c) * 37.719) * 43758.5453, 1.0)

func _add_blob(st: SurfaceTool, center: Vector3, radius: float, jit: float, c0: Color, c1: Color, seed_v: int) -> void:
	var segs := 7; var rings := 5
	var grid: Array = []
	for j in rings + 1:
		var row: Array = []
		var phi := PI * j / rings
		for i in segs:
			var th := TAU * i / segs
			var dir := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var rr := radius * (1.0 + (_hash3(seed_v, i, j) - 0.5) * 2.0 * jit)
			row.append(center + dir * rr)
		grid.append(row)
	for j in rings:
		for i in segs:
			var i2 := (i + 1) % segs
			var a: Vector3 = grid[j][i]; var b: Vector3 = grid[j][i2]; var c: Vector3 = grid[j + 1][i2]; var d: Vector3 = grid[j + 1][i]
			for t in [[a, b, c], [a, c, d]]:
				for v in t:
					st.set_color(c0.lerp(c1, clampf((v.y - center.y) / radius * 0.5 + 0.5, 0.0, 1.0))); st.add_vertex(v)

func _pine_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark := Color(0.30, 0.20, 0.12)
	_add_cone(st, 0.0, 0.30, 1.9, 0.20, 6, bark, bark)
	var dark := Color(0.04, 0.15, 0.07); var light := Color(0.09, 0.26, 0.11)
	for t in [[1.0, 2.1, 3.5], [2.4, 1.7, 4.7], [3.6, 1.25, 5.8], [4.6, 0.8, 7.0]]:
		_add_cone(st, t[0], t[1], t[2], 0.0, 8, dark, light)
	st.generate_normals()
	return st.commit()

func _leaf_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark := Color(0.34, 0.24, 0.15)
	_add_cone(st, 0.0, 0.38, 3.0, 0.22, 6, bark, bark)
	var dark := Color(0.09, 0.22, 0.06); var light := Color(0.21, 0.40, 0.11)
	_add_blob(st, Vector3(0, 4.0, 0), 2.0, 0.18, dark, light, 1)
	_add_blob(st, Vector3(1.1, 3.3, 0.6), 1.5, 0.2, dark, light, 2)
	_add_blob(st, Vector3(-1.0, 3.5, -0.5), 1.4, 0.2, dark, light, 3)
	st.generate_normals()
	return st.commit()

func _rock_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_blob(st, Vector3.ZERO, 1.0, 0.32, Color(0.30, 0.28, 0.26), Color(0.52, 0.49, 0.45), 9)
	st.generate_normals()
	return st.commit()

func _foliage_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = true
	m.roughness = 0.95; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _wind_material(sway: float, h_ref: float) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://foliage_wind.gdshader")
	m.set_shader_parameter("sway", sway); m.set_shader_parameter("h_ref", h_ref)
	return m

# a tereptargyak 128 m-es csombokre bontva: igy a lathatosagi tavolsag csomboknent szamit
# (egyetlen nagy MultiMesh-nel a teljes erdo egyszerre tunt el, ha a kamera messze volt a kozeppontjatol)
func _make_multimesh(mesh: Mesh, xforms: Array[Transform3D], colors: Array[Color], end_range: float, mat: Material = null, chunk := 128.0) -> MultiMeshInstance3D:
	var CH := chunk
	var last: MultiMeshInstance3D = null
	if xforms.is_empty(): return null
	var groups := {}
	for i in xforms.size():
		var o := xforms[i].origin
		var key := Vector2i(floori(o.x / CH), floori(o.z / CH))
		if not groups.has(key): groups[key] = []
		(groups[key] as Array).append(i)
	for key in groups:
		var ids: Array = groups[key]
		var centre := Vector3((key.x + 0.5) * CH, 0.0, (key.y + 0.5) * CH)
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
		mm.mesh = mesh; mm.instance_count = ids.size()
		for n in ids.size():
			var t := xforms[ids[n]]
			t.origin -= centre
			mm.set_instance_transform(n, t); mm.set_instance_color(n, colors[ids[n]])
		var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm; mmi.material_override = mat if mat != null else _foliage_material()
		mmi.position = centre
		mmi.visibility_range_end = end_range + CH; mmi.visibility_range_end_margin = 50.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		add_child(mmi); scenery.append(mmi); last = mmi
		if mat != null and mat.get_meta("grass", false): grass_nodes.append(mmi)
	return last

func _scatter_scenery() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 1996
	var nz := FastNoiseLite.new(); nz.seed = 7; nz.frequency = 0.045; nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	var spawn_w := Vector2((SPAWN_PX.x - MAP_W * 0.5) * CELL, (SPAWN_PX.y - MAP_H * 0.5) * CELL)
	var px: Array[Transform3D] = []; var pc: Array[Color] = []
	var lx: Array[Transform3D] = []; var lc: Array[Color] = []
	var rx: Array[Transform3D] = []; var rc: Array[Color] = []
	for y in range(3, MAP_H - 3):
		for x in range(3, MAP_W - 3):
			var k := surf[y * MAP_W + x]
			if k == 3: continue
			var sl := Vector2((hmap[y * MAP_W + x + 1] - hmap[y * MAP_W + x - 1]) / (2.0 * CELL), (hmap[(y + 1) * MAP_W + x] - hmap[(y - 1) * MAP_W + x]) / (2.0 * CELL)).length()
			var forest := clampf((nz.get_noise_2d(x, y) + 0.05) * 2.6, 0.0, 1.0)
			var wx := (x + rng.randf_range(-0.5, 0.5) - MAP_W * 0.5) * CELL
			var wz := (y + rng.randf_range(-0.5, 0.5) - MAP_H * 0.5) * CELL
			if Vector2(wx, wz).distance_to(spawn_w) < 45.0: continue
			var near_road := false
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					if surf[(y + dy) * MAP_W + x + dx] == 0: near_road = true
			if near_road: continue
			var wy := ground_y(wx, wz)
			var basis := Basis(Vector3.UP, rng.randf() * TAU)
			if (k == 1 and sl < 0.6 and rng.randf() < 0.012 + 0.30 * forest) or (k == 2 and sl < 0.5 and rng.randf() < 0.05 * forest):
				var s := rng.randf_range(0.85, 1.7)
				var tint := Color(rng.randf_range(0.85, 1.1), rng.randf_range(0.9, 1.1), rng.randf_range(0.85, 1.05))
				var t := Transform3D(basis.scaled(Vector3(s, s * rng.randf_range(0.9, 1.15), s)), Vector3(wx, wy - 0.1, wz))
				if rng.randf() < 0.62 or k == 2: px.append(t); pc.append(tint)
				else: lx.append(t); lc.append(tint)
				obst_pos.append(Vector3(wx, wy, wz)); obst_rad.append(0.42 * s)
			elif (k == 2 and sl > 0.25 and rng.randf() < 0.035) or (k != 0 and rng.randf() < 0.004):
				var s := rng.randf_range(0.7, 3.2)
				var t := Transform3D(basis.scaled(Vector3(s, s * rng.randf_range(0.5, 0.85), s * rng.randf_range(0.8, 1.2))), Vector3(wx, wy + s * 0.15, wz))
				rx.append(t); rc.append(Color(rng.randf_range(0.8, 1.1), rng.randf_range(0.8, 1.05), rng.randf_range(0.8, 1.0)))
				if s > 1.3:
					obst_pos.append(Vector3(wx, wy, wz)); obst_rad.append(0.85 * s)
	_make_multimesh(_pine_mesh(), px, pc, 520.0, _wind_material(0.028, 7.0))
	_make_multimesh(_leaf_mesh(), lx, lc, 520.0, _wind_material(0.022, 5.5))
	_make_multimesh(_rock_mesh(), rx, rc, 420.0)

# ful-bokrok: keresztezett szirmok, szelben lengnek; csak a kozelben latszanak (64 m-es csombok, 125 m lathatosag)
func _grass_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := Color(0.20, 0.30, 0.08); var tip := Color(0.55, 0.66, 0.24)
	for r in 3:
		var a := PI * r / 3.0
		var dx := Vector3(cos(a), 0, sin(a))
		var bw := 0.5; var tw := 0.14; var hh := 0.55 + 0.1 * r
		var p0 := dx * -bw; var p1 := dx * bw; var p2 := dx * tw + Vector3(0, hh, 0); var p3 := dx * -tw + Vector3(0, hh, 0)
		for t in [[p0, p1, p2, base, base, tip], [p0, p2, p3, base, tip, tip]]:
			for j in 3:
				st.set_color(t[3 + j]); st.add_vertex(t[j])
	st.generate_normals()
	var m := st.commit()
	return m

func _scatter_grass() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 424
	var gx: Array[Transform3D] = []; var gc: Array[Color] = []
	for y in range(3, MAP_H - 3):
		for x in range(3, MAP_W - 3):
			if surf[y * MAP_W + x] != 1: continue
			var near_road := false
			for dd in [[-1, 0], [1, 0], [0, -1], [0, 1]]:
				if surf[(y + dd[1]) * MAP_W + x + dd[0]] == 0: near_road = true
			if near_road: continue
			for n in 4:
				if rng.randf() > [0.95, 0.75, 0.55, 0.35][n]: continue
				var wx := (x + rng.randf_range(-0.5, 0.5) - MAP_W * 0.5) * CELL
				var wz := (y + rng.randf_range(-0.5, 0.5) - MAP_H * 0.5) * CELL
				var s := rng.randf_range(0.8, 1.7)
				gx.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.3), s)), Vector3(wx, ground_y(wx, wz) - 0.05, wz)))
				var gcol := ground_color(wx, wz)
				var lum := maxf(gcol.r, maxf(gcol.g, gcol.b))
				gc.append(Color(0.75 + gcol.r * 0.9, 0.85 + gcol.g * 0.7, 0.6 + gcol.b * 0.5).lerp(Color.WHITE, 0.25) * rng.randf_range(0.85, 1.12))
	var gm := _wind_material(0.12, 0.8)
	gm.set_meta("grass", true)
	_make_multimesh(_grass_mesh(), gx, gc, 125.0, gm, 64.0)

# utcai lampak az aszfalt szelen (ejjel izzo fej, bloom-mal)
func _scatter_lamps() -> void:
	var post_st := SurfaceTool.new(); post_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var metal := Color(0.20, 0.21, 0.23)
	_add_cone(post_st, 0.0, 0.11, 6.2, 0.07, 6, metal, metal)
	_add_cone(post_st, 0.0, 0.18, 0.5, 0.11, 6, metal, metal)
	# kar (vizszintes, +X fele)
	for i in 6:
		var a0 := TAU * i / 6; var a1 := TAU * (i + 1) / 6
		var y0 := 6.0; var y1 := 6.2
		var q0 := Vector3(0, y0 + sin(a0) * 0.05, cos(a0) * 0.05); var q1 := Vector3(0, y0 + sin(a1) * 0.05, cos(a1) * 0.05)
		var q2 := Vector3(1.5, y1 + sin(a1) * 0.04, cos(a1) * 0.04); var q3 := Vector3(1.5, y1 + sin(a0) * 0.04, cos(a0) * 0.04)
		for t in [[q0, q1, q2], [q0, q2, q3]]:
			for v in t:
				post_st.set_color(metal); post_st.add_vertex(v)
	post_st.generate_normals()
	var head_st := SurfaceTool.new(); head_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hc := Color(1, 1, 1)
	var hx0 := 1.05; var hx1 := 1.95; var hy := 6.12; var hz := 0.18
	var corners := [Vector3(hx0, hy, -hz), Vector3(hx1, hy, -hz), Vector3(hx1, hy, hz), Vector3(hx0, hy, hz)]
	for t in [[0, 1, 2], [0, 2, 3]]:
		for j in t:
			head_st.set_color(hc); head_st.add_vertex(corners[j])
	for t in [[0, 2, 1], [0, 3, 2]]:
		for j in t:
			head_st.set_color(hc); head_st.add_vertex(corners[j] + Vector3(0, 0.02, 0))
	head_st.generate_normals()
	var pm := StandardMaterial3D.new(); pm.vertex_color_use_as_albedo = true; pm.roughness = 0.6; pm.metallic = 0.4; pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	lamp_head_mat = StandardMaterial3D.new()
	lamp_head_mat.albedo_color = Color(0.95, 0.9, 0.75)
	lamp_head_mat.emission_enabled = true; lamp_head_mat.emission = Color(1.0, 0.82, 0.52); lamp_head_mat.emission_energy_multiplier = 1.5
	lamp_head_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var lx: Array[Transform3D] = []; var lc: Array[Color] = []
	var spawn_w := Vector2((SPAWN_PX.x - MAP_W * 0.5) * CELL, (SPAWN_PX.y - MAP_H * 0.5) * CELL)
	for y in range(4, MAP_H - 4):
		for x in range(4, MAP_W - 4):
			if surf[y * MAP_W + x] != 0 or (x * 7 + y * 13) % 9 != 0: continue
			var dir := Vector2.ZERO
			for dd in [[-2, 0], [2, 0], [0, -2], [0, 2]]:
				if surf[(y + dd[1]) * MAP_W + x + dd[0]] != 0: dir = Vector2(-dd[0], -dd[1]).normalized()   # az ut belseje fele
			if dir == Vector2.ZERO: continue
			var wx := (x - MAP_W * 0.5) * CELL - dir.x * 2.2
			var wz := (y - MAP_H * 0.5) * CELL - dir.y * 2.2
			if surf[clampi(int(wz / CELL + MAP_H * 0.5), 0, MAP_H - 1) * MAP_W + clampi(int(wx / CELL + MAP_W * 0.5), 0, MAP_W - 1)] == 3: continue
			# a +X tengely az ut fele nezzen
			var ang := atan2(-dir.y, dir.x)
			var t := Transform3D(Basis(Vector3.UP, ang), Vector3(wx, ground_y(wx, wz) - 0.1, wz))
			lx.append(t); lc.append(Color.WHITE)
			obst_pos.append(Vector3(wx, ground_y(wx, wz), wz)); obst_rad.append(0.3)
	_make_multimesh(post_st.commit(), lx, lc, 500.0, pm)
	_make_multimesh(head_st.commit(), lx, lc, 500.0, lamp_head_mat)

# fak/sziklak utkozese: csak az auto kozeleben levo ~48 db kap fizikai testet
func _make_pool() -> void:
	var body := StaticBody3D.new(); body.collision_layer = 2; add_child(body)
	for i in POOL_SIZE:
		var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.height = 5.0; sh.radius = 0.5
		cs.shape = sh; cs.position = Vector3(0, -1000, 0)
		body.add_child(cs); pool.append(cs)

func _update_obstacles() -> void:
	var cp := car.global_position
	var found: Array = []
	for i in obst_pos.size():
		var p := obst_pos[i]
		var dx := p.x - cp.x; var dz := p.z - cp.z
		var d2 := dx * dx + dz * dz
		if d2 < 2500.0: found.append([d2, i])
	found.sort_custom(func(a, b): return a[0] < b[0])
	for j in POOL_SIZE:
		if j < found.size():
			var i: int = found[j][1]; var p := obst_pos[i]
			(pool[j].shape as CylinderShape3D).radius = obst_rad[i]
			pool[j].position = Vector3(p.x, p.y + 2.0, p.z)
		else:
			pool[j].position = Vector3(0, -1000, 0)

func _physics_process(delta: float) -> void:
	super(delta)
	if car == null: return
	# sebessegtol fuggo latoszog: gyorsulaskor a kep 'meghuzodik' (sebesseg-erzet)
	var sp := car.linear_velocity.length()
	if not OS.has_environment("TEREP_ICON"):
		cam.fov = lerpf(cam.fov, 62.0 + 17.0 * clampf(sp / 42.0, 0.0, 1.0), clampf(delta * 2.5, 0.0, 1.0))
	coll_timer -= delta
	if coll_timer <= 0.0:
		coll_timer = 0.12
		_update_obstacles()

# TEX gomb / F10: grafikai minoseg (magas: arnyek + feny-effektek; alacsony: gyengebb telefonokhoz)
func _apply_mode() -> void:
	if sun == null: return
	sun.shadow_enabled = textured
	get_viewport().msaa_3d = Viewport.MSAA_2X if textured else Viewport.MSAA_DISABLED
	for g in grass_nodes: g.visible = textured
	if env != null: _apply_tod()

# ---------------------------------------------------------------- auto es effektek
func _build_car() -> void:
	super()
	shadow.visible = false            # valodi arnyek van
	for sx in [-0.62, 0.62]:
		var hl := SpotLight3D.new()
		hl.position = Vector3(sx, 0.55, 2.3); hl.rotation_degrees = Vector3(-4, 180, 0)
		hl.spot_range = 70.0; hl.spot_angle = 36.0; hl.spot_angle_attenuation = 0.7; hl.light_energy = 14.0
		hl.light_color = Color(1.0, 0.94, 0.82); hl.shadow_enabled = false
		car.add_child(hl); headlights.append(hl)
	if env != null: _apply_tod()

func _mat_hull() -> Material:
	var hm := StandardMaterial3D.new()
	hm.vertex_color_use_as_albedo = true; hm.vertex_color_is_srgb = true
	hm.albedo_color = Color(0.80, 1.0, 0.95)
	hm.metallic = 0.18; hm.roughness = 0.34
	hm.clearcoat_enabled = true; hm.clearcoat = 1.0; hm.clearcoat_roughness = 0.06
	hm.cull_mode = BaseMaterial3D.CULL_DISABLED
	return hm

func _mat_tire() -> Material:
	var tm := StandardMaterial3D.new(); tm.albedo_color = Color(0.035, 0.035, 0.04); tm.roughness = 0.95
	return tm

func _unshaded_tex_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex; m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	m.albedo_color = Color(0.85, 1.0, 0.96)
	m.roughness = 0.45; m.metallic = 0.15
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _spray_color(k: int, ground: Color) -> Color:
	return ground.lerp(Color(0.85, 0.9, 1.0) if k == 3 else Color(0.84, 0.78, 0.68), 0.45)

func _make_spray() -> CPUParticles3D:
	var sp := CPUParticles3D.new()
	sp.amount = 44; sp.lifetime = 1.0; sp.local_coords = false; sp.emitting = false
	var q := QuadMesh.new(); q.size = Vector2(0.9, 0.9); sp.mesh = q
	var gt := GradientTexture2D.new(); var g := Gradient.new()
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)]); g.offsets = PackedFloat32Array([0.0, 1.0])
	gt.gradient = g; gt.fill = GradientTexture2D.FILL_RADIAL; gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64; gt.height = 64
	var spm := StandardMaterial3D.new(); spm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; spm.albedo_texture = gt
	spm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED; spm.vertex_color_use_as_albedo = true
	sp.material_override = spm
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.0)]); ramp.offsets = PackedFloat32Array([0.0, 1.0])
	sp.color_ramp = ramp
	var vr := Gradient.new(); vr.colors = PackedColorArray([Color(1, 1, 1), Color(0.7, 0.7, 0.7)]); vr.offsets = PackedFloat32Array([0.0, 1.0])
	sp.color_initial_ramp = vr
	var curve := Curve.new(); curve.add_point(Vector2(0, 0.4)); curve.add_point(Vector2(1, 1.7))
	sp.scale_amount_curve = curve
	sp.direction = Vector3(0, 1, -0.4); sp.spread = 40.0
	sp.initial_velocity_min = 1.5; sp.initial_velocity_max = 4.0
	sp.gravity = Vector3(0, -2.5, 0)
	sp.position = Vector3(0, -0.3, 0)
	return sp
