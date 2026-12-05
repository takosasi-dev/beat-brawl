# 面の画面(Phase 1): 面 1-1 の曲を鳴らし、毎フレーム「入力を渡す → 曲の位置まで world を進める」(D-1・§9.5)。snapshot を描き、events を演出と音に渡す。
# 当たり・拍の判定・敵の動きは core だけが決める。曲が終わると面の終わり、少し待って最初から。起動引数 --offset=<ms>・--shake=0|half|full・--no-flash・--calib。
# --smoke: bot の記録(作り物の曲の位置で作った物)を本物の曲の位置に合わせて流し、期待した events と記録と同じ最後の snapshot なら SMOKE_OK。
extends Node2D

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const World := preload("res://core/world.gd")
const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")
const Music := preload("res://audio/music.gd")
const Sfx := preload("res://audio/sfx.gd")
const Sprites := preload("res://ui/sprites.gd")
const Actor := preload("res://ui/actor.gd")
const Kit := preload("res://ui/kit.gd")
const Fx := preload("res://ui/fx.gd")

const CALIB_SCENE := "res://ui/calib_view.tscn"
const STAGE_ID := "1-1"
const FLOOR_Y := 560.0
const RING := Vector2(64.0, 16.0)  # 拍の輪の一番大きい時の横・縦の半径(足元の楕円)
const ENEMY_H := 140.0
# キーボードとゲームパッドの初期の割り当て(§9.1)。[キー, ボタン, 軸, 軸の向き]。pause は Phase 3(一時停止の画面)
const BINDINGS := {
	"move_left": [KEY_A, JOY_BUTTON_DPAD_LEFT, JOY_AXIS_LEFT_X, -1.0],
	"move_right": [KEY_D, JOY_BUTTON_DPAD_RIGHT, JOY_AXIS_LEFT_X, 1.0],
	"jump": [KEY_SPACE, JOY_BUTTON_A, -1, 0.0],
	"light": [KEY_J, JOY_BUTTON_X, -1, 0.0],
	"heavy": [KEY_K, JOY_BUTTON_Y, -1, 0.0],
	"dodge": [KEY_L, JOY_BUTTON_B, -1, 0.0],
}

var stage: Dictionary = {}
var world: World
var snap: Dictionary = {}
var fx := Fx.new()
var sfx: Sfx
var music: Music
var view := Node2D.new()  # 床・敵・殴る人。揺れはこのノードの位置で出す
var top := Node2D.new()  # 字(揺らさない)
var actor: Actor
var sheet: Dictionary = {}
var judge_offset := 0
var stage_error := ""
var _end_at := -1
# --smoke
var smoke := false
var _smoke_inputs: Array = []
var _smoke_pos := 0
var _smoke_expect: Dictionary = {}
var _smoke_seen := {}
var _max_ms := -1000000
var _draws := 0
var _steps_max := 0  # 1 フレームで回した step の最大(smoke で印字)
var _capped := 0  # 上限(MAX_STEPS_PER_FRAME)まで回したフレームの数


static func register_inputs() -> void:
	for action: String in BINDINGS:
		if InputMap.has_action(action):  # light・jump は project.godot にある(タイミング合わせの画面と同じ)
			continue
		var b: Array = BINDINGS[action]
		InputMap.add_action(action, 0.5)
		var key := InputEventKey.new()
		key.physical_keycode = b[0]
		InputMap.action_add_event(action, key)
		var pad := InputEventJoypadButton.new()
		pad.button_index = b[1]
		InputMap.action_add_event(action, pad)
		if int(b[2]) >= 0:
			var axis := InputEventJoypadMotion.new()
			axis.axis = b[2]
			axis.axis_value = b[3]
			InputMap.action_add_event(action, axis)


