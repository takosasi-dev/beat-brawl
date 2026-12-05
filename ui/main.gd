# 面の画面(Phase 2): 毎フレーム「入力を渡す → 曲の位置まで world を進める」(D-1・§9.5)、snapshot を描き events を演出と音に。判定・評価は core だけ。
# 曲の終わりで評価、体力 0 なら倒れて曲の最初から(FR-11)。引数 --stage=<id>(既定 1-1)・--offset=<ms>・--shake=0|half|full・--no-flash・--calib。
# --smoke: 面 check を、1 回目は押さずに倒れ、2 回目は bot の記録を本物の曲の位置で流す。期待した events と記録と同じ最後の snapshot なら SMOKE_OK。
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
const EnemyKinds := preload("res://core/enemy_kinds.gd")

const CALIB_SCENE := "res://ui/calib_view.tscn"
const DEFAULT_STAGE := "1-1"
const SMOKE_STAGE := "check"  # 敵 6 種・見切り避け・フィーバー・被弾を通す確認用の面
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

var stage_id := DEFAULT_STAGE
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
var _result := {}  # stage_end か stage_fail の event(評価)
var _attempt := 0  # 何回目の通しか(やり直しで 1 増える)
# --smoke
var smoke := false
var _smoke_inputs: Array = []
var _smoke_pos := 0
var _smoke_expect: Dictionary = {}
var _smoke_seen := {}
var _attack_kinds := {}  # 殴った敵の種類
var _fever_switches := 0  # 曲の fever の層を入・切した回数
var _restart_ms: Array = []  # やり直しの直後の数フレームの曲の位置(smoke で印字)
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


## 起動引数の面(--stage=<id>)。無ければ 1-1。区域選択の画面は Phase 3。
static func stage_from_args(args: Array) -> String:
	for a: String in args:
		if a.begins_with("--stage="):
			return a.trim_prefix("--stage=")
	return DEFAULT_STAGE


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()) + Array(OS.get_cmdline_args())
	if "--calib" in args:
		get_tree().change_scene_to_file.call_deferred(CALIB_SCENE)
		return
	register_inputs()
	smoke = "--smoke" in args
	judge_offset = offset_from_args(args)
	stage_id = SMOKE_STAGE if smoke else stage_from_args(args)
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
	var r := Chart.load_stage(stage_id)
	if not r["errors"].is_empty():
		stage_error = "%s\n%s" % [S.STAGE_ERROR, "\n".join(r["errors"])]
		return
	if not music.setup(Chart.path_of(stage_id).get_base_dir(), r["stage"]["music"]):
		stage_error = "%s\n%s" % [S.STAGE_ERROR, "music"]
		return
	var errors := Chart.validate(r["stage"], music.length_ms)
	if not errors.is_empty():
		stage_error = "%s\n%s" % [S.STAGE_ERROR, "\n".join(errors)]
		return
	stage = r["stage"]


## 面を最初から(曲も最初から。FR-11)。
func _start() -> void:
	_attempt += 1
	world = World.new(stage, 1, judge_offset)
	var f := Fx.new()
	f.shake_scale = fx.shake_scale
	f.flash_on = fx.flash_on
	fx = f
	snap = world.snapshot()
	_end_at = -1
	_result = {}
	_max_ms = -1000000
	_smoke_pos = 0
	_restart_ms = []
	music.set_fever(false)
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
		if _restart_ms.size() < 5:
			_restart_ms.append(ms)
		_max_ms = maxi(_max_ms, ms)
		if smoke:
			# 1 回目は押さない(倒れてやり直しを通す)。2 回目は記録の入力を、その tick まで曲が進んだら渡す(押した位置は記録のまま)
			var upto := world.tick_of(_max_ms)
			while _attempt >= 2 and _smoke_pos < _smoke_inputs.size() and world.tick_of(int(_smoke_inputs[_smoke_pos]["song_ms"])) <= upto:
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
		if world.state() != "playing":
			_end_at = now + B.STAGE_END_WAIT_MS
	if _end_at >= 0 and now >= _end_at:
		if smoke and world.state() == "ended":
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
	_count(key)
	match t:
		"hit":
			sfx.play("heavy" if e["by"] == "heavy" and e["timing"] != "miss" else "hit_" + str(e["timing"]))
			if e["guarded"]:
				_count("hit_guarded")
			if e["counter"]:
				_count("hit_counter")
		"dodge":
			sfx.play("dodge")
			if e["counter"]:
				_count("dodge_counter")
		"enemy_count":
			if int(e["half"]) % 2 == 1:  # 裏拍の数え = drummer で縮んだ数え
				_count("count_fast")
		"enemy_attack":
			sfx.play("swing")
			for en: EnemyKinds.Enemy in world.enemies:
				if en.id == int(e["id"]):
					_attack_kinds[en.kind] = true
		"guard_break":
			sfx.play("heavy")
		"hurt":
			sfx.play("hurt")
		"down":
			sfx.play("down")
		"fever_start", "fever_end":  # 曲の fever の層は小節の頭で切り替える(FR-9。event が小節の頭で出る)
			music.set_fever(t == "fever_start")
			_fever_switches += 1
		"stage_end", "stage_fail":
			_result = e


