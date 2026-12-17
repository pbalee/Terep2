extends Node3D
# Terep2 - terepjaros jatek Godot 4-ben, a 90-es evek DOS-os Terep2 / Deformers emlekere. A palyat es az autot (PCX, DAT) a data/ mappabol olvassa.

const SKY := Color8(85, 181, 255)
const CELL := 4.0          # meter / terkep-pixel
const STEP := 2            # haromszog-racs: ennyi pixelenkent van csucs
const HSCALE := 0.44       # magassag: palettaindex * HSCALE meter
const TEX_SS := 12         # textura-texel / terkep-pixel (pixeles latvany)
const CAM_DIST := 12.0
const CAM_HEIGHT := 4.6
const MAP_W := 256
const MAP_H := 256

var data_dir := ""
var hmap := PackedFloat32Array()
var col: Dictionary
var maptex: Dictionary
var terrain_flat: MeshInstance3D
var terrain_tex: MeshInstance3D
var textured := true
var car: VehicleBody3D
var cam: Camera3D
var steer_cur := 0.0
var car_dat: CarDat
var car_tex: ImageTexture
var shadow: MeshInstance3D
var snd_engine: AudioStreamPlayer
const GEN_RATE := 22050.0
var gen_pb: AudioStreamGeneratorPlayback
var eng_table := PackedFloat32Array()
var eng_phase := 0.0
var eng_step := 0.5
var eng_amp_cur := 0.06
var eng_amp_t := 0.06
var scr_amp_cur := 0.0
var scr_amp_t := 0.0
var scr_lp1 := 0.0
var scr_lp2 := 0.0
var snd_impact: AudioStreamPlayer
var rpm := 0.18
var load_s := 0.0
var prev_vel := Vector3.ZERO
var impact_cd := 0.0
var body_vis: Node3D
var prev_fwd := 0.0
var lean_roll := 0.0
var lean_pitch := 0.0
var _frames := 0
var baked_shade := true             # klasszikus: arnyalas a modellbe sutve; modern: valodi fenyek
var surf := PackedByteArray()      # 0 aszfalt, 1 fu, 2 fold/szikla, 3 viz
var wheels: Array[VehicleWheel3D] = []
var sprays: Array[CPUParticles3D] = []
var impact_heat := 0.0
var impacts_total := 0
# kamera: egerrel/gorgovel/+- billentyuvel allithato
var cam_zoom := 1.0
var cam_yaw := 0.0
var cam_pitch := 0.0
var cam_idle := 0.0
var cam_drag := false
var touch_ui := false
var ui_circles: Array = []          # [kozep, sugar] - gombok, ezekre nem forgat a kamera
var zoom_track := Rect2()           # telefon: bal oldali zoom csuszka (fuggoleges savja)
var zoom_handle: ColorRect
var zoom_touch := -1
var look_touch := -1
const ZOOM_MIN := 0.35
const ZOOM_MAX := 4.0
var scrape_amp := 0.0005
var shadow_mesh := ArrayMesh.new()
const SH_NX := 5
const SH_NZ := 9
# karosszeria-torodes: a DAT csucsok elmozdulasa utkozeskor
var car_cp: Dictionary
var car_tw := 1.0
var car_th := 1.0
var hull_col := Color.WHITE
var gv_base: Array[Vector3] = []
var gv_off: Array[Vector3] = []
var hull_mi: MeshInstance3D
var top_mi: MeshInstance3D
var tex_mi: MeshInstance3D
const SURF_COLOR := [Color8(150, 150, 150), Color8(40, 130, 30), Color8(125, 85, 45), Color8(70, 130, 255)]
const SURF_GRIP := [3.2, 3.0, 2.6, 0.15]   # viz: szinte nincs tapadas (csuszik, nem lehet kanyarodni)

func _ready() -> void:
	data_dir = _find_data_dir()
	var mp := Pcx.load_file(data_dir + "/MAP.PCX")
	col = Pcx.load_file(data_dir + "/COL.PCX")
	maptex = Pcx.load_file(data_dir + "/MAPTEX.PCX")
	_build_heights(mp)
	_classify_surfaces()
	_build_world()
	_build_car()
	_build_ui()
	_build_sound()
	_respawn(true)

# adatmappa: az exe mellett, user://, vagy a beepitett data/ (sajat palya es auto, tools/gen_data.py)
func _find_data_dir() -> String:
	for c in [OS.get_executable_path().get_base_dir(), OS.get_executable_path().get_base_dir() + "/terep2", "user://terep2", "res://data"]:
		if FileAccess.file_exists(c + "/MAP.PCX") and FileAccess.file_exists(c + "/COL.PCX"):
			return c
	return "res://data"

func _build_heights(mp: Dictionary) -> void:
	hmap.resize(MAP_W * MAP_H)
	var idx: PackedByteArray = mp["idx"]; var w: int = mp["w"]
	for y in MAP_H:
		for x in MAP_W:
			hmap[y * MAP_W + x] = idx[y * w + x] * HSCALE

func _classify_surfaces() -> void:
	surf.resize(MAP_W * MAP_H)
	var cache := {}
	for y in MAP_H:
		for x in MAP_W:
			var ci := _col_idx(x, y)
			if not cache.has(ci):
				var c := Pcx.color_of(col, ci)
				var k := 0
				if c.b > c.r + 0.1 and c.b > c.g - 0.02: k = 3
				elif c.g > c.r + 0.02 and c.g >= c.b: k = 1
				elif c.r > c.b + 0.06: k = 2
				cache[ci] = k
			surf[y * MAP_W + x] = cache[ci]

func surface_at(wx: float, wz: float) -> int:
	var px := clampi(int(wx / CELL + MAP_W * 0.5), 0, MAP_W - 1)
	var py := clampi(int(wz / CELL + MAP_H * 0.5), 0, MAP_H - 1)
	return surf[py * MAP_W + px]

func height_px(px: float, py: float) -> float:
	var x := clampf(px, 0.0, MAP_W - 1.001); var y := clampf(py, 0.0, MAP_H - 1.001)
	var x0 := int(x); var y0 := int(y); var fx := x - x0; var fy := y - y0
	var a := hmap[y0 * MAP_W + x0]; var b := hmap[y0 * MAP_W + x0 + 1]
	var c := hmap[(y0 + 1) * MAP_W + x0]; var d := hmap[(y0 + 1) * MAP_W + x0 + 1]
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)

func ground_y(wx: float, wz: float) -> float:
	return height_px(wx / CELL + MAP_W * 0.5, wz / CELL + MAP_H * 0.5)

func _col_idx(x: int, y: int) -> int:
	return (col["idx"] as PackedByteArray)[clampi(y, 0, MAP_H - 1) * (col["w"] as int) + clampi(x, 0, MAP_W - 1)]