## 起動引数の判定のずれ(−100〜+100、5 ms 刻み。FR-15)。無ければ 0。
static func offset_from_args(args: Array) -> int:
	for a: String in args:
		if a.begins_with("--offset="):
			var v := int(snappedf(a.trim_prefix("--offset=").to_float(), B.OFFSET_STEP_MS))
			return clampi(v, B.OFFSET_MIN_MS, B.OFFSET_MAX_MS)
	return 0


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()) + Array(OS.get_cmdline_args())
	if "--calib" in args:
		get_tree().change_scene_to_file.call_deferred(CALIB_SCENE)
		return
	register_inputs()
	smoke = "--smoke" in args
	judge_offset = offset_from_args(args)
	for a: String in args:
		if a.begins_with("--shake="):
			fx.shake_scale = float(B.SHAKE_LEVELS.get(a.trim_prefix("--shake="), 1.0))
		elif a == "--no-flash":
			fx.flash_on = false
	sfx = Sfx.new()
	add_child(sfx)
	music = Music.new()
	add_child(music)
	add_child(view)
	add_child(top)
	view.draw.connect(_draw_view)
	top.draw.connect(_draw_top)
	sheet = Sprites.load_sheet("brawler")
	if not sheet.is_empty():
		actor = Actor.new()
		view.add_child(actor)
		actor.setup(sheet, "idle")
	_load_stage()
	if smoke:
		get_tree().create_timer(B.SMOKE_TIMEOUT_SECONDS).timeout.connect(_smoke_end.bind(false))
		if not stage.is_empty():
			var rec := Bot.record(stage, 1, judge_offset)
			_smoke_inputs = rec["inputs"]
			_smoke_expect = rec["snapshot"]
	if stage_error == "":
		_start()


## 面の json を読み、曲を読み、曲の長さと合わせて検査する(§9.4・§10)。読めなければ理由を出して遊ばせない。
func _load_stage() -> void:
	var r := Chart.load_stage(STAGE_ID)
	if not r["errors"].is_empty():
		stage_error = "%s\n%s" % [S.STAGE_ERROR, "\n".join(r["errors"])]
		return
	if not music.setup(Chart.path_of(STAGE_ID).get_base_dir(), r["stage"]["music"]):
		stage_error = "%s\n%s" % [S.STAGE_ERROR, "music"]
		return
	var errors := Chart.validate(r["stage"], music.length_ms)
	if not errors.is_empty():
		stage_error = "%s\n%s" % [S.STAGE_ERROR, "\n".join(errors)]
		return
	stage = r["stage"]


func _start() -> void:
	world = World.new(stage, 1, judge_offset)
	var f := Fx.new()
	f.shake_scale = fx.shake_scale
	f.flash_on = fx.flash_on
	fx = f
	snap = world.snapshot()
	_end_at = -1
	_max_ms = -1000000
	_smoke_pos = 0
	music.play_from(0.0)


## 聞こえている曲の位置。曲が止まったら(終わった)面の長さの先にして、終わりまで回す。
func _song_ms() -> int:
	if music.is_playing():
		return music.song_ms()
	return int(music.length_ms) + 100


func _read_input(ms: int) -> Dictionary:
	var ax := Input.get_axis("move_left", "move_right")
	return {"move_x": 0 if absf(ax) < 0.5 else int(signf(ax)), "jump": Input.is_action_just_pressed("jump"),
		"light": Input.is_action_just_pressed("light"), "heavy": Input.is_action_just_pressed("heavy"),
		"dodge": Input.is_action_just_pressed("dodge"), "song_ms": ms}


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if world != null and world.state() == "playing":
		var ms := _song_ms()
		_max_ms = maxi(_max_ms, ms)
		if smoke:  # 記録の入力を、その tick まで曲が進んだら渡す(押した位置は記録のまま。同じ tick の入力を取りこぼさない)
			var upto := world.tick_of(_max_ms)
			while _smoke_pos < _smoke_inputs.size() and world.tick_of(int(_smoke_inputs[_smoke_pos]["song_ms"])) <= upto:
				world.push_input(_smoke_inputs[_smoke_pos])
				_smoke_pos += 1
		else:
			world.push_input(_read_input(ms))  # D-2: 押した位置は、届いたフレームの曲の位置
		var n := world.advance_to(ms)
		_steps_max = maxi(_steps_max, n)
		_capped += 1 if n == B.MAX_STEPS_PER_FRAME else 0
		for e: Dictionary in world.events():
			_on_event(e, now)
		snap = world.snapshot()
		if world.state() == "ended":
			_end_at = now + B.STAGE_END_WAIT_MS
	if _end_at >= 0 and now >= _end_at:
		if smoke:
			_smoke_end(true)
			return
		_start()
	_update_actor()
	view.position = fx.offset(now)
	view.queue_redraw()
	top.queue_redraw()


func _on_event(e: Dictionary, now: int) -> void:
	fx.on_event(e, now)
	var t: String = e["type"]
	var key := t if t != "judge" and t != "hit" else "%s_%s" % [t, e["timing"]]
	_smoke_seen[key] = int(_smoke_seen.get(key, 0)) + 1
	match t:
		"hit":
			sfx.play("heavy" if e["by"] == "heavy" and e["timing"] != "miss" else "hit_" + str(e["timing"]))
		"dodge":
			sfx.play("dodge")
		"enemy_attack":
			sfx.play("swing")
		"hurt":
			sfx.play("hurt")
		"down":
			sfx.play("down")


