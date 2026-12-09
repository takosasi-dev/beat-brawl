# このプロジェクトで使う Godot の API 名が、この版の ClassDB に実在するかを確かめて印字する(仕様書 §0「推測で書かない」)。
# 実行: python tools/gd.py run res://tools/api_probe.gd   全部あれば API_OK、無ければ MISSING の行と終了コード 1。
# 写し元: knock-chain の tools/api_probe.gd(コミット 242bcba)。曲の位置と 2 層の再生、Phase 1 の画面・入力・効果音、Phase 2 の Array、Phase 3 の画面・母線・保存の名前を足した。
extends SceneTree

const CLASSES := ["AudioStreamSynchronized", "AudioStreamWAV", "AudioStreamPlayer"]
const METHODS := {
	"SpriteFrames": ["add_animation", "remove_animation", "has_animation", "set_animation_speed", "set_animation_loop",
		"get_animation_loop", "add_frame", "get_frame_count"],
	"AnimatedSprite2D": ["play", "set_frame_and_progress"],
	"FileAccess": ["get_file_as_string", "get_file_as_bytes", "open", "store_string"],
	"JSON": ["parse_string", "stringify"],
	"RegEx": ["create_from_string", "search_all"],
	"SceneTree": ["create_timer", "quit", "change_scene_to_file"],
	"OS": ["get_cmdline_user_args", "get_cmdline_args"],
	"CanvasItem": ["draw_line", "draw_arc", "draw_circle", "draw_polyline", "draw_colored_polygon", "draw_rect", "draw_string",
		"draw_string_outline", "queue_redraw"],
	# 曲の位置(仕様書 §9.5。公式の手引き「Sync the gameplay with audio and music」の式)
	"AudioStreamPlayer": ["play", "stop", "get_playback_position"],
	"AudioServer": ["get_time_since_last_mix", "get_output_latency", "get_mix_rate", "get_driver_name"],
	# 2 層の同時再生(1 つの再生で 2 本を同じ位置から鳴らし、層ごとの音量を変える)
	"AudioStreamSynchronized": ["set_sync_stream", "set_sync_stream_volume", "get_sync_stream_volume", "set_stream_count"],
	"Time": ["get_ticks_usec", "get_ticks_msec"],
	"ProjectSettings": ["globalize_path"],
	# Phase 1: 面の画面・入力の割り当て・効果音・面の一覧
	"Input": ["get_axis", "is_action_just_pressed", "is_action_pressed", "action_press", "action_release"],
	"InputMap": ["has_action", "add_action", "action_add_event", "action_get_events"],
	"AudioStream": ["get_length"],
	"DirAccess": ["get_directories_at", "get_files_at"],
	"Engine": ["get_process_frames"],
	# Phase 3: 画面一式・保存・設定(音量の母線)・キーの割り当て・自動の一時停止・字体
	"AudioServer#bus": ["add_bus", "set_bus_name", "set_bus_send", "get_bus_index", "set_bus_mute", "is_bus_mute", "set_bus_volume_db",
		"get_bus_volume_db", "get_bus_count"],
	"InputMap#keys": ["load_from_project_settings", "action_erase_event"],
	"Input#ui": ["parse_input_event", "get_connected_joypads"],
	"OS#keys": ["get_keycode_string"],
	"Viewport": ["gui_get_focus_owner", "set_input_as_handled"],
	"Control": ["grab_focus", "has_focus", "add_theme_font_size_override", "add_theme_color_override", "add_theme_constant_override",
		"get_theme_font"],
	"Range": ["set_value_no_signal"],
	"Font": ["has_char"],
	"DirAccess#files": ["copy_absolute", "remove_absolute"],
	"Node": ["get_viewport", "queue_free"],
}
const PROPS := {
	"AudioStreamPlayer#bus": ["bus", "stream_paused"],
	"AudioServer": ["bus_count"],
	"Theme": ["default_font", "default_font_size"],
	"BaseButton": ["disabled", "button_pressed", "focus_mode"],
	"Button": ["alignment", "text"],
	"Range": ["min_value", "max_value", "step", "value"],
	"Node": ["process_mode"],
	"CanvasItem#visible": ["visible"],
	"InputEventAction": ["action", "pressed"],
	"AnimatedSprite2D": ["sprite_frames", "centered", "offset", "flip_h", "frame", "animation", "speed_scale"],
	"AtlasTexture": ["atlas", "region"],
	"Label": ["text", "horizontal_alignment"],
	"AudioStreamPlayer": ["stream", "playing", "volume_db"],
	"AudioStreamSynchronized": ["stream_count"],
	"InputEventKey": ["physical_keycode"],
	"InputEventJoypadButton": ["button_index"],
	"InputEventJoypadMotion": ["axis", "axis_value"],
	"CanvasItem": ["modulate"],
}
const SIGNALS := {
	"AnimatedSprite2D": ["frame_changed", "animation_finished"],
	"CanvasItem": ["draw"],
	"BaseButton": ["pressed", "toggled"],
	"Range": ["value_changed"],
	"Input": ["joy_connection_changed"],
}


func _initialize() -> void:
	var missing := 0
	for cls: String in CLASSES:
		if not ClassDB.class_exists(cls):
			print("MISSING class %s" % cls)
			missing += 1
	for key: String in METHODS:  # 「クラス#目印」は同じクラスを 2 回書くための名前(# の後ろは見ない)
		var cls := key.get_slice("#", 0)
		for m: String in METHODS[key]:
			if not ClassDB.class_has_method(cls, m):
				print("MISSING method %s.%s" % [cls, m])
				missing += 1
	for key: String in PROPS:
		var cls := key.get_slice("#", 0)
		var names := ClassDB.class_get_property_list(cls).map(func(p: Dictionary) -> String: return p["name"])
		for p: String in PROPS[key]:
			if not p in names:
				print("MISSING property %s.%s" % [cls, p])
				missing += 1
	for cls: String in SIGNALS:
		for s: String in SIGNALS[cls]:
			if not ClassDB.class_has_signal(cls, s):
				print("MISSING signal %s.%s" % [cls, s])
				missing += 1
	# Phase 2: Array の all・any(組み込みの型の関数は ClassDB に無いので、呼んで確かめる)
	if not ([1, 2].all(func(v: int) -> bool: return v > 0) and [1, 2].any(func(v: int) -> bool: return v == 2)):
		print("MISSING Array.all / Array.any")
		missing += 1
	# Phase 4: 曲の WAV を読むテスト(PackedByteArray.decode_s16。組み込みの型なので呼んで確かめる)
	if PackedByteArray([0x00, 0x80]).decode_s16(0) != -32768:
		print("MISSING PackedByteArray.decode_s16")
		missing += 1
	if ThemeDB.fallback_font == null:
		print("MISSING ThemeDB.fallback_font")
		missing += 1
	print("Godot %s" % Engine.get_version_info()["string"])
	print("audio driver %s、mix_rate %d" % [AudioServer.get_driver_name(), AudioServer.get_mix_rate()])
	if missing == 0:
		print("API_OK")
	quit(1 if missing else 0)
