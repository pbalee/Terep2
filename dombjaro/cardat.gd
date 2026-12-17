class_name CarDat
# CARn.DAT: csucsok (16.16 fixed), tomor lapok, textúrázott lapok (u,v a CARn.PCX-en)

var verts: Array[Vector3] = []   # DAT-koordinata: x jobb, y elore, z fel
var hull: Array = []             # fizikai/burkolo lapok (csucsindex-listak)
var tex: Array = []              # [[ [vi,u,v], ... ], ...]
var solid: Array = []            # tomor szinezett lapok

static func load_file(path: String) -> CarDat:
	var d := FileAccess.get_file_as_bytes(path)
	var c := CarDat.new()
	var nv := d.decode_u16(132)
	for i in nv:
		var o := 134 + 28 * i
		c.verts.append(Vector3(d.decode_s32(o), d.decode_s32(o + 4), d.decode_s32(o + 8)) / 65536.0)
	var fo := d.decode_u16(4)
	var o := fo
	while o + 6 < d.size():
		var t := d[o]; var n := d[o + 1]
		if t != 4 or n < 3 or n > 8: break
		if d.decode_u32(o + 2 + 2 * n) != 0: break
		var f := []
		for k in n: f.append((d.decode_u16(o + 2 + 2 * k) - 1) / 2)
		c.hull.append(f); o += 6 + 2 * n
	while o < d.size():
		var b := d[o]
		if b == 8:
			var n := d[o + 1]; var ent := []
			for k in n:
				var q := o + 2 + 6 * k
				ent.append([d.decode_u16(q) / 2, d[q + 3], d[q + 5]])
			c.tex.append(ent); o += 2 + 6 * (n + 1)
		elif b == 4 and o + 1 < d.size() and d[o + 1] >= 3 and d[o + 1] <= 6:
			o += 4 + 2 * (d[o + 1] + 1)
		elif b == 1: o += 5
		elif b == 0: o += 1
		elif b >= 3 and b <= 7:
			var f := []
			for k in b: f.append(d.decode_u16(o + 1 + 2 * k) / 2)
			c.solid.append({"v": f, "c": d[o + 1 + 2 * b + 3]}); o += 7 + 2 * b
		else:
			break
	return c

# Godot-koordinata: az auto eleje a DAT -y oldala -> +Z ; fel = +Y ; meret: 50 DAT-egyseg = 1 m
static func to_godot(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, -v.y) / 50.0