func _update_actor() -> void:
	if actor == null or snap.is_empty():
		return
	var p: Dictionary = snap["brawler"]
	actor.position = Vector2(p["pos"][0], FLOOR_Y)
	var face: int = p["facing"]
	var ph: float = p["anim_beat_phase"]
	var anim: String = p["anim"]
	var frames: SpriteFrames = sheet["frames"]
	var has := func(a: String) -> bool: return frames.has_animation(a)
	match anim:
		"walk" when has.call("walk"):
			actor.show_frame("walk", _loop_frame("walk", ph), face)
		"light":
			actor.show_frame("light", floori(ph / float(sheet["beats"]["light"]) * frames.get_frame_count("light")), face)
		"heavy_wind" when has.call("heavy"):  # 強い殴りの前半(溜め)を、当たる拍までの進みで
			actor.show_frame("heavy", floori(ph * frames.get_frame_count("heavy") / 2.0), face)
		"heavy" when has.call("heavy"):  # 後半(当たった後)を 1 拍で
			var half := int(frames.get_frame_count("heavy") / 2.0)
			actor.show_frame("heavy", half + floori(ph * half), face)
		"heavy":
			actor.show_frame("light", 0, face)
		"dodge" when has.call("dodge"):  # 下がる長さ(tick)で全部のコマを流す
			var ticks: float = ph * 60.0 * B.TICK_HZ / float(stage["bpm"])
			actor.show_frame("dodge", floori(ticks / B.DODGE_TICKS * frames.get_frame_count("dodge")), face)
		_:
			actor.show_frame("idle", _loop_frame("idle", float(snap["beat"]["index"]) + float(snap["beat"]["phase"])), face)
	actor.modulate.a = 0.55 if bool(p["invuln"]) else 1.0


## 繰り返す動きの、拍の位置に合うコマ(D-8)。
func _loop_frame(anim: String, beat_pos: float) -> int:
	var beats: float = sheet["beats"][anim]
	return floori(fposmod(beat_pos, beats) / beats * sheet["frames"].get_frame_count(anim))


func _draw_view() -> void:
	_draws += 1
	view.draw_rect(Rect2(-40, FLOOR_Y, 1360, 200), Kit.C_BG_FLOOR)
	view.draw_line(Vector2(-40, FLOOR_Y), Vector2(1320, FLOOR_Y), Kit.C_FLOOR_LINE, 2.0)
	if world == null or snap.is_empty():
		return
	var now := Time.get_ticks_msec()
	_draw_ring()
	var lit := fx.flash_ids(now)
	for e: Dictionary in snap["enemies"]:
		_draw_enemy(e, now, int(e["id"]) in lit)
	for s: Dictionary in fx.live_sparks(now):
		_draw_spark(s)


## 足元の拍の輪(FR-7): 拍の瞬間に一番大きく明るく、次の拍までに縮む。snapshot の拍の位置だけで描く(音量に関わらない。D-10)。
func _draw_ring() -> void:
	var k := 1.0 - float(snap["beat"]["phase"])
	var c := Kit.color("band")
	c.a = 0.25 + 0.75 * k * k
	var center := Vector2(snap["brawler"]["pos"][0], FLOOR_Y)
	var pts := PackedVector2Array()
	for i in 49:
		var t := TAU * i / 48.0
		pts.append(center + Vector2(cos(t), sin(t)) * RING * (0.45 + 0.55 * k))
	view.draw_polyline(pts, c, 2.0 + 4.0 * k * k, true)