func _r8_texture(d: Dictionary, w: int, h: int) -> ImageTexture:
	var src: PackedByteArray = d["idx"]; var sw: int = d["w"]
	var out := PackedByteArray(); out.resize(w * h)
	for y in h:
		for x in w:
			out[y * w + x] = src[y * sw + x]
	return ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_R8, out))

func _palette_texture(d: Dictionary) -> ImageTexture:
	var pal: PackedByteArray = d["pal"]; var out := PackedByteArray(); out.resize(256 * 4)
	for i in 256:
		out[i * 4] = pal[i * 3]; out[i * 4 + 1] = pal[i * 3 + 1]; out[i * 4 + 2] = pal[i * 3 + 2]; out[i * 4 + 3] = 255
	return ImageTexture.create_from_image(Image.create_from_data(256, 1, false, Image.FORMAT_RGBA8, out))

func _terrain_material() -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://terrain_tex.gdshader")
	m.set_shader_parameter("col_idx", _r8_texture(col, MAP_W, MAP_H))
	m.set_shader_parameter("tex_idx", _r8_texture(maptex, maptex["w"], maptex["h"]))
	m.set_shader_parameter("pal", _palette_texture(col))
	m.set_shader_parameter("map_size", float(MAP_W)); m.set_shader_parameter("ss", float(TEX_SS))
	return m

func _terrain_vertex(gx: int, gy: int) -> Vector3:
	var px := mini(gx * STEP, MAP_W - 1); var py := mini(gy * STEP, MAP_H - 1)
	return Vector3((px - MAP_W * 0.5) * CELL, hmap[py * MAP_W + px], (py - MAP_H * 0.5) * CELL)

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)

	var n := MAP_W / STEP
	var stf := SurfaceTool.new(); stf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stt := SurfaceTool.new(); stt.begin(Mesh.PRIMITIVE_TRIANGLES)
	for gy in n:
		for gx in n:
			var p00 := _terrain_vertex(gx, gy); var p10 := _terrain_vertex(gx + 1, gy)
			var p01 := _terrain_vertex(gx, gy + 1); var p11 := _terrain_vertex(gx + 1, gy + 1)
			var uv := func(p: Vector3) -> Vector2:
				return Vector2((p.x / CELL + MAP_W * 0.5) / MAP_W, (p.z / CELL + MAP_H * 0.5) / MAP_H)
			for t in [[p00, p10, p11], [p00, p11, p01]]:
				var cx := int((t[0].x + t[1].x + t[2].x) / 3.0 / CELL + MAP_W * 0.5)
				var cy := int((t[0].z + t[1].z + t[2].z) / 3.0 / CELL + MAP_H * 0.5)
				var color := Pcx.color_of(col, _col_idx(cx, cy))
				for v in t:
					stf.set_color(color); stf.add_vertex(v)
					stt.set_uv(uv.call(v)); stt.set_color(Color(float(_col_idx(cx, cy) >> 4) / 15.0, 0, 0)); stt.add_vertex(v)
	var mesh_f := stf.commit(); var mesh_t := stt.commit()
	var mf := StandardMaterial3D.new()
	mf.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mf.vertex_color_use_as_albedo = true; mf.vertex_color_is_srgb = true
	mf.cull_mode = BaseMaterial3D.CULL_DISABLED
	terrain_flat = MeshInstance3D.new(); terrain_flat.mesh = mesh_f; terrain_flat.material_override = mf
	terrain_tex = MeshInstance3D.new(); terrain_tex.mesh = mesh_t; terrain_tex.material_override = _terrain_material()
	add_child(terrain_flat); add_child(terrain_tex)
	_apply_mode()

	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new(); cs.shape = mesh_f.create_trimesh_shape()
	body.add_child(cs)
	var pm := PhysicsMaterial.new(); pm.friction = 1.0; body.physics_material_override = pm
	add_child(body)

	var half := Vector2(MAP_W, MAP_H) * CELL * 0.5
	for s in [[Vector3(half.x, 100, 0), Vector3(1, 400, MAP_H * CELL)], [Vector3(-half.x, 100, 0), Vector3(1, 400, MAP_H * CELL)],
			  [Vector3(0, 100, half.y), Vector3(MAP_W * CELL, 400, 1)], [Vector3(0, 100, -half.y), Vector3(MAP_W * CELL, 400, 1)]]:
		var wb := StaticBody3D.new(); var wc := CollisionShape3D.new(); var bs := BoxShape3D.new()
		bs.size = s[1]; wc.shape = bs; wb.add_child(wc); wb.position = s[0]; add_child(wb)

func _apply_mode() -> void:
	terrain_tex.visible = textured
	terrain_flat.visible = not textured

# ---- auto ----
func _unshaded_tex_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = tex; m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

# ---- anyag/effekt horgok (a modern valtozat felulirja) ----
func _mat_hull() -> Material:
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; hm.vertex_color_use_as_albedo = true; hm.vertex_color_is_srgb = true
	hm.cull_mode = BaseMaterial3D.CULL_DISABLED
	return hm

func _mat_tire() -> Material:
	var tm := StandardMaterial3D.new(); tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = Color8(20, 20, 20)
	return tm

# a fecskendezo szine = a kerek alatti talaj tenyleges szine (a COL.PCX-bol)
func _spray_color(k: int, ground: Color) -> Color:
	if OS.has_environment("TEREP_REDSPRAY"): return Color.RED
	return ground.lerp(Color.WHITE, 0.35) if k == 3 else ground

func ground_color(wx: float, wz: float) -> Color:
	var px := clampi(int(wx / CELL + MAP_W * 0.5), 0, MAP_W - 1)
	var py := clampi(int(wz / CELL + MAP_H * 0.5), 0, MAP_H - 1)
	return Pcx.color_of(col, _col_idx(px, py))

func _make_spray() -> CPUParticles3D:
	var sp := CPUParticles3D.new()
	sp.amount = 80; sp.lifetime = 0.8; sp.local_coords = false; sp.emitting = false
	var q := QuadMesh.new(); q.size = Vector2(0.26, 0.26); sp.mesh = q
	var spm := StandardMaterial3D.new(); spm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED; spm.vertex_color_use_as_albedo = true
	sp.material_override = spm
	var var_ramp := Gradient.new()
	var_ramp.colors = PackedColorArray([Color(1, 1, 1), Color(0.62, 0.62, 0.62)]); var_ramp.offsets = PackedFloat32Array([0.0, 1.0])
	sp.color_initial_ramp = var_ramp
	sp.direction = Vector3(0, 0.9, -1.0); sp.spread = 32.0
	sp.initial_velocity_min = 2.0; sp.initial_velocity_max = 5.0
	sp.gravity = Vector3(0, -9.0, 0)
	return sp

