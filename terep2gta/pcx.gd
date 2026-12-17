class_name Pcx
# 8 bites, 1 sikos PCX dekoder (a palya es az auto palettas kepei)

static func load_file(path: String) -> Dictionary:
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 900:
		return {}
	var xmin := b.decode_u16(4); var ymin := b.decode_u16(6)
	var xmax := b.decode_u16(8); var ymax := b.decode_u16(10)
	var w := xmax - xmin + 1; var h := ymax - ymin + 1
	var bpl := b.decode_u16(66)
	var idx := PackedByteArray(); idx.resize(w * h)
	var p := 128
	for y in h:
		var x := 0
		while x < bpl:
			var c := b[p]; p += 1
			var run := 1
			if c >= 0xC0:
				run = c & 0x3F; c = b[p]; p += 1
			for _i in run:
				if x < w:
					idx[y * w + x] = c
				x += 1
	var pal := b.slice(b.size() - 768)
	return {"w": w, "h": h, "idx": idx, "pal": pal}

static func color_of(d: Dictionary, i: int) -> Color:
	var pal: PackedByteArray = d["pal"]
	return Color8(pal[i * 3], pal[i * 3 + 1], pal[i * 3 + 2])

static func to_image(d: Dictionary, transparent_idx := -1) -> Image:
	var w: int = d["w"]; var h: int = d["h"]
	var idx: PackedByteArray = d["idx"]; var pal: PackedByteArray = d["pal"]
	var out := PackedByteArray(); out.resize(w * h * 4)
	for i in w * h:
		var c := idx[i]
		out[i * 4] = pal[c * 3]; out[i * 4 + 1] = pal[c * 3 + 1]; out[i * 4 + 2] = pal[c * 3 + 2]
		out[i * 4 + 3] = 0 if c == transparent_idx else 255
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)