## 形だけの敵(絵は Phase 5)。dummy は木の人形、puncher は丸い体と拳。頭の上に数え(FR-8)。
func _draw_enemy(e: Dictionary, now: int, lit: bool) -> void:
	var x: float = e["pos"][0]
	var a := 1.0
	var squash := 1.0
	if e["state"] == "down":
		var t := fx.down_t(int(e["id"]), now)
		if t < 0.0 or t >= 1.0:
			return
		a = 1.0 - t
		squash = 1.0 - 0.5 * t
	var f: int = e["facing"]
	var base := Vector2(x, FLOOR_Y)
	if e["kind"] == "dummy":
		view.draw_rect(Rect2(base + Vector2(-34, -10), Vector2(68, 10)), Color(Kit.C_WOOD_DARK, a))
		view.draw_rect(Rect2(base + Vector2(-8, -ENEMY_H * squash), Vector2(16, ENEMY_H * squash)), Color(Kit.C_WOOD_DARK, a))
		view.draw_rect(Rect2(base + Vector2(-26, -ENEMY_H * 0.78 * squash), Vector2(52, ENEMY_H * 0.45 * squash)), Color(Kit.C_WOOD, a))
		view.draw_circle(base + Vector2(0, -ENEMY_H * 0.9 * squash), 20.0, Color(Kit.C_WOOD, a))
		view.draw_line(base + Vector2(-44, -ENEMY_H * 0.66 * squash), base + Vector2(44, -ENEMY_H * 0.66 * squash), Color(Kit.C_WOOD_DARK, a), 8.0)
	else:
		var c := base + Vector2(0, -ENEMY_H * 0.45 * squash)
		var r := 46.0
		view.draw_circle(c, r + 3.0, Color(Kit.C_LINE, a))
		view.draw_circle(c, r, Color(Kit.C_PUNCHER, a))
		var eye := c + Vector2(f * r * 0.4, -r * 0.25)
		view.draw_circle(eye, r * 0.18, Color(Kit.C_EYE_WHITE, a))
		view.draw_circle(eye + Vector2(f * 3, 0), r * 0.09, Color(Kit.C_LINE, a))
		var punching: bool = e["state"] == "attack" and e["count"] == null
		var fist := c + Vector2(f * (r + (52.0 if punching else 14.0)), r * 0.2)
		view.draw_circle(fist, 17.0, Color(Kit.C_LINE, a))
		view.draw_circle(fist, 14.0, Color(Kit.C_PUNCHER_FIST, a))
		view.draw_line(base + Vector2(-18, 0), base + Vector2(-14, -ENEMY_H * 0.12), Color(Kit.C_LINE, a), 6.0)
		view.draw_line(base + Vector2(18, 0), base + Vector2(14, -ENEMY_H * 0.12), Color(Kit.C_LINE, a), 6.0)
		if punching:
			view.draw_string(ThemeDB.fallback_font, c + Vector2(-12, -r - 24), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, Kit.C_ATTACK)
	if lit:  # 白く光る 1 コマ(光を切ったら fx が空を返す)
		view.draw_circle(base + Vector2(0, -ENEMY_H * 0.5), 56.0, Color(1, 1, 1, 0.85))
	if e["count"] != null:  # 数え 3・2・1(FR-8・D-5)。拍ごとに変わる
		var at := base + Vector2(0, -ENEMY_H - 46)
		view.draw_circle(at, 26.0, Kit.C_LINE)
		view.draw_arc(at, 26.0, 0, TAU, 32, Kit.C_COUNT, 3.0)
		view.draw_string(ThemeDB.fallback_font, at + Vector2(-26, 13), str(e["count"]), HORIZONTAL_ALIGNMENT_CENTER, 52, 36, Kit.C_COUNT)


## 当たりの印(FR-5): ぴったり = 金の星、良 = 青緑の輪、外れ = 灰色の小さな煙。強い殴りは大きく。
func _draw_spark(s: Dictionary) -> void:
	var e := _enemy(int(s["id"]))
	if e.is_empty():
		return
	var c := Vector2(e["pos"][0], FLOOR_Y - ENEMY_H * 0.55)
	var t: float = s["t"]
	var col: Color = Kit.C_TIMING[s["timing"]]
	col.a = 1.0 - t
	var size := (1.6 if s["heavy"] else 1.0)
	match s["timing"]:
		"perfect":
			var pts := PackedVector2Array()
			for i in 16:
				var ang := TAU * i / 16.0 + t
				var rr := (70.0 if i % 2 == 0 else 28.0) * size * (0.6 + 0.6 * t)
				pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
			view.draw_colored_polygon(pts, col)
		"good":
			view.draw_arc(c, 34.0 * size * (0.5 + t), 0, TAU, 32, col, 8.0 * (1.0 - t) + 2.0)
		_:
			view.draw_circle(c + Vector2(0, -10 * t), 16.0 * size * (0.6 + 0.4 * t), col)


func _enemy(id: int) -> Dictionary:
	for e: Dictionary in snap["enemies"]:
		if int(e["id"]) == id:
			return e
	return {}