func _build_car() -> void:
	car = VehicleBody3D.new()
	car.mass = 900.0
	car.collision_mask = 3          # 1: terep/falak, 2: fak es sziklak
	car.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	car.center_of_mass = Vector3(0, -0.5, 0)
	add_child(car)

	body_vis = Node3D.new(); car.add_child(body_vis)
	car_dat = CarDat.load_file(data_dir + "/CAR1.DAT")
	var cp := Pcx.load_file(data_dir + "/CAR1.PCX")
	var cimg := Pcx.to_image(cp)
	car_tex = ImageTexture.create_from_image(cimg)
	car_cp = cp
	car_tw = float(cp["w"]); car_th = float(cp["h"])
	for v in car_dat.verts:
		gv_base.append(CarDat.to_godot(v)); gv_off.append(Vector3.ZERO)
	# a karosszeria szine a textura kekje
	hull_col = Pcx.color_of(cp, (cp["idx"] as PackedByteArray)[95 * int(car_tw) + 190])
	hull_mi = MeshInstance3D.new(); hull_mi.material_override = _mat_hull(); body_vis.add_child(hull_mi)
	top_mi = MeshInstance3D.new(); top_mi.material_override = _unshaded_tex_mat(car_tex); body_vis.add_child(top_mi)
	tex_mi = MeshInstance3D.new(); tex_mi.material_override = _unshaded_tex_mat(car_tex); body_vis.add_child(tex_mi)
	_rebuild_body()

	var pts := PackedVector3Array()
	for v in gv_base: pts.append(v)
	var cs := CollisionShape3D.new(); var shp := ConvexPolygonShape3D.new(); shp.points = pts
	cs.shape = shp; car.add_child(cs)

	# kerekek: a CAR1.PCX felso sora a kerek-sprite (sarga agy)
	var bg_idx: int = (cp["idx"] as PackedByteArray)[60 * int(car_tw) + 115]
	var wheel_img := Pcx.to_image(cp, bg_idx)
	var wtex := ImageTexture.create_from_image(wheel_img.get_region(Rect2i(118, 3, 31, 31)))
	for w in [[Vector3(1.05, -0.05, 1.5), true], [Vector3(-1.05, -0.05, 1.5), true],
			  [Vector3(1.05, -0.05, -1.5), false], [Vector3(-1.05, -0.05, -1.5), false]]:
		var vw := VehicleWheel3D.new()
		vw.position = w[0]; vw.use_as_steering = w[1]; vw.use_as_traction = true
		vw.wheel_radius = 0.42; vw.wheel_rest_length = 0.35
		vw.suspension_travel = 0.45; vw.suspension_stiffness = 34.0
		vw.suspension_max_force = 9000.0; vw.damping_compression = 2.5; vw.damping_relaxation = 3.0
		vw.wheel_friction_slip = 3.2; vw.wheel_roll_influence = 0.1
		var side := 1.0 if w[0].x > 0 else -1.0
		var cyl := MeshInstance3D.new(); var cm := CylinderMesh.new()
		cm.top_radius = 0.42; cm.bottom_radius = 0.42; cm.height = 0.34; cm.radial_segments = 14
		cyl.mesh = cm; cyl.rotation_degrees = Vector3(0, 0, 90)
		cyl.material_override = _mat_tire()
		vw.add_child(cyl)
		var face := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(0.84, 0.84)
		face.mesh = qm; face.material_override = _unshaded_tex_mat(wtex)
		face.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		face.rotation_degrees = Vector3(0, 90 * side, 0); face.position = Vector3(side * 0.18, 0, 0)
		vw.add_child(face)
		car.add_child(vw)
		wheels.append(vw)
		var sp := _make_spray()
		car.add_child(sp); sprays.append(sp)      # nem a keréken: a kerek forog, a fecskendezo nem

	# arnyek: a terepre simuld racs (minden pontja raycasttal a talajra igazitva)
	shadow = MeshInstance3D.new(); shadow.mesh = shadow_mesh
	var smat := StandardMaterial3D.new(); smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.vertex_color_use_as_albedo = true; smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shadow.material_override = smat; shadow.top_level = true
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	car.add_child(shadow)

	cam = Camera3D.new(); cam.far = 4000.0; cam.fov = 62.0; cam.current = true
	add_child(cam)

func _rebuild_body() -> void:
	var cp := car_cp
	var tw := car_tw; var th := car_th
	var gv: Array[Vector3] = []
	for i in gv_base.size(): gv.append(gv_base[i] + gv_off[i])

	var sh := SurfaceTool.new(); sh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cen := Vector3.ZERO
	for v in gv: cen += v
	cen /= gv.size()
	var top := SurfaceTool.new(); top.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dcen := Vector3.ZERO
	for v in car_dat.verts: dcen += v
	dcen /= car_dat.verts.size()
	for f in car_dat.hull:
		var fc := Vector3.ZERO
		for vi in f: fc += car_dat.verts[vi]
		fc /= f.size()
		var nd := (car_dat.verts[f[1]] - car_dat.verts[f[0]]).cross(car_dat.verts[f[2]] - car_dat.verts[f[0]]).normalized()
		if nd.dot(fc - dcen) < 0: nd = -nd
		var rear := nd.y > 0.55 and fc.y > 60.0     # hatso lap: a lampacsik a CAR1.PCX-en (u127-171, v75-90)
		for k in range(1, f.size() - 1):
			for q in [0, k, k + 1]:
				var v: Vector3 = gv[f[q]]
				if rear:
					var dv: Vector3 = car_dat.verts[f[q]]
					top.set_uv(Vector2((149.0 - dv.x * 0.41) / tw, (90.0 - (dv.z - 2.0) * 0.33) / th)); top.add_vertex(v)
				else:
					var br := 1.0
					if baked_shade: br = 0.62 + 0.38 * clampf(nd.z * 0.5 + 0.5, 0.0, 1.0) * (1.0 if nd.z > -0.2 else 0.55)
					sh.set_color(Color(hull_col.r * br, hull_col.g * br, hull_col.b * br)); sh.add_vertex(cen + (v - cen) * 0.985)
	for sf in car_dat.solid:
		var fv: Array = sf["v"]
		var scol := Pcx.color_of(cp, sf["c"])
		for k in range(1, fv.size() - 1):
			for q in [0, k, k + 1]:
				sh.set_color(scol); sh.add_vertex(cen + (gv[fv[q]] - cen) * 1.004)
	sh.generate_normals(); top.generate_normals()
	hull_mi.mesh = sh.commit()
	top_mi.mesh = top.commit()

	# 2) textúrázott lapok (u,v pixelben a CAR1.PCX-en)
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in car_dat.tex:
		for k in range(1, f.size() - 1):
			for q in [0, k, k + 1]:
				var e = f[q]
				st.set_uv(Vector2(e[1] / tw, e[2] / th)); st.add_vertex(gv[e[0]])
	st.generate_normals()
	tex_mi.mesh = st.commit()



