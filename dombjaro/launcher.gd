extends Node
# Indito: klasszikus (eredeti latvany) vagy modern grafika.
# Modern: `--modern` parancssori kapcsolo, `modern.txt` az exe/jatekmappa mellett, vagy "modern" export-jellemzo (APK).

func _ready() -> void:
	# asztali gepen alapbol teljes kepernyo (Alt+Enter / F11 valt); `--windowed` ablakban indit
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	if not (OS.has_feature("android") or OS.has_feature("ios") or "--windowed" in args):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var d := OS.get_executable_path().get_base_dir()
	var modern := OS.has_feature("modern") or FileAccess.file_exists(d + "/modern.txt") or FileAccess.file_exists("user://modern.txt")
	if FileAccess.file_exists("user://style.txt"):      # az F9 / STILUS gombbal utoljara valasztott
		modern = FileAccess.get_file_as_string("user://style.txt").strip_edges() == "modern"
	if "--modern" in OS.get_cmdline_args() or "--modern" in OS.get_cmdline_user_args(): modern = true
	if "--classic" in OS.get_cmdline_args() or "--classic" in OS.get_cmdline_user_args(): modern = false
	get_tree().change_scene_to_file.call_deferred("res://modern.tscn" if modern else "res://main.tscn")
