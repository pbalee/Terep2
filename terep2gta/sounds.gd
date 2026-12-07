class_name Sounds
# Szintetizalt hangok az eredeti jatek hangsavjanak elemzese alapjan:
# motor = alapfrekvencia + 1.67x-es erosebb resz (55/92 Hz, 67/112 Hz), szinte csak 200 Hz alatt;
# utes = rovid, mely zaj; csuszas/kaparas = savszuro zaj.
const RATE := 11025

static func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var b := PackedByteArray(); b.resize(samples.size() * 2)
	for i in samples.size():
		b.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = RATE; w.stereo = false; w.data = b
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD; w.loop_begin = 0; w.loop_end = samples.size()
	return w

# 1 masodperces, periodikus hullamtabla (60 Hz alap); a jatek elo szintezissel (AudioStreamGenerator) olvassa,
# igy nincs hurokvaras es nincs pitch_scale-es atmintavetelezes (ez ropogott egyes telefonokon)
static func engine_table() -> PackedFloat32Array:
	var n := RATE
	var s := PackedFloat32Array(); s.resize(n)
	var parts := [[60.0, 1.0], [100.0, 0.77], [120.0, 0.30], [140.0, 0.25], [180.0, 0.18], [240.0, 0.10], [300.0, 0.06]]
	var peak := 0.0
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for p in parts: v += sin(TAU * p[0] * t) * p[1]
		v += sin(TAU * 30.0 * t) * 0.25         # alsó rezges
		s[i] = v; peak = maxf(peak, absf(v))
	for i in n: s[i] = s[i] / peak * 0.8
	return s

static func scrape() -> AudioStreamWAV:
	# n + xf mintat generalunk, majd a hurok eleje az "utolso" xf minta folytatasaba olvad:
	# out[n-1] -> out[0] atmenet pontosan folytonos (az elozo valtozatban itt volt egy kattanas masodpercenkent)
	var n := RATE
	var xf := 800
	var raw := PackedFloat32Array(); raw.resize(n + xf)
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var lp1 := 0.0; var lp2 := 0.0
	for i in n + xf:
		var x := rng.randf_range(-1.0, 1.0)
		lp1 += (x - lp1) * 0.08; lp2 += (lp1 - lp2) * 0.08   # csak mely moraj, nincs sistergo magas resz
		raw[i] = lp2 * 6.0
	var s := PackedFloat32Array(); s.resize(n)
	for i in n:
		s[i] = raw[i]
	for i in xf:
		var a := float(i) / xf
		s[i] = raw[i] * a + raw[n + i] * (1.0 - a)
	return _wav(s, true)

static func impact() -> AudioStreamWAV:
	# lagyabb koccanas: lassabb felfutas, sotetebb (alacsonyabb szuresu) zaj, rovidebb lecsengés
	var n := int(RATE * 0.30)
	var s := PackedFloat32Array(); s.resize(n)
	var rng := RandomNumberGenerator.new(); rng.seed = 11
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := exp(-t * 16.0) * minf(t / 0.006, 1.0)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.09
		s[i] = (lp * 0.9 + sin(TAU * 62.0 * t) * 0.6 + sin(TAU * 124.0 * t) * 0.15) * env * 0.75
	return _wav(s, false)