# utkozes: a becsapodasi pont koruli csucsok befele gyurodnak (dir_world: az akadaly iranya)
func _crumple(dir_world: Vector3, amount: float) -> void:
	var d := (car.global_transform.basis.inverse() * dir_world).normalized()
	var best := -1e9; var hp := Vector3.ZERO
	for i in gv_base.size():
		var p := gv_base[i] + gv_off[i]
		var sc := p.dot(d)
		if sc > best: best = sc; hp = p
	const R := 1.9
	for i in gv_base.size():
		var p := gv_base[i] + gv_off[i]
		var dist := p.distance_to(hp)
		if dist < R:
			var w := 1.0 - dist / R
			var jit := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.45
			gv_off[i] = (gv_off[i] + (-d + jit) * amount * w).limit_length(0.8)
	_rebuild_body()

func _repair() -> void:
	var dirty := false
	for i in gv_off.size():
		if gv_off[i] != Vector3.ZERO: dirty = true
		gv_off[i] = Vector3.ZERO
	if dirty: _rebuild_body()

func _build_sound() -> void:
	# motor + kaparas: elo szintezis (nincs hurok, nincs pitch_scale) - folyamatos hullam, nem ropoghat a hurokvarasnal
	eng_table = Sounds.engine_table()
	var g := AudioStreamGenerator.new(); g.mix_rate = GEN_RATE; g.buffer_length = 0.4
	snd_engine = AudioStreamPlayer.new(); snd_engine.stream = g
	snd_impact = AudioStreamPlayer.new(); snd_impact.stream = Sounds.impact()
	for p in [snd_engine, snd_impact]: add_child(p)
	snd_engine.play()
	gen_pb = snd_engine.get_stream_playback() as AudioStreamGeneratorPlayback
	if FileAccess.file_exists("user://mute.txt"): AudioServer.set_bus_mute(0, FileAccess.get_file_as_string("user://mute.txt").strip_edges() == "1")

# minden fizikai kockanal ~0.18 mp-nyi hangot elore legyartunk
func _pump_audio() -> void:
	if gen_pb == null: return
	var total := int(GEN_RATE * 0.4)
	var avail := gen_pb.get_frames_available()
	var need := mini(int(GEN_RATE * 0.18) - (total - avail), avail)
	if need <= 0: return
	var buf := PackedVector2Array(); buf.resize(need)
	var n := eng_table.size()
	var da := (eng_amp_t - eng_amp_cur) / need
	var ds := (scr_amp_t - scr_amp_cur) / need
	var a := eng_amp_cur; var sa := scr_amp_cur
	var ph := eng_phase; var l1 := scr_lp1; var l2 := scr_lp2
	for i in need:
		ph += eng_step
		if ph >= n: ph -= n
		var i0 := int(ph); var fr := ph - i0
		var i1 := i0 + 1
		if i1 >= n: i1 = 0
		var v := eng_table[i0] + (eng_table[i1] - eng_table[i0]) * fr
		l1 += (randf_range(-1.0, 1.0) - l1) * 0.08
		l2 += (l1 - l2) * 0.08
		a += da; sa += ds
		var o := clampf(v * a + clampf(l2 * 6.0, -1.0, 1.0) * sa, -1.0, 1.0)
		buf[i] = Vector2(o, o)
	eng_phase = ph; scr_lp1 = l1; scr_lp2 = l2
	eng_amp_cur = eng_amp_t; scr_amp_cur = scr_amp_t
	gen_pb.push_buffer(buf)
	if OS.has_environment("TEREP_AUDIOTEST"):
		var mx := 0.0; var pk := 0.0
		for i in range(1, need):
			mx = maxf(mx, absf(buf[i].x - buf[i - 1].x)); pk = maxf(pk, absf(buf[i].x))
		if _frames % 30 == 0: print("audio f", _frames, " pushed ", need, " peak ", snappedf(pk, 0.001), " maxstep ", snappedf(mx, 0.001), " avail ", gen_pb.get_frames_available(), " eng_step ", snappedf(eng_step, 0.01), " amp ", snappedf(eng_amp_cur, 0.01))

func _update_sound(delta: float, spd: float) -> void:
	var gas := Input.is_action_pressed("gas")
	var lifting := Input.is_action_pressed("lift")
	var target := 0.18 + 0.60 * clampf(spd / 30.0, 0.0, 1.0) + (0.18 if gas else 0.0) + (0.25 if lifting else 0.0)
	rpm = move_toward(rpm, clampf(target, 0.0, 1.0), delta * (1.0 if target > rpm else 0.5))
	load_s = move_toward(load_s, 1.0 if (gas or lifting) else 0.0, delta * 3.0)
	eng_step = ((45.0 + 75.0 * rpm) / 60.0) * 11025.0 / GEN_RATE
	var amp := 0.06 + 0.5 * (0.35 * rpm + 0.65 * load_s)
	eng_amp_t = clampf(amp, 0.02, 1.0)
	# kaparas / csuszas: felulettol es sebessegtol fuggo zaj
	var s_amt := 0.0
	for i in wheels.size():
		if wheels[i].is_in_contact():
			var k := surface_at(wheels[i].global_position.x, wheels[i].global_position.z)
			s_amt += [0.0, 0.03, 0.18, 0.3][k] * 0.25
	s_amt *= clampf(spd / 18.0, 0.0, 1.0)
	scrape_amp = lerpf(scrape_amp, clampf(s_amt * 0.35, 0.0005, 0.3), clampf(delta * 8.0, 0.0, 1.0))
	scr_amp_t = scrape_amp if scrape_amp >= 0.002 else 0.0
	# utes: hirtelen sebessegvaltozas (leereses, utkozes)
	impact_cd -= delta
	var dvv := car.linear_velocity - prev_vel
	var dv := dvv.length()
	prev_vel = car.linear_velocity
	impact_heat = maxf(impact_heat - delta * 1.2, 0.0)
	# ha az auto folyamatosan surlodik/rezeg valamin, a kattogo ismetlodo utesek elnyomodnak
	if dv > 2.5 + impact_heat * 1.6 and impact_cd <= 0.0:
		impact_cd = 0.2
		impact_heat += 1.0
		impacts_total += 1
		if dv > 5.0:
			var dn := -dvv.normalized()
			var amt := clampf((dv - 4.0) * 0.045, 0.05, 0.42)
			if dn.y < -0.7: amt *= 0.3
			_crumple(dn, amt)
		snd_impact.volume_db = linear_to_db(clampf(dv / 24.0, 0.07, 0.36))
		snd_impact.pitch_scale = randf_range(0.85, 1.15)
		snd_impact.play()
	_pump_audio()

