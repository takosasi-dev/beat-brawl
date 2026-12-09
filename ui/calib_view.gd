# タイミング合わせの画面(FR-14・D-7): 試しの曲を鳴らし、J(パッド X)を拍に合わせて CALIB_PRESSES 回押させ、差の中央値・標準偏差・提案するずれを出す。
# 「このずれにする」を押した時だけ設定に入る(chose("approve", ずれ))。やり直す・もどる。測定の結果は user://r1_results.txt にも 1 行足す(R-1 の材料)。
# 曲の位置 − 壁の時計 の動きも出す(R-1 の材料)。押した時刻は届いたフレームの曲の位置(D-2)。今のずれを足して測るので、提案は今のずれからの足し算。
extends Control

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Beat := preload("res://core/beat.gd")
const Calib := preload("res://core/calib.gd")
const Music := preload("res://audio/music.gd")
const Actor := preload("res://ui/actor.gd")
const Kit := preload("res://ui/kit.gd")

signal chose(what: String, arg: Variant)

const STAGE := "res://data/stages/test/test.json"
const RESULTS := "user://r1_results.txt"
const FLOOR_Y := 520.0
const HERO_X := 640.0
const RING := Vector2(64.0, 16.0)

var sheet: Dictionary = {}
var current_offset := 0  # 今の判定のずれ(ms)
var stage: Dictionary = {}
var bpm := 120.0
var music: Music
var hero: Actor
var calib: Calib
var done := false
var suggestion: Variant = null  # 提案する判定のずれ(今のずれを足した物)。無ければ null
var last_diff: Variant = null
var beat_now := 0.0
var drift := Vector2(INF, -INF)  # 曲の位置 − 壁の時計 の、DRIFT_WINDOW_MS ごとの平均の(最小, 最大)。落ち着いた後の最初の平均を 0 とする
var _drift_base: Variant = null
var _win_sum := 0.0
var _win_n := 0
var _win_start_ms := 0.0
var _wall0_us := 0
var _info: Label
var _status: Label
var _box: VBoxContainer
var first: Button


func _ready() -> void:
	Kit.fill(self, Color(0, 0, 0, 0))  # 地は _draw で塗る(子の ColorRect だと輪の上に重なる)
	Kit.label(self, S.CALIB_TITLE, Vector2(0, 30), 40)
	Kit.label(self, S.CALIB_HOW % [Kit.key_name("light"), B.CALIB_PRESSES], Vector2(0, 100), 20)
	_info = Kit.label(self, "", Vector2(0, 140), 16, Kit.C_DIM)
	_status = Kit.label(self, "", Vector2(0, 200), 24)
	_box = Kit.menu(self, Vector2(440, 560), 400)
	_box.add_theme_constant_override("separation", 8)
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(STAGE))
	stage = doc if doc is Dictionary else {}
	music = Music.new()
	add_child(music)
	if stage.is_empty() or not music.setup(STAGE.get_base_dir(), stage["music"]):
		_status.text = S.NO_STAGE
	else:
		bpm = float(stage["bpm"])
	if not sheet.is_empty():
		hero = Actor.new()
		hero.position = Vector2(HERO_X, FLOOR_Y)
		add_child(hero)
		hero.setup(sheet, "idle", 1)
	start()


## 測定を始める(曲は頭から)。
func start() -> void:
	done = false
	suggestion = null
	last_diff = null
	calib = Calib.new(bpm, int(stage.get("offset_ms", 0)), current_offset)
	drift = Vector2(INF, -INF)
	_drift_base = null
	_win_n = 0
	_win_sum = 0.0
	_wall0_us = Time.get_ticks_usec()
	if music.sync != null:
		music.play_from(0.0)
	_buttons()


func _buttons() -> void:
	for c: Node in _box.get_children():
		c.queue_free()
	first = null
	if done and suggestion != null:
		first = Kit.button(_box, S.CALIB_APPROVE, func() -> void: chose.emit("approve", suggestion))
	if done:
		var again := Kit.button(_box, S.CALIB_AGAIN, start)
		first = again if first == null else first
	var back := Kit.button(_box, S.BACK, func() -> void: chose.emit("back", null))
	first = back if first == null else first
	focus_first()


