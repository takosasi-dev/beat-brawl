# タイミング合わせの画面(Phase 0 の画面をそのまま残した物。起動引数 --calib で開く): 試しの曲を 2 層で鳴らし(4 小節ごとに fever の層を入れ・切り)、曲の位置・拍の輪・殴る人(待機・弱い殴り)を出す。
# タイミング合わせの試作: J を拍に合わせて 64 回 → 中央値・標準偏差・提案するずれ → Space でそのずれを足してもう 64 回(R-1)。
# 結果(測定ごとと曲の終わり)は user://r1_results.txt にも足す。
# --calib --smoke: 1 秒後に「絵が動いた・2 層を読めた・曲の位置が進んだ」を確かめて終わる(SMOKE_OK と終了コード 0)。
extends Node2D

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Beat := preload("res://core/beat.gd")
const Calib := preload("res://core/calib.gd")
const Music := preload("res://audio/music.gd")
const Sprites := preload("res://ui/sprites.gd")
const Actor := preload("res://ui/actor.gd")
const Kit := preload("res://ui/kit.gd")
const STAGE := "res://data/stages/test/test.json"
const RESULTS := "user://r1_results.txt"
const FLOOR_Y := 560.0
const HERO_X := 520.0
const RING := Vector2(64.0, 16.0)  # 拍の輪の一番大きい時の横・縦の半径(足元の楕円)

var stage: Dictionary = {}
var bpm := 120.0
var music: Node
var hero: AnimatedSprite2D
var calib: RefCounted
var run := 0  # 0 = 測定 1、1 = 測定 2、2 = 終わり
var waiting := false  # 1 回の測定が終わり、Space で次を始めるのを待っている(拍を叩く J と分ける)
var suggestion: Variant = null
var last_diff: Variant = null
var done_lines: Array = []
var beat_now := 0.0  # 曲の位置を拍の数に直した物
var drift := Vector2(INF, -INF)  # 曲の位置 − 壁の時計 の、DRIFT_WINDOW_MS ごとの平均の(最小, 最大)。落ち着いた後の最初の平均を 0 とする
var _drift_base: Variant = null
var _win_sum := 0.0
var _win_n := 0
var _win_start_ms := 0.0
var _wall0_us := 0
var _song_logged := false
var _info: Label
var _run_label: Label


func _ready() -> void:
	_label(S.TITLE, Vector2(0, 40), 56)
	_label(S.SUBTITLE, Vector2(0, 112), 24)
	_label(S.PHASE0_NOTE, Vector2(0, 672), 18)
	_info = _label("", Vector2(0, 160), 18)
	_run_label = _label("", Vector2(0, 230), 20)
	stage = _load_stage()
	music = Music.new()
	add_child(music)
	if stage.is_empty() or not music.setup(STAGE.get_base_dir(), stage["music"]):
		_info.text = S.NO_STAGE
	else:
		bpm = float(stage["bpm"])
	var sheet := Sprites.load_sheet("brawler")
	if sheet.is_empty():
		_run_label.text = S.NO_SHEET
	else:
		hero = Actor.new()
		hero.position = Vector2(HERO_X, FLOOR_Y)
		add_child(hero)
		hero.setup(sheet, "idle", 1)
	_start_run(0)
	if "--smoke" in OS.get_cmdline_user_args() or "--smoke" in OS.get_cmdline_args():
		get_tree().create_timer(B.SMOKE_SECONDS).timeout.connect(_smoke_end)


func _load_stage() -> Dictionary:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(STAGE))
	if typeof(doc) != TYPE_DICTIONARY or int(doc.get("version", 0)) != 1 or float(doc.get("bpm", 0)) <= 0:
		return {}
	return doc


func _start_run(n: int) -> void:
	run = n
	waiting = false
	last_diff = null
	calib = Calib.new(bpm, int(stage.get("offset_ms", 0)), 0 if n == 0 else int(suggestion))
	drift = Vector2(INF, -INF)
	_drift_base = null
	_win_n = 0
	_win_sum = 0.0
	_song_logged = false
	_wall0_us = Time.get_ticks_usec()
	if music.sync != null:
		music.play_from(0.0)


func _process(_delta: float) -> void:
	if not music.is_playing():
		if music.sync != null and not _song_logged:  # 曲が終わった
			_song_logged = true
			if run < 2 and not waiting:
				_finish_run()
			_write_result(S.SONG_END % [drift.x, drift.y], {"song_end": true})
		_update_text()
		return
	var ms: int = music.song_ms()
	beat_now = Beat.beat_pos(maxi(ms, 0), bpm, int(stage["offset_ms"]))
	_track_drift(ms)
	@warning_ignore("integer_division")
	var fever := (floori(beat_now) / 4 / B.DEMO_FEVER_BARS) % 2 == 1  # 小節の頭で切り替わる
	if fever != music.fever_on:
		music.set_fever(fever)
	if hero != null and not (hero.animation == &"light" and hero.is_playing()):
		hero.show_beat("idle", beat_now)
	_update_text()
	queue_redraw()