func _respawn(first := false) -> void:
	var yaw := PI
	var pos := Vector3(-20, 0, 0)
	if first:
		pos = Vector3((118 - MAP_W * 0.5) * CELL, 0, (112 - MAP_H * 0.5) * CELL)
		pos.y = ground_y(pos.x, pos.z) + 2.0
	else:
		pos = car.global_position + Vector3(0, 2.5, 0)
		var fwd := car.global_transform.basis.z; fwd.y = 0
		if fwd.length() > 0.1: yaw = atan2(fwd.x, fwd.z)
	car.linear_velocity = Vector3.ZERO; car.angular_velocity = Vector3.ZERO
	prev_vel = Vector3.ZERO; impact_cd = 1.0; impact_heat = 0.0
	_repair()
	car.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	car.engine_force = 0; car.brake = 0
	var b := car.global_transform.basis
	cam.global_position = car.global_position - b.z * CAM_DIST + Vector3(0, CAM_HEIGHT, 0)
	cam.look_at(car.global_position + Vector3(0, 1.2, 0))

# ---- UI ----
func _build_ui() -> void:
	var layer := CanvasLayer.new(); add_child(layer)
	var vs := get_viewport().get_visible_rect().size
	var m := 40.0; var s := 190.0
	touch_ui = OS.has_feature("android") or OS.has_feature("ios") or "--touch" in OS.get_cmdline_args() or "--touch" in OS.get_cmdline_user_args()
	var touch := touch_ui
	if touch: _btn(layer, "steer_left", Vector2(m, vs.y - s - m), s, "<", Color(1, 1, 1, 0.28))
	if touch: _btn(layer, "steer_right", Vector2(m + s + 30, vs.y - s - m), s, ">", Color(1, 1, 1, 0.28))
	if touch: _btn(layer, "gas", Vector2(vs.x - s - m, vs.y - 2 * s - m - 30), s, "GAZ", Color(0.3, 1, 0.3, 0.3))
	if touch: _btn(layer, "brake", Vector2(vs.x - s - m, vs.y - s - m), s, "FEK", Color(1, 0.3, 0.3, 0.3))
	if touch: _btn(layer, "lift", Vector2(vs.x - 190 - m, m), 190, "REPTET", Color(1, 0.9, 0.2, 0.3))
	if touch: _btn(layer, "reset", Vector2(vs.x - 190 - m - 150 - 20, m), 150, "RESET", Color(0.6, 0.8, 1, 0.3))
	if touch: _btn(layer, "toggle_tex", Vector2(vs.x - 190 - m - 300 - 40, m), 150, "TEX", Color(0.8, 0.6, 1, 0.3))
	if touch and scene_file_path.ends_with("modern.tscn"): _btn(layer, "tod", Vector2(vs.x - 190 - m - 750 - 100, m), 150, "IDO", Color(1, 0.8, 0.4, 0.3))
	if touch: _btn(layer, "sound", Vector2(vs.x - 190 - m - 600 - 80, m), 150, "HANG", Color(0.5, 1, 0.8, 0.3))
	if touch: _btn(layer, "style", Vector2(vs.x - 190 - m - 450 - 60, m), 150, "STILUS", Color(1, 0.7, 0.5, 0.3))
	if touch:
		# zoom csuszka a bal oldalon (felul = kozel, alul = tavol)
		var tx := m + 70.0
		var ty0 := vs.y * 0.18; var ty1 := vs.y - s - m - 90.0
		zoom_track = Rect2(tx - 60, ty0 - 30, 120, ty1 - ty0 + 60)
		var tr := ColorRect.new(); tr.color = Color(1, 1, 1, 0.22); tr.position = Vector2(tx - 6, ty0); tr.size = Vector2(12, ty1 - ty0)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE; layer.add_child(tr)
		zoom_handle = ColorRect.new(); zoom_handle.color = Color(1, 1, 1, 0.65); zoom_handle.size = Vector2(70, 34)
		zoom_handle.mouse_filter = Control.MOUSE_FILTER_IGNORE; layer.add_child(zoom_handle)
		for t in [["+", ty0 - 62.0], ["-", ty1 + 16.0]]:
			var zl := Label.new(); zl.text = t[0]; zl.position = Vector2(tx - 20, t[1]); zl.size = Vector2(40, 50)
			zl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; zl.add_theme_font_size_override("font_size", 40)
			zl.add_theme_color_override("font_color", Color(1, 1, 1, 0.85)); zl.mouse_filter = Control.MOUSE_FILTER_IGNORE; layer.add_child(zl)
		_sync_zoom_handle()
	var top := Label.new()
	top.text = "TEREP2GTA"
	top.position = Vector2(12, 6); top.add_theme_font_size_override("font_size", 18)
	layer.add_child(top)

func _btn(layer: CanvasLayer, action: String, pos: Vector2, size: float, label: String, colr: Color) -> void:
	var img := Image.create(int(size), int(size), false, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	for y in int(size):
		for x in int(size):
			var d := Vector2(x, y).distance_to(c)
			if d < size * 0.5 - 2: img.set_pixel(x, y, colr)
			elif d < size * 0.5: img.set_pixel(x, y, Color(1, 1, 1, 0.6))
	var b := TouchScreenButton.new()
	b.texture_normal = ImageTexture.create_from_image(img)
	b.shape = CircleShape2D.new(); (b.shape as CircleShape2D).radius = size * 0.5
	b.shape_centered = true; b.action = action; b.position = pos
	# csak a tartos gombok (kormany, gaz, fek, reptet) indulnak rahuzott ujjal is; a kapcsolokhoz uj erintes kell,
	# kulonben a nezetvaltas utan az ott maradt ujj azonnal visszakapcsolna
	b.passby_press = action in ["steer_left", "steer_right", "gas", "brake", "lift"]
	layer.add_child(b)
	ui_circles.append([pos + Vector2(size, size) * 0.5, size * 0.5])
	var l := Label.new(); l.text = label; l.position = pos; l.size = Vector2(size, size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 32 if label.length() < 5 else 24)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.85)); l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(l)

func _input(e: InputEvent) -> void:
	_cam_input(e)
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ESCAPE: get_tree().quit()
		if (e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER) and e.alt_pressed or e.keycode == KEY_F11:
			_toggle_fullscreen()
	if e.is_action_pressed("toggle_tex") and not e.is_echo(): _toggle_tex()
	if e.is_action_pressed("style") and not e.is_echo() and _frames > 45: _switch_style()   # betoltes utan ~0,75 mp-ig nem valt
	if e.is_action_pressed("sound") and not e.is_echo(): _toggle_sound()
	if e.is_action_pressed("tod") and not e.is_echo(): _cycle_tod()