func _draw_top() -> void:
	var font := ThemeDB.fallback_font
	if stage_error != "":
		top.draw_string(font, Vector2(0, 320), stage_error, HORIZONTAL_ALIGNMENT_CENTER, 1280, 26, Kit.C_TEXT)
		return
	if snap.is_empty():
		return
	var now := Time.get_ticks_msec()
	var bar := mini(int(snap["beat"]["bar"]), int(stage["bars"]))
	top.draw_string(font, Vector2(40, 44), S.HUD_STAGE % [stage["id"], bar, int(stage["bars"])], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Kit.C_TEXT)
	if judge_offset != 0:
		top.draw_string(font, Vector2(40, 74), S.HUD_OFFSET % judge_offset, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Kit.C_DIM)
	# 乗り続けた数(大きく出すのはここ 1 か所)
	var n: int = snap["streak"]
	var size := int(56 * fx.bump(now))
	var col := Kit.C_TEXT if n > 0 else Kit.C_DIM
	top.draw_string(font, Vector2(0, 70), S.HUD_STREAK_LABEL, HORIZONTAL_ALIGNMENT_CENTER, 1280, 20, Kit.C_DIM)
	top.draw_string_outline(font, Vector2(0, 70 + size), S.HUD_STREAK % n, HORIZONTAL_ALIGNMENT_CENTER, 1280, size, 8, Kit.C_LINE)
	top.draw_string(font, Vector2(0, 70 + size), S.HUD_STREAK % n, HORIZONTAL_ALIGNMENT_CENTER, 1280, size, col)
	# 押した時の判定の字(殴る人の頭の上)
	var jt := fx.judge_t(now)
	if jt >= 0.0:
		var tc: Color = Kit.C_TIMING[fx.judge_text["timing"]]
		tc.a = 1.0 - jt * jt
		var at := Vector2(float(snap["brawler"]["pos"][0]) - 100 + view.position.x, FLOOR_Y - 190 - 24 * jt)
		top.draw_string_outline(font, at, S.JUDGE[fx.judge_text["timing"]], HORIZONTAL_ALIGNMENT_CENTER, 200, 30, 6, Color(Kit.C_LINE, tc.a))
		top.draw_string(font, at, S.JUDGE[fx.judge_text["timing"]], HORIZONTAL_ALIGNMENT_CENTER, 200, 30, tc)
	if snap["state"] == "ended":
		top.draw_string_outline(font, Vector2(0, 330), S.STAGE_END, HORIZONTAL_ALIGNMENT_CENTER, 1280, 64, 10, Kit.C_LINE)
		top.draw_string(font, Vector2(0, 330), S.STAGE_END, HORIZONTAL_ALIGNMENT_CENTER, 1280, 64, Kit.C_COUNT)
		top.draw_string(font, Vector2(0, 380), S.STAGE_RESTART, HORIZONTAL_ALIGNMENT_CENTER, 1280, 22, Kit.C_DIM)
	top.draw_string(font, Vector2(0, 700), S.CONTROLS, HORIZONTAL_ALIGNMENT_CENTER, 1280, 16, Kit.C_DIM)


func _smoke_end(finished: bool) -> void:
	var g := func(k: String) -> int: return int(_smoke_seen.get(k, 0))
	var same: bool = world != null and world.snapshot() == _smoke_expect
	var on: int = g.call("hit_perfect") + g.call("hit_good")
	print("SMOKE beats=%d hits_perfect=%d hits_good=%d hits_miss=%d heavy=%d dodge=%d enemy_count=%d enemy_attack=%d hurt=%d down=%d stage_end=%d sfx=%d draws=%d same_as_record=%s" % [
		g.call("beat"), g.call("hit_perfect"), g.call("hit_good"), g.call("hit_miss"), g.call("heavy_land"), g.call("dodge"),
		g.call("enemy_count"), g.call("enemy_attack"), g.call("hurt"), g.call("down"), g.call("stage_end"),
		sfx.played if sfx != null else 0, _draws, same])
	print("SMOKE song_ms=%d latency_ms=%.1f driver=%s offset=%d steps_max=%d capped_frames=%d" % [_max_ms,
		AudioServer.get_output_latency() * 1000.0, AudioServer.get_driver_name(), judge_offset, _steps_max, _capped])
	var ok: bool = finished and same and g.call("stage_end") == 1 and on >= 15 and g.call("dodge") >= 1 \
		and g.call("enemy_attack") >= 1 and g.call("down") == 5 and _draws > 0 and sfx.played > 0
	if ok:
		print("SMOKE_OK")
	if music != null and music.player != null:
		music.player.stop()
	get_tree().quit(0 if ok else 1)