func _count(key: String) -> void:
	_smoke_seen[key] = int(_smoke_seen.get(key, 0)) + 1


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
		_:  # 待機。被弾は被弾の絵が無いので、待機の絵を赤くする(絵の作り込みは Phase 5)
			actor.show_frame("idle", _loop_frame("idle", float(snap["beat"]["index"]) + float(snap["beat"]["phase"])), face)
	var c := Kit.C_HURT if anim == "hurt" else Color.WHITE
	c.a = 0.55 if bool(p["invuln"]) else 1.0
	actor.modulate = c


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


## 足元の拍の輪(FR-7): 拍の瞬間に一番大きく明るく、次の拍までに縮む。snapshot の拍の位置だけで描く(音量に関わらない。D-10)。フィーバー中は色が変わる。
func _draw_ring() -> void:
	var k := 1.0 - float(snap["beat"]["phase"])
	var c := Kit.C_FEVER if snap["fever"]["active"] else Kit.color("band")
	c.a = 0.25 + 0.75 * k * k
	var center := Vector2(snap["brawler"]["pos"][0], FLOOR_Y)
	var pts := PackedVector2Array()
	for i in 49:
		var t := TAU * i / 48.0
		pts.append(center + Vector2(cos(t), sin(t)) * RING * (0.45 + 0.55 * k))
	view.draw_polyline(pts, c, 2.0 + 4.0 * k * k, true)