## 曲の位置 − 壁の時計 を、始めて DRIFT_SETTLE_MS 後から DRIFT_WINDOW_MS ごとに平均し、その動きの幅を drift に持つ
## (1 フレームごとの揺れと出だしを除く。R-1 の「1 曲の間に 20 ms」と比べるため)。
func _track_drift(ms: int) -> void:
	var wall := (Time.get_ticks_usec() - _wall0_us) / 1000.0
	if wall < B.DRIFT_SETTLE_MS:
		return
	if _win_n == 0:
		_win_start_ms = wall
	_win_sum += ms - wall
	_win_n += 1
	if wall - _win_start_ms >= B.DRIFT_WINDOW_MS:
		var mean := _win_sum / _win_n
		if _drift_base == null:
			_drift_base = mean
		drift = Vector2(minf(drift.x, mean - _drift_base), maxf(drift.y, mean - _drift_base))
		_win_n = 0
		_win_sum = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed("jump") and waiting:
		_start_run(run if suggestion == null else run + 1)
		return
	if not event.is_action_pressed("light"):
		return
	if hero != null:
		hero.play_beats("light", bpm)
	if waiting:
		return
	if run >= 2 or not music.is_playing():
		return
	var d: Variant = calib.press(music.song_ms())  # D-2: 届いたフレームの曲の位置
	if d != null:
		last_diff = d
		if calib.done():
			_finish_run()


func _finish_run() -> void:
	var label := _run_title()
	var med := Calib.median(calib.diffs)
	var sd := Calib.stddev(calib.diffs)
	var line := S.RUN_DONE % [label, calib.diffs.size(), med, sd]
	done_lines.append(line)
	if run == 0:
		suggestion = Calib.suggest(calib.diffs)
	_write_result(line, {"presses": calib.diffs.size(), "median_ms": med, "stddev_ms": sd, "diffs_ms": calib.diffs})
	if run == 0:
		waiting = true  # Space で測定 2(提案が無ければ測定 1 をやり直す)
	else:
		run = 2


func _write_result(line: String, extra: Dictionary) -> void:
	var f := FileAccess.open(RESULTS, FileAccess.READ_WRITE if FileAccess.file_exists(RESULTS) else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	var row := {"time": Time.get_datetime_string_from_system(), "run": run, "judge_offset_ms": calib.judge_offset_ms,
		"suggest_ms": suggestion, "drift_ms": [drift.x, drift.y] if drift.x <= drift.y else [],
		"output_latency_ms": AudioServer.get_output_latency() * 1000.0, "driver": AudioServer.get_driver_name()}
	row.merge(extra)
	f.store_string(line + "\n" + JSON.stringify(row) + "\n")


func _run_title() -> String:
	return S.RUN_LABELS[0] if run == 0 else S.RUN_LABELS[1] % int(suggestion)


func _update_text() -> void:
	var ms: int = music.song_ms() if music.is_playing() else 0
	@warning_ignore("integer_division")
	var lines := [S.CLOCK % [ms, floori(beat_now), floori(beat_now) / 4 + 1, AudioServer.get_output_latency() * 1000.0,
		S.ON if music.fever_on else S.OFF]]
	if drift.x <= drift.y:
		lines.append(S.DRIFT % [drift.x, drift.y])
	_info.text = "\n".join(lines)
	var r: Array = [S.HOW % B.CALIB_PRESSES]
	r.append_array(done_lines)
	if run == 2:
		r.append(S.ALL_DONE)
		r.append(ProjectSettings.globalize_path(RESULTS))
	elif waiting:
		r.append(S.NO_SUGGEST if suggestion == null else S.SUGGEST % int(suggestion))
	else:
		r.append(S.RUN_STATUS % [_run_title(), calib.diffs.size(), B.CALIB_PRESSES,
			"—" if last_diff == null else "%+.0f ms" % last_diff])
	_run_label.text = "\n".join(r)


func _draw() -> void:
	draw_line(Vector2(80, FLOOR_Y), Vector2(1200, FLOOR_Y), Color(1, 1, 1, 0.25), 2.0)
	# 拍の輪(FR-7 の試し): 拍の瞬間に一番大きく明るく、次の拍までに縮む
	var phase := fposmod(beat_now, 1.0)
	var k := 1.0 - phase
	var c := Kit.color("band")
	c.a = 0.25 + 0.75 * k * k
	var pts := PackedVector2Array()
	for i in 49:
		var t := TAU * i / 48.0
		pts.append(Vector2(HERO_X, FLOOR_Y) + Vector2(cos(t), sin(t)) * RING * (0.45 + 0.55 * k))
	draw_polyline(pts, c, 2.0 + 4.0 * k * k, true)


func _label(text: String, pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = Vector2(1280, size * 1.5)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	add_child(l)
	return l


func _smoke_end() -> void:
	var frames: int = hero.frames_seen if hero != null else 0
	var ms: int = music.song_ms()
	var ok: bool = frames > 0 and music.layers == 2 and ms >= B.SMOKE_MIN_SONG_MS
	print("SMOKE frames=%d layers=%d song_ms=%d latency_ms=%.1f driver=%s" % [frames, music.layers, ms,
		AudioServer.get_output_latency() * 1000.0, AudioServer.get_driver_name()])
	if ok:
		print("SMOKE_OK")
	music.player.stop()
	get_tree().quit(0 if ok else 1)