func _zoom_from_t(t: float) -> float:
	return ZOOM_MIN * pow(ZOOM_MAX / ZOOM_MIN, clampf(t, 0.0, 1.0))

func _sync_zoom_handle() -> void:
	if zoom_handle == null: return
	var t := log(cam_zoom / ZOOM_MIN) / log(ZOOM_MAX / ZOOM_MIN)
	var ty0 := zoom_track.position.y + 30.0; var ty1 := zoom_track.end.y - 30.0
	zoom_handle.position = Vector2(zoom_track.position.x + 60 - 35, lerpf(ty0, ty1, clampf(t, 0.0, 1.0)) - 17)

func _touch_cam(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		var st := e as InputEventScreenTouch
		if st.pressed:
			if zoom_touch == -1 and zoom_track.has_point(st.position):
				zoom_touch = st.index
				cam_zoom = _zoom_from_t((st.position.y - zoom_track.position.y - 30.0) / (zoom_track.size.y - 60.0)); _sync_zoom_handle()
				return
			for c in ui_circles:
				if st.position.distance_to(c[0]) < c[1] + 8.0: return
			if look_touch == -1:
				look_touch = st.index; cam_drag = true; cam_idle = 0.0
		else:
			if st.index == zoom_touch: zoom_touch = -1
			if st.index == look_touch: look_touch = -1; cam_drag = false
	elif e is InputEventScreenDrag:
		var sd := e as InputEventScreenDrag
		if sd.index == zoom_touch:
			cam_zoom = _zoom_from_t((sd.position.y - zoom_track.position.y - 30.0) / (zoom_track.size.y - 60.0)); _sync_zoom_handle()
		elif sd.index == look_touch:
			cam_yaw = wrapf(cam_yaw - sd.relative.x * 0.006, -PI, PI)
			cam_pitch = clampf(cam_pitch + sd.relative.y * 0.005, -0.5, 1.0)
			cam_idle = 0.0

func _cam_input(e: InputEvent) -> void:
	if touch_ui:
		_touch_cam(e)
		return
	if OS.has_feature("android") or OS.has_feature("ios"): return
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed: cam_zoom = clampf(cam_zoom * 0.9, 0.35, 4.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed: cam_zoom = clampf(cam_zoom * 1.1, 0.35, 4.0)
		elif mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			cam_drag = mb.pressed
			if mb.pressed: cam_idle = 0.0
	elif e is InputEventMouseMotion and cam_drag:
		var mm := e as InputEventMouseMotion
		cam_yaw = wrapf(cam_yaw - mm.relative.x * 0.006, -PI, PI)
		cam_pitch = clampf(cam_pitch + mm.relative.y * 0.005, -0.5, 1.0)
		cam_idle = 0.0
	elif e is InputEventKey and e.pressed:
		var k := (e as InputEventKey).keycode
		if k == KEY_KP_ADD or k == KEY_EQUAL or k == KEY_PLUS: cam_zoom = clampf(cam_zoom * 0.88, 0.35, 4.0)
		elif k == KEY_KP_SUBTRACT or k == KEY_MINUS: cam_zoom = clampf(cam_zoom * 1.14, 0.35, 4.0)
		elif k == KEY_C: cam_yaw = 0.0; cam_pitch = 0.0; cam_zoom = 1.0

# M / HANG gomb: nemitas (megjegyzi); ha egy telefonon problemas a hang, igy kikapcsolhato
func _cycle_tod() -> void:
	pass          # a modern valtozat feluldefinialja (napszak)

func _toggle_sound() -> void:
	var mute := not AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, mute)
	var f := FileAccess.open("user://mute.txt", FileAccess.WRITE)
	if f: f.store_string("1" if mute else "0")

func _toggle_fullscreen() -> void:
	var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)

func _switch_style() -> void:
	var to_modern := not scene_file_path.ends_with("modern.tscn")
	var f := FileAccess.open("user://style.txt", FileAccess.WRITE)
	if f: f.store_string("modern" if to_modern else "classic")
	get_tree().change_scene_to_file.call_deferred("res://modern.tscn" if to_modern else "res://main.tscn")

func _toggle_tex() -> void:
	textured = not textured; _apply_mode()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST or what == NOTIFICATION_WM_CLOSE_REQUEST:
		get_tree().quit()

# 1/2 gomb: tartva az auto felemelkedik; kormany = orseg koruli forgatas (igy talpra lehet allitani),
# gaz = elore huz. Elengedve leesik.
func _fly(_delta: float) -> void:
	if not Input.is_action_pressed("lift"):
		return
	var g := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var up_force := car.mass * g * 1.7
	if car.linear_velocity.y > 8.0: up_force = car.mass * g * 0.9
	car.apply_central_force(Vector3.UP * up_force)
	var roll := Input.get_axis("steer_right", "steer_left")
	var bz := car.global_transform.basis.z
	car.apply_torque(-bz * roll * car.mass * 6.0 - car.angular_velocity * car.mass * 3.5)
	if Input.is_action_pressed("gas"):
		var f := bz; f.y = 0
		car.apply_central_force(f.normalized() * car.mass * 8.0)