## 形だけの敵(絵は Phase 5)。種類ごとに色と持ち物を変える。頭の上に数え(FR-8)。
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
	var kind: String = e["kind"]
	var punching: bool = (e["state"] == "attack" or e["state"] == "rush") and e["count"] == null
	if kind == "dummy":
		view.draw_rect(Rect2(base + Vector2(-34, -10), Vector2(68, 10)), Color(Kit.C_WOOD_DARK, a))
		view.draw_rect(Rect2(base + Vector2(-8, -ENEMY_H * squash), Vector2(16, ENEMY_H * squash)), Color(Kit.C_WOOD_DARK, a))
		view.draw_rect(Rect2(base + Vector2(-26, -ENEMY_H * 0.78 * squash), Vector2(52, ENEMY_H * 0.45 * squash)), Color(Kit.C_WOOD, a))
		view.draw_circle(base + Vector2(0, -ENEMY_H * 0.9 * squash), 20.0, Color(Kit.C_WOOD, a))
		view.draw_line(base + Vector2(-44, -ENEMY_H * 0.66 * squash), base + Vector2(44, -ENEMY_H * 0.66 * squash), Color(Kit.C_WOOD_DARK, a), 8.0)
	else:
		var r := 38.0 if kind == "twin" else 46.0
		var body: Color = {"puncher": Kit.C_PUNCHER, "rusher": Kit.C_RUSHER, "guard": Kit.C_GUARD, "drummer": Kit.C_DRUMMER}.get(kind, Kit.C_PUNCHER)
		if kind == "twin":
			body = Kit.C_TWIN[0 if e["lead"] else 1]
		var c := base + Vector2(0, -ENEMY_H * 0.45 * squash)
		if kind == "rusher" and e["state"] == "rush":  # 突進の筋
			for i in 3:
				view.draw_line(c + Vector2(-f * (r + 20 + 26 * i), -20 + 20 * i), c + Vector2(-f * (r + 90 + 26 * i), -20 + 20 * i), Color(Kit.C_TEXT, 0.6 * a), 4.0)
		view.draw_circle(c, r + 3.0, Color(Kit.C_LINE, a))
		view.draw_circle(c, r, Color(body, a))
		var eye := c + Vector2(f * r * 0.4, -r * 0.25)
		view.draw_circle(eye, r * 0.18, Color(Kit.C_EYE_WHITE, a))
		view.draw_circle(eye + Vector2(f * 3, 0), r * 0.09, Color(Kit.C_LINE, a))
		view.draw_line(base + Vector2(-18, 0), base + Vector2(-14, -ENEMY_H * 0.12), Color(Kit.C_LINE, a), 6.0)
		view.draw_line(base + Vector2(18, 0), base + Vector2(14, -ENEMY_H * 0.12), Color(Kit.C_LINE, a), 6.0)
		match kind:
			"rusher":  # 角
				var tip := c + Vector2(f * (r + 34), -r * 0.35)
				view.draw_colored_polygon(PackedVector2Array([c + Vector2(f * r * 0.7, -r * 0.7), tip, c + Vector2(f * r * 0.9, -r * 0.1)]),
					Color(Kit.C_RUSHER_HORN, a))
			"guard":  # 盾(構えている間は前、崩れたら下に)
				var at := c + (Vector2(f * (r + 10), -r * 0.6) if e["guard"] else Vector2(f * (r - 6), r * 0.35))
				var size := Vector2(18, 92) if e["guard"] else Vector2(70, 16)
				view.draw_rect(Rect2(at - Vector2(size.x * 0.5, 0) - Vector2(2, 2), size + Vector2(4, 4)), Color(Kit.C_LINE, a))
				view.draw_rect(Rect2(at - Vector2(size.x * 0.5, 0), size), Color(Kit.C_SHIELD, a))
			"drummer":  # 太鼓と撥(拍で振り下ろす)
				var drum := c + Vector2(f * (r + 34), r * 0.25)
				view.draw_rect(Rect2(drum - Vector2(28, 24), Vector2(56, 48)), Color(Kit.C_LINE, a))
				view.draw_rect(Rect2(drum - Vector2(25, 21), Vector2(50, 42)), Color(Kit.C_DRUM, a))
				var lift := 0.0 if e["state"] != "drum" else float(snap["beat"]["phase"])
				var hand := c + Vector2(f * r * 0.6, -r * 0.1)
				view.draw_line(hand, drum + Vector2(0, -24 - 40 * lift), Color(Kit.C_LINE, a), 6.0)
		if kind != "drummer" and kind != "guard":  # 拳
			var fist := c + Vector2(f * (r + (52.0 if punching else 14.0)), r * 0.2)
			view.draw_circle(fist, 17.0, Color(Kit.C_LINE, a))
			view.draw_circle(fist, 14.0, Color(Kit.C_PUNCHER_FIST, a))
		if punching:
			view.draw_string(ThemeDB.fallback_font, c + Vector2(-12, -r - 24), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, Kit.C_ATTACK)
	if lit:  # 白く光る 1 コマ(光を切ったら fx が空を返す)
		view.draw_circle(base + Vector2(0, -ENEMY_H * 0.5), 56.0, Color(1, 1, 1, 0.85))
	if e["count"] != null:  # 数え 3・2・1(FR-8・D-5)。拍ごと(drummer が叩いている間は半拍ごと)に変わる
		var at := base + Vector2(0, -ENEMY_H - 46)
		view.draw_circle(at, 26.0, Kit.C_LINE)
		view.draw_arc(at, 26.0, 0, TAU, 32, Kit.C_COUNT, 3.0)
		view.draw_string(ThemeDB.fallback_font, at + Vector2(-26, 13), str(e["count"]), HORIZONTAL_ALIGNMENT_CENTER, 52, 36, Kit.C_COUNT)