func focus_first() -> void:
	if first != null:
		first.grab_focus()


func _process(_delta: float) -> void:
	if music.sync == null:
		return
	if not music.is_playing():
		if not done:
			_finish()  # 曲が終わった(押しが足りなければ提案なし)
		_update_text()
		return
	var ms: int = music.song_ms()
	beat_now = Beat.beat_pos(maxi(ms, 0), bpm, int(stage["offset_ms"]))
	_track_drift(ms)
	if hero != null and not (hero.animation == &"light" and hero.is_playing()):
		hero.show_beat("idle", beat_now)
	_update_text()
	queue_redraw()


## 曲の位置 − 壁の時計 を、始めて DRIFT_SETTLE_MS 後から DRIFT_WINDOW_MS ごとに平均し、その動きの幅を drift に持つ(R-1 の「1 曲の間に 20 ms」と比べる)。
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
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		chose.emit("back", null)
		return
	if not event.is_action_pressed("light"):
		return
	get_viewport().set_input_as_handled()
	press()


## 押した(届いたフレームの曲の位置。D-2)。
func press() -> void:
	if hero != null:
		hero.play_beats("light", bpm)
	if done or not music.is_playing():
		return
	var d: Variant = calib.press(music.song_ms())
	if d != null:
		last_diff = d
		if calib.done():
			_finish()


## 測定の終わり: 中央値・標準偏差・提案(今のずれ + 足りない分。−100〜+100、5 ms 刻み)。結果のファイルに 1 行。
func _finish() -> void:
	done = true
	var s: Variant = Calib.suggest(calib.diffs)
	suggestion = null if s == null else clampi(current_offset + int(s), B.OFFSET_MIN_MS, B.OFFSET_MAX_MS)
	_write_result()
	_buttons()


func _write_result() -> void:
	var f := FileAccess.open(RESULTS, FileAccess.READ_WRITE if FileAccess.file_exists(RESULTS) else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	var row := {"time": Time.get_datetime_string_from_system(), "judge_offset_ms": current_offset, "suggest_ms": suggestion,
		"presses": calib.diffs.size(), "median_ms": Calib.median(calib.diffs), "stddev_ms": Calib.stddev(calib.diffs), "diffs_ms": calib.diffs,
		"drift_ms": [drift.x, drift.y] if drift.x <= drift.y else [], "output_latency_ms": AudioServer.get_output_latency() * 1000.0,
		"driver": AudioServer.get_driver_name()}
	f.store_string(JSON.stringify(row) + "\n")


func _update_text() -> void:
	var ms: int = music.song_ms() if music.is_playing() else 0
	var lines := [S.CLOCK % [ms, floori(beat_now), floori(beat_now / 4.0) + 1, AudioServer.get_output_latency() * 1000.0]]
	if drift.x <= drift.y:
		lines.append(S.DRIFT % [drift.x, drift.y])
	_info.text = "\n".join(lines)
	if not done:
		_status.text = S.CALIB_STATUS % [calib.diffs.size(), B.CALIB_PRESSES, S.CALIB_NO_DIFF if last_diff == null else S.CALIB_DIFF % last_diff]
		return
	var r := [S.CALIB_DONE % [calib.diffs.size(), Calib.median(calib.diffs), Calib.stddev(calib.diffs)]]
	r.append(S.CALIB_NO_SUGGEST if suggestion == null else S.CALIB_SUGGEST % [int(suggestion), current_offset])
	_status.text = "\n".join(r)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Kit.C_BG)
	draw_line(Vector2(200, FLOOR_Y), Vector2(1080, FLOOR_Y), Kit.C_FLOOR_LINE, 2.0)
	# 拍の輪(FR-7 と同じ): 拍の瞬間に一番大きく明るく、次の拍までに縮む
	var k := 1.0 - fposmod(beat_now, 1.0)
	var c := Kit.color("band")
	c.a = 0.25 + 0.75 * k * k
	var pts := PackedVector2Array()
	for i in 49:
		var t := TAU * i / 48.0
		pts.append(Vector2(HERO_X, FLOOR_Y) + Vector2(cos(t), sin(t)) * RING * (0.45 + 0.55 * k))
	draw_polyline(pts, c, 2.0 + 4.0 * k * k, true)