func _physics_process(delta: float) -> void:
	_frames += 1
	if OS.has_environment("TEREP_SWITCH"):
		if _frames == 20 and not scene_file_path.ends_with("modern.tscn"): _switch_style()
		if _frames == 60: print("scene ", scene_file_path); get_tree().quit()
	if OS.has_environment("TEREP_WATER") and _frames == 3:
		var found := false
		for y in range(20, MAP_H - 20):
			if found: break
			for x in range(20, MAP_W - 20):
				var ok := true
				for dy in range(-6, 7, 3):
					for dx in range(-6, 7, 3):
						if surf[(y + dy) * MAP_W + x + dx] != 3: ok = false
				if ok:
					var wp := Vector3((x - MAP_W * 0.5) * CELL, 0, (y - MAP_H * 0.5) * CELL)
					car.global_transform = Transform3D(Basis(Vector3.UP, 0.0), Vector3(wp.x, ground_y(wp.x, wp.z) + 1.0, wp.z))
					car.linear_velocity = Vector3(0, 0, 18); found = true; break
		print("water found ", found, " at ", car.global_position)
	if OS.has_environment("TEREP_WATER") and _frames >= 30 and _frames % 15 == 0:
		var vv := car.linear_velocity; vv.y = 0
		print("f ", _frames, " heading(z) ", snappedf(atan2(car.global_transform.basis.z.x, car.global_transform.basis.z.z), 0.01), " veldir ", snappedf(atan2(vv.x, vv.z), 0.01), " speed ", snappedf(vv.length(), 0.1), " surf ", surface_at(car.global_position.x, car.global_position.z))
	if OS.has_environment("TEREP_TOUCHCAM"):
		if _frames == 5:
			var t1 := InputEventScreenTouch.new(); t1.index = 0; t1.pressed = true; t1.position = Vector2(640, 300); _cam_input(t1)
			var d1 := InputEventScreenDrag.new(); d1.index = 0; d1.position = Vector2(740, 300); d1.relative = Vector2(100, 0); _cam_input(d1)
			var t2 := InputEventScreenTouch.new(); t2.index = 1; t2.pressed = true; t2.position = Vector2(zoom_track.position.x + 60, zoom_track.position.y + 30); _cam_input(t2)
		if _frames == 30: print("cam yaw ", cam_yaw, " zoom ", cam_zoom, " drag ", cam_drag, " handle ", zoom_handle.position)
		if _frames == 31: get_viewport().get_texture().get_image().save_png(OS.get_environment("TEREP_TOUCHCAM")); get_tree().quit()
	if OS.has_environment("TEREP_SOAK"):
		var t := _frames
		if t == 5: Input.action_press("gas")
		var ph := (t / 240) % 6
		Input.action_release("steer_left"); Input.action_release("steer_right"); Input.action_release("brake")
		if ph == 1: Input.action_press("steer_left")
		if ph == 3: Input.action_press("steer_right")
		if ph == 5: Input.action_release("gas"); Input.action_press("brake")
		else: Input.action_press("gas")
		if t % 600 == 0: print("soak t=", t / 60, "s impacts=", impacts_total, " speed=", snappedf(car.linear_velocity.length(), 0.1), " pos=", car.global_position.snapped(Vector3(1, 1, 1)), " up=", snappedf(car.global_transform.basis.y.y, 0.1))
		if t >= 7200: get_tree().quit()
	if OS.has_environment("TEREP_SPRAY") and _frames % 40 == 0:
		print("spray f", _frames, " emitting ", sprays[0].emitting, " contact ", wheels[0].is_in_contact(), " spd ", snappedf(car.linear_velocity.length(),0.1), " col ", sprays[0].color, " vis ", sprays[0].is_visible_in_tree(), " pos ", sprays[0].global_position)
	if OS.has_environment("TEREP_RUN"):
		if _frames == 5: Input.action_press("gas")
		if _frames == 100 and OS.has_environment("TEREP_STEER"): Input.action_press("steer_left")
		if _frames == 8 and OS.has_environment("TEREP_FLAT"): textured = false; _apply_mode()
		if _frames == int(OS.get_environment("TEREP_RUN")):
			get_viewport().get_texture().get_image().save_png(OS.get_environment("TEREP_OUT")); get_tree().quit()
	elif OS.has_environment("TEREP_SHOT"):
		pass
	if OS.has_environment("TEREP_TURN"):
		if _frames == 5: Input.action_press("gas")
		if _frames == 200: Input.action_press("steer_left")
		if _frames in [230, 260, 290]: print("frame ", _frames, " speed ", snappedf(car.linear_velocity.length(), 0.1), " lean(x.y) ", snappedf(car.global_transform.basis.x.y, 0.03), " up.y ", snappedf(car.global_transform.basis.y.y, 0.01), " pitch(z.y) ", snappedf(car.global_transform.basis.z.y, 0.03))
		if _frames == 300: get_tree().quit()
	if OS.has_environment("TEREP_ROLL"):
		if _frames == 10: Input.action_press("lift")
		if _frames == 60: Input.action_press("steer_left")
		if _frames % 30 == 0: print("frame ", _frames, " h ", snappedf(car.global_position.y, 0.1), " up.y ", snappedf(car.global_transform.basis.y.y, 0.01), " roll(x.y) ", snappedf(car.global_transform.basis.x.y, 0.01))
		if _frames == 240: get_tree().quit()
	if OS.has_environment("TEREP_DRIVE"):
		if _frames == 5: Input.action_press("gas")
		if _frames == 150: Input.action_press("steer_left")
		if _frames == 210: Input.action_release("steer_left"); Input.action_press("lift")
		if _frames % 60 == 0: print("frame ", _frames, " pos ", car.global_position, " speed ", snappedf(car.linear_velocity.length(), 0.1), " up ", snappedf(car.global_transform.basis.y.y, 0.01))
		if _frames == 360: get_tree().quit()
	if OS.has_environment("TEREP_SHOT") and not OS.has_environment("TEREP_RUN"):
		var base := OS.get_environment("TEREP_SHOT")
		if _frames == 3 and OS.has_environment("TEREP_CLOSE"):
			car.freeze = true
			if OS.has_environment("TEREP_ICON"):
				terrain_flat.visible = false; terrain_tex.visible = false; shadow.visible = false
				for c in get_children():
					if c is CanvasLayer: c.visible = false
		if _frames == 4 and OS.has_environment("TEREP_CRUMPLE"):
			for _i in 3: _crumple(Vector3(0.3, 0, 1).normalized(), 0.4)
			_crumple(Vector3(-1, 0, 0.2).normalized(), 0.35)
		if _frames == 5 and not OS.has_environment("TEREP_CLOSE"): Input.action_press("gas")
		if OS.has_environment("TEREP_CLOSE") and _frames >= 3:
			var b := car.global_transform.basis
			var ang := float(OS.get_environment("TEREP_CLOSE"))
			cam.global_position = car.global_position + (b.z * cos(ang) + b.x * sin(ang)) * 6.5 + Vector3(0, 2.2, 0)
			cam.look_at(car.global_position)
			if OS.has_environment("TEREP_ICON"): cam.fov = 38.0
		if _frames == 8 and OS.has_environment("TEREP_FLAT"): textured = false; _apply_mode()
		if _frames == 12:
			get_viewport().get_texture().get_image().save_png(base + ".png"); get_tree().quit()
		return
	if Input.is_action_just_pressed("reset"): _respawn()
	_fly(delta)
	if car.global_position.y < -50.0: _respawn(true)

	var steer_in := Input.get_axis("steer_right", "steer_left")
	var speed := car.linear_velocity.length()
	var max_steer := lerpf(0.60, 0.27, clampf(speed / 30.0, 0.0, 1.0))
	var steer_rate := 3.6 if absf(steer_in * max_steer) > absf(steer_cur) else 5.5
	steer_cur = move_toward(steer_cur, steer_in * max_steer, delta * steer_rate)
	car.steering = steer_cur
	var fwd_speed := car.global_transform.basis.z.dot(car.linear_velocity)
	car.engine_force = 0.0; car.brake = 0.0
	if Input.is_action_pressed("gas"):
		car.engine_force = 3200.0 if fwd_speed < 28.0 else 0.0
	if Input.is_action_pressed("brake"):
		if fwd_speed > 1.0: car.brake = 40.0
		else: car.engine_force = -1800.0

	# felulet: tapadas es fecskendezo nyomok a kerekek alatt
	var spd := car.linear_velocity.length()
	for i in wheels.size():
		var w := wheels[i]
		sprays[i].position = w.position + Vector3(0, -0.38, 0)
		if w.is_in_contact():
			var k := surface_at(w.global_position.x, w.global_position.z)
			var g: float = SURF_GRIP[k] * (1.0 if w.use_as_steering else 0.92)
			var rate := 18.0 if g < w.wheel_friction_slip else 5.0
			w.wheel_friction_slip = move_toward(w.wheel_friction_slip, g, delta * rate)
			sprays[i].color = _spray_color(k, ground_color(w.global_position.x, w.global_position.z))
			var wheel_speed := absf(car.engine_force) > 1.0 or spd > 3.0
			sprays[i].emitting = wheel_speed and (spd > 1.5 or Input.is_action_pressed("gas"))
			sprays[i].initial_velocity_max = 3.0 + minf(spd * 0.25, 7.0)
		else:
			sprays[i].emitting = false

	# karosszeria dolese kanyarban (kulso oldalra) es bukasa fekezeskor/gyorsitaskor
	var fs := car.global_transform.basis.z.dot(car.linear_velocity)
	var lat := fs * car.angular_velocity.y
	var lon := (fs - prev_fwd) / maxf(delta, 0.001)
	prev_fwd = fs
	lean_roll = lerpf(lean_roll, clampf(lat * 0.010, -0.32, 0.32), clampf(delta * 7.0, 0, 1))
	lean_pitch = lerpf(lean_pitch, clampf(-lon * 0.010, -0.16, 0.16), clampf(delta * 6.0, 0, 1))
	body_vis.rotation = Vector3(lean_pitch, 0, lean_roll)
	body_vis.position = Vector3(0, -0.25 * absf(sin(lean_roll)) - 0.2 * absf(sin(lean_pitch)), 0)

	_update_sound(delta, spd)

	_update_shadow()

	# kamera: hatulrol koveti az autot; nem mehet a talaj ala / falba
	var f2 := car.global_transform.basis.z; f2.y = 0
	f2 = f2.normalized() if f2.length() > 0.05 else Vector3.BACK
	# korbeforgatas: ha 3 mp-ig nem nyulsz az egerhez, a kamera lassan visszaall az auto moge
	if not cam_drag:
		cam_idle += delta
		if cam_idle > 3.0:
			cam_yaw = lerpf(cam_yaw, 0.0, clampf(delta * 1.5, 0, 1)); cam_pitch = lerpf(cam_pitch, 0.0, clampf(delta * 1.5, 0, 1))
	var el := clampf(atan2(CAM_HEIGHT, CAM_DIST) + cam_pitch, 0.04, 1.45)
	var rad := Vector2(CAM_DIST, CAM_HEIGHT).length() * cam_zoom
	var fdir := f2.rotated(Vector3.UP, cam_yaw)
	var target := car.global_position - fdir * (cos(el) * rad) + Vector3(0, sin(el) * rad, 0)
	var want := cam.global_position.lerp(target, clampf(delta * (10.0 if cam_drag else 4.0), 0, 1))
	var space := get_world_3d().direct_space_state
	var pivot := car.global_position + Vector3(0, 1.4, 0)
	var rq := PhysicsRayQueryParameters3D.create(pivot, want, 1, [car.get_rid()])
	var rh := space.intersect_ray(rq)
	if not rh.is_empty():
		want = (rh["position"] as Vector3) + (rh["normal"] as Vector3) * 0.8
	var dq := PhysicsRayQueryParameters3D.create(want + Vector3(0, 80, 0), want + Vector3(0, -80, 0), 1)
	var dh := space.intersect_ray(dq)
	if not dh.is_empty():
		want.y = maxf(want.y, (dh["position"] as Vector3).y + 1.1)
	cam.global_position = want
	cam.look_at(car.global_position + Vector3(0, 1.2, 0))