## 当たりの印(FR-5): ぴったり = 金の星、良 = 青緑の輪、外れ = 灰色の小さな煙。強い殴りは大きく。構えに止められたら盾の色の弧。
func _draw_spark(s: Dictionary) -> void:
	var e := _enemy(int(s["id"]))
	if e.is_empty():
		return
	var c := Vector2(e["pos"][0], FLOOR_Y - ENEMY_H * 0.55)
	var t: float = s["t"]
	var col: Color = Kit.C_TIMING[s["timing"]]
	col.a = 1.0 - t
	var size := (1.6 if s["heavy"] else 1.0)
	if s["guarded"]:
		var g := Color(Kit.C_SHIELD, 1.0 - t)
		view.draw_arc(c, 40.0 + 20.0 * t, -PI * 0.6, PI * 0.6, 16, g, 6.0)
		view.draw_string(ThemeDB.fallback_font, c + Vector2(-60, -60 - 20 * t), S.GUARDED, HORIZONTAL_ALIGNMENT_CENTER, 120, 22, g)
		return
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
	# 体力(FR-10)
	top.draw_string(font, Vector2(40, 82), S.HUD_HP, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Kit.C_DIM)
	for i in B.PLAYER_HP:
		var at := Vector2(100 + 30 * i, 76)
		top.draw_circle(at, 11.0, Kit.C_LINE)
		top.draw_circle(at, 9.0, Kit.C_HP if i < int(snap["brawler"]["hp"]) else Kit.C_BG_FLOOR)
	if judge_offset != 0:
		top.draw_string(font, Vector2(40, 112), S.HUD_OFFSET % judge_offset, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Kit.C_DIM)
	# 乗り続けた数(大きく出すのはここ 1 か所)
	var n: int = snap["streak"]
	var size := int(56 * fx.bump(now))
	var col := Kit.C_TEXT if n > 0 else Kit.C_DIM
	top.draw_string(font, Vector2(0, 70), S.HUD_STREAK_LABEL, HORIZONTAL_ALIGNMENT_CENTER, 1280, 20, Kit.C_DIM)
	top.draw_string_outline(font, Vector2(0, 70 + size), S.HUD_STREAK % n, HORIZONTAL_ALIGNMENT_CENTER, 1280, size, 8, Kit.C_LINE)
	top.draw_string(font, Vector2(0, 70 + size), S.HUD_STREAK % n, HORIZONTAL_ALIGNMENT_CENTER, 1280, size, col)
	# フィーバー(FR-9)
	if snap["fever"]["active"]:
		var pulse := 1.0 - float(snap["beat"]["phase"])
		var fc := Color(Kit.C_FEVER, 0.6 + 0.4 * pulse)
		top.draw_string_outline(font, Vector2(880, 52), S.FEVER, HORIZONTAL_ALIGNMENT_RIGHT, 360, 40, 8, Kit.C_LINE)
		top.draw_string(font, Vector2(880, 52), S.FEVER, HORIZONTAL_ALIGNMENT_RIGHT, 360, 40, fc)
		top.draw_string(font, Vector2(880, 82), S.FEVER_LEFT % int(snap["fever"]["bars_left"]), HORIZONTAL_ALIGNMENT_RIGHT, 360, 18, Kit.C_DIM)
	var head := Vector2(float(snap["brawler"]["pos"][0]) - 100 + view.position.x, FLOOR_Y - 190)
	# 見切り避けの次の技(FR-4)
	if snap["brawler"]["counter"]:
		top.draw_string_outline(font, head + Vector2(0, 52), S.COUNTER_READY % int(B.COUNTER_MUL), HORIZONTAL_ALIGNMENT_CENTER, 200, 18, 5, Kit.C_LINE)
		top.draw_string(font, head + Vector2(0, 52), S.COUNTER_READY % int(B.COUNTER_MUL), HORIZONTAL_ALIGNMENT_CENTER, 200, 18, Kit.C_COUNT)
	var ct := fx.counter_t(now)
	if ct >= 0.0:
		var cc := Color(Kit.C_COUNT, 1.0 - ct * ct)
		top.draw_string_outline(font, head + Vector2(0, -40 - 20 * ct), S.COUNTER, HORIZONTAL_ALIGNMENT_CENTER, 200, 34, 6, Color(Kit.C_LINE, cc.a))
		top.draw_string(font, head + Vector2(0, -40 - 20 * ct), S.COUNTER, HORIZONTAL_ALIGNMENT_CENTER, 200, 34, cc)
	# 押した時の判定の字(殴る人の頭の上)
	var jt := fx.judge_t(now)
	if jt >= 0.0:
		var tc: Color = Kit.C_TIMING[fx.judge_text["timing"]]
		tc.a = 1.0 - jt * jt
		var at := head + Vector2(0, -24 * jt)
		top.draw_string_outline(font, at, S.JUDGE[fx.judge_text["timing"]], HORIZONTAL_ALIGNMENT_CENTER, 200, 30, 6, Color(Kit.C_LINE, tc.a))
		top.draw_string(font, at, S.JUDGE[fx.judge_text["timing"]], HORIZONTAL_ALIGNMENT_CENTER, 200, 30, tc)
	if not _result.is_empty():
		var failed: bool = _result["type"] == "stage_fail"
		var title: String = S.FAILED if failed else S.STAGE_END
		top.draw_string_outline(font, Vector2(0, 300), title, HORIZONTAL_ALIGNMENT_CENTER, 1280, 64, 10, Kit.C_LINE)
		top.draw_string(font, Vector2(0, 300), title, HORIZONTAL_ALIGNMENT_CENTER, 1280, 64, Kit.C_ATTACK if failed else Kit.C_COUNT)
		if not failed:  # 評価(§9.10)
			var g := S.GRADE % _result["grade"]
			top.draw_string_outline(font, Vector2(0, 370), g, HORIZONTAL_ALIGNMENT_CENTER, 1280, 48, 8, Kit.C_LINE)
			top.draw_string(font, Vector2(0, 370), g, HORIZONTAL_ALIGNMENT_CENTER, 1280, 48, Kit.C_TEXT)
			var line := S.RESULT_LINE % [roundi(100.0 * float(_result["perfect_rate"])), roundi(100.0 * float(_result["good_rate"])),
				int(_result["hurts"]), S.YES if _result["all_down"] else S.NO]
			top.draw_string(font, Vector2(0, 410), line, HORIZONTAL_ALIGNMENT_CENTER, 1280, 22, Kit.C_TEXT)
		top.draw_string(font, Vector2(0, 446), S.FAILED_RESTART if failed else S.STAGE_RESTART, HORIZONTAL_ALIGNMENT_CENTER, 1280, 22, Kit.C_DIM)
	top.draw_string(font, Vector2(0, 700), S.CONTROLS, HORIZONTAL_ALIGNMENT_CENTER, 1280, 16, Kit.C_DIM)