# arnyek: racs, minden pontja a valodi talajfelszinre (utkozesi halo) vetitve; levegoben halvanyodik
func _update_shadow() -> void:
	if not shadow.visible: return
	var space := get_world_3d().direct_space_state
	var gp := car.global_position
	var fw := car.global_transform.basis.z; fw.y = 0
	fw = fw.normalized() if fw.length() > 0.05 else Vector3.BACK
	var rt := Vector3(fw.z, 0, -fw.x)
	var verts := PackedVector3Array(); var cols := PackedColorArray()
	var ys: Array[float] = []
	for j in SH_NZ + 1:
		for i in SH_NX + 1:
			var u := (float(i) / SH_NX) * 2.0 - 1.0
			var v := (float(j) / SH_NZ) * 2.0 - 1.0
			var p := gp + rt * (u * 1.25) + fw * (v * 2.35)
			var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, gp.y + 2.0, p.z), Vector3(p.x, gp.y - 60.0, p.z), 1, [car.get_rid()])
			var h := space.intersect_ray(q)
			var y: float = (h["position"] as Vector3).y if not h.is_empty() else ground_y(p.x, p.z)
			ys.append(y)
	var ci := (SH_NZ / 2) * (SH_NX + 1) + SH_NX / 2
	var centre_h := gp.y - ys[ci]
	var fade := 1.0 - smoothstep(0.8, 7.0, centre_h)
	for j in SH_NZ + 1:
		for i in SH_NX + 1:
			var u := (float(i) / SH_NX) * 2.0 - 1.0
			var v := (float(j) / SH_NZ) * 2.0 - 1.0
			var k := j * (SH_NX + 1) + i
			var p := gp + rt * (u * 1.25) + fw * (v * 2.35)
			verts.append(Vector3(p.x, ys[k] + 0.09, p.z))
			var a := clampf((1.0 - maxf(absf(u), absf(v))) * 2.2, 0.0, 1.0) * 0.55 * fade
			cols.append(Color(0, 0, 0, a))
	var idx := PackedInt32Array()
	for j in SH_NZ:
		for i in SH_NX:
			var a0 := j * (SH_NX + 1) + i; var b0 := a0 + 1; var c0 := a0 + SH_NX + 1; var d0 := c0 + 1
			idx.append_array([a0, b0, d0, a0, d0, c0])
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_COLOR] = cols; arr[Mesh.ARRAY_INDEX] = idx
	shadow_mesh.clear_surfaces()
	shadow_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