func _smoke_end(finished: bool) -> void:
	var g := func(k: String) -> int: return int(_smoke_seen.get(k, 0))
	var same: bool = world != null and world.snapshot() == _smoke_expect
	var on: int = g.call("hit_perfect") + g.call("hit_good")
	var all_kinds: bool = world != null and EnemyKinds.KINDS.all(func(k: String) -> bool: return k == "dummy" or world.enemies.any(
		func(en: EnemyKinds.Enemy) -> bool: return en.kind == k and en.state == "down"))
	print("SMOKE beats=%d hits_perfect=%d hits_good=%d hits_miss=%d heavy=%d dodge=%d dodge_counter=%d hit_counter=%d enemy_count=%d count_fast=%d enemy_attack=%d attack_kinds=%s guard_break=%d hurt=%d down=%d fever_start=%d fever_end=%d fever_layer_switches=%d stage_fail=%d stage_end=%d sfx=%d draws=%d" % [
		g.call("beat"), g.call("hit_perfect"), g.call("hit_good"), g.call("hit_miss"), g.call("heavy_land"), g.call("dodge"),
		g.call("dodge_counter"), g.call("hit_counter"), g.call("enemy_count"), g.call("count_fast"), g.call("enemy_attack"),
		",".join(_attack_kinds.keys()), g.call("guard_break"), g.call("hurt"), g.call("down"), g.call("fever_start"), g.call("fever_end"),
		_fever_switches, g.call("stage_fail"), g.call("stage_end"), sfx.played if sfx != null else 0, _draws])
	print("SMOKE stage=%s attempts=%d grade=%s all_kinds_down=%s same_as_record=%s restart_song_ms=%s" % [stage_id, _attempt,
		_result.get("grade", "-"), all_kinds, same, _restart_ms])
	print("SMOKE song_ms=%d latency_ms=%.1f driver=%s offset=%d steps_max=%d capped_frames=%d" % [_max_ms,
		AudioServer.get_output_latency() * 1000.0, AudioServer.get_driver_name(), judge_offset, _steps_max, _capped])
	var ok: bool = finished and same and _attempt == 2 and g.call("stage_fail") == 1 and g.call("stage_end") == 1 \
		and g.call("hurt") >= B.PLAYER_HP and on >= 15 and g.call("dodge_counter") >= 1 and g.call("hit_counter") >= 1 \
		and g.call("count_fast") >= 3 and _attack_kinds.has("rusher") and _attack_kinds.has("twin") and g.call("guard_break") >= 1 \
		and g.call("fever_start") >= 1 and g.call("fever_end") >= 1 and _fever_switches >= 2 and all_kinds \
		and str(_result.get("grade", "")) in ["S", "A", "B"] and _draws > 0 and sfx.played > 0
	if ok:
		print("SMOKE_OK")
	if music != null and music.player != null:
		music.player.stop()
	get_tree().quit(0 if ok else 1)
