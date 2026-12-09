# 面の画面: 毎フレーム「入力を渡す → 曲の位置まで world を進める」(D-1・§9.5)、snapshot を描き events を演出と音に。判定・評価は core だけ。
# 一時停止(FR-17): 曲を止め、戻る時は止めた所の次の拍の頭の 4 拍前から曲を流して 4・3・2・1 を数える。曲が止めた所に戻るまで入力は捨て、core も進まない(tick は戻らない)。
# 曲の終わりで finished(評価)、体力 0 なら倒れて曲の最初から(FR-11)。曲の位置が進まなければ no_audio(§10)。bot_inputs があれば記録の入力を流す(smoke)。
extends Node2D

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const World := preload("res://core/world.gd")
const Beat := preload("res://core/beat.gd")
const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")
const Music := preload("res://audio/music.gd")
const Sfx := preload("res://audio/sfx.gd")
const Actor := preload("res://ui/actor.gd")
const Kit := preload("res://ui/kit.gd")
const Fx := preload("res://ui/fx.gd")

signal finished(result: Dictionary)
signal pause_requested
signal no_audio

const FLOOR_Y := 560.0
const RING := Vector2(64.0, 16.0)  # 拍の輪の一番大きい時の横・縦の半径(足元の楕円)
const ENEMY_H := 140.0
const BOSS_R := 84.0
const PRESS_ACTIONS := ["jump", "light", "heavy", "dodge"]

var stage_id := ""
var stage: Dictionary = {}
var sheet: Dictionary = {}
var offset := 0  # 判定のずれ(ms)。world.beat にも入れる(設定はすぐ効く)
var shake_scale := 1.0
var flash_on := true
var bot_inputs: Array = []  # 空でなければ、この記録の入力を曲の位置で流す(smoke)
var world: World
var snap: Dictionary = {}
var fx := Fx.new()
var sfx: Sfx
var music: Music
var view := Node2D.new()  # 床・敵・殴る人。揺れはこのノードの位置で出す
var top := Node2D.new()  # 字(揺らさない)
var actor: Actor
var mode := "play"  # play・paused・count_in・done
var attempt := 0  # 何回目の通しか(倒れてやり直すと 1 増える)
var seen := {}  # event の数(smoke と probe が読む)
var max_ms := -1000000  # 渡した曲の位置の最大
var steps_max := 0  # 1 フレームで回した step の最大
var capped := 0  # 上限(MAX_STEPS_PER_FRAME)まで回したフレームの数
var draws := 0
var count_n := 0  # 戻る時の数え(4・3・2・1)。数えていなければ 0
var _result := {}
var _end_at := -1
var _bot_pos := 0
var _pause_ms := 0
var _count_until := 0.0
var _last_advance_at := 0
var _blocked := {}  # 押したまま始まった動作(離すまで数えない。決定のボタンが面に漏れない)
var _boss_text_at := -100000
var _boss_text := ""
var _stagger_at := -100000


## 面を読み、曲の長さと合わせて検査する(§9.4・§10)。{stage, error}。error が空でなければ遊ばせない。
static func load_checked(id: String) -> Dictionary:
	var r := Chart.load_stage(id)
	if not r["errors"].is_empty():
		return {"stage": {}, "error": "\n".join(r["errors"])}
	var st: Dictionary = r["stage"]
	var path := Chart.path_of(id).get_base_dir().path_join(str(st["music"]["base"]))
	var s := load(path) as AudioStream if ResourceLoader.exists(path) else null
	if s == null:
		return {"stage": {}, "error": "music %s" % path}
	var errors := Chart.validate(st, s.get_length() * 1000.0)
	return {"stage": st if errors.is_empty() else {}, "error": "\n".join(errors)}


func _ready() -> void:
	sfx = Sfx.new()
	add_child(sfx)
	music = Music.new()
	add_child(music)
	add_child(view)
	add_child(top)
	view.draw.connect(_draw_view)
	top.draw.connect(_draw_top)
	if not sheet.is_empty():
		actor = Actor.new()
		view.add_child(actor)
		actor.setup(sheet, "idle")
	music.setup(Chart.path_of(stage_id).get_base_dir(), stage["music"])
	start()


## 面を最初から(曲も最初から。FR-11)。
func start() -> void:
	attempt += 1
	world = World.new(stage, 1, offset)
	fx = Fx.new()
	fx.shake_scale = shake_scale
	fx.flash_on = flash_on
	snap = world.snapshot()
	mode = "play"
	_end_at = -1
	_result = {}
	max_ms = -1000000
	_bot_pos = 0
	count_n = 0
	_last_advance_at = Time.get_ticks_msec()
	music.set_fever(false)
	music.play_from(0.0)
	block_held()


## 設定を効かせる(すぐ効く): 揺れ・白い光・判定のずれ(押した位置にだけ足す。INV-5)。
func apply(shake: float, flash: bool, offset_ms: int) -> void:
	shake_scale = shake
	flash_on = flash
	offset = offset_ms
	fx.shake_scale = shake
	fx.flash_on = flash
	if world != null:
		world.beat.judge_offset_ms = offset_ms


## いま押したままの動作は、離すまで押したと数えない(メニューの決定・一時停止を閉じた押しが面に漏れない)。
func block_held() -> void:
	_blocked = {}
	for a: String in PRESS_ACTIONS:
		if InputMap.has_action(a) and Input.is_action_pressed(a):
			_blocked[a] = true


func _pressed(a: String) -> bool:
	if _blocked.has(a):
		if not Input.is_action_pressed(a):
			_blocked.erase(a)
		return false
	return Input.is_action_just_pressed(a)


func _read_input(ms: int) -> Dictionary:
	var ax := Input.get_axis("move_left", "move_right")
	return {"move_x": 0 if absf(ax) < 0.5 else int(signf(ax)), "jump": _pressed("jump"), "light": _pressed("light"),
		"heavy": _pressed("heavy"), "dodge": _pressed("dodge"), "song_ms": ms}


## 一時停止(FR-17)。曲を止め、歩きを止める。遊んでいる時だけ(面が済んだ後は止めない)。止めたら真。
func pause() -> bool:
	if mode != "play" and mode != "count_in":
		return false
	if mode == "play":
		_pause_ms = max_ms
		world.push_input(Bot.idle_input(max_ms))
	music.player.stop()
	mode = "paused"
	count_n = 0
	return true


## 一時停止から戻る: 止めた所の次の拍の頭の 4 拍前から曲を流し、4・3・2・1 を数える(数えの間は入力を受けない)。
func resume() -> void:
	if mode != "paused":
		return
	var bpm := float(stage["bpm"])
	var off := int(stage["offset_ms"])
	var k := ceili(Beat.beat_pos(_pause_ms, bpm, off) - 1e-6)
	_count_until = Beat.beat_ms(k, bpm, off)
	music.play_from(maxf(Beat.beat_ms(k - 4, bpm, off), 0.0) / 1000.0)
	mode = "count_in"
	_last_advance_at = Time.get_ticks_msec()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	match mode:
		"play":
			_play_frame(now)
		"count_in":
			_count_frame()
		"done":
			if now >= _end_at:
				if world.state() == "ended":
					mode = "finished"
					finished.emit(world.result)
					return
				start()
	_update_actor()
	view.position = fx.offset(now)
	view.queue_redraw()
	top.queue_redraw()


func _play_frame(now: int) -> void:
	if Input.is_action_just_pressed("pause"):
		pause_requested.emit()
		return
	var ms: int
	if music.is_playing():
		ms = music.song_ms()
		if ms > max_ms:
			_last_advance_at = now
		elif now - _last_advance_at > B.NO_AUDIO_MS:  # 曲の位置が進まない(§10)
			_no_audio()
			return
	elif max_ms >= music.length_ms - B.SONG_END_SLACK_MS:
		ms = int(music.length_ms) + 100  # 曲が終わった。面の長さの先まで回す
	else:
		_no_audio()  # 曲の途中で止まった(出力が無い)
		return
	max_ms = maxi(max_ms, ms)
	if count_n > 0:  # 一時停止から戻った数えの字は、次の拍の頭まで出す
		count_n = clampi(ceili((_count_until - ms) / Beat.period_ms(float(stage["bpm"]))), 0, 4)
	if not bot_inputs.is_empty():
		# 記録の入力を、その tick まで曲が進んだら渡す(押した位置は記録のまま)
		var upto := world.tick_of(max_ms)
		while _bot_pos < bot_inputs.size() and world.tick_of(int(bot_inputs[_bot_pos]["song_ms"])) <= upto:
			world.push_input(bot_inputs[_bot_pos])
			_bot_pos += 1
	else:
		world.push_input(_read_input(ms))  # D-2: 押した位置は、届いたフレームの曲の位置
	_advance(ms, now)
	if world.state() != "playing":
		mode = "done"
		_end_at = now + B.STAGE_END_WAIT_MS


func _count_frame() -> void:
	if Input.is_action_just_pressed("pause"):
		pause_requested.emit()
		return
	count_step(music.song_ms() if music.is_playing() else _pause_ms)


## 数えの 1 フレーム(ms = 曲の位置)。core は止めた所までは進まない(tick は戻らない)。曲が止めた所を越えたら入力を返す
## (core が動き出すので、止めた直後に来る殴りも避けられる)。数えの字は次の拍の頭まで出したまま(_play_frame が消す)。
func count_step(ms: int) -> void:
	count_n = clampi(ceili((_count_until - ms) / Beat.period_ms(float(stage["bpm"]))), 0, 4)
	_advance(ms, Time.get_ticks_msec())
	if ms > _pause_ms:
		mode = "play"
		max_ms = maxi(max_ms, ms)
		_last_advance_at = Time.get_ticks_msec()
		block_held()


func _advance(ms: int, now: int) -> void:
	var n := world.advance_to(ms)
	steps_max = maxi(steps_max, n)
	capped += 1 if n == B.MAX_STEPS_PER_FRAME else 0
	for e: Dictionary in world.events():
		_on_event(e, now)
	snap = world.snapshot()


func _no_audio() -> void:
	mode = "no_audio"
	music.player.stop()
	no_audio.emit()


func _on_event(e: Dictionary, now: int) -> void:
	fx.on_event(e, now)
	var t: String = e["type"]
	_count(t if t != "judge" and t != "hit" else "%s_%s" % [t, e["timing"]])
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
			if int(e["half"]) % 2 == 1:  # 裏拍の数え = 縮んだ数え
				_count("count_fast")
		"enemy_attack":
			sfx.play("swing")
			for en: EnemyKinds.Enemy in world.enemies:
				if en.id == int(e["id"]):
					_count("attack_" + en.kind)
		"guard_break", "stagger":
			sfx.play("heavy")
			if t == "stagger":
				_stagger_at = now
		"hurt":
			sfx.play("hurt")
		"down":
			sfx.play("down")
		"boss_phase":
			_boss_text = S.BOSS_PHASE_NAMES[e["phase"]]
			_boss_text_at = now
		"fever_start", "fever_end":  # 曲の fever の層は小節の頭で切り替える(FR-9。event が小節の頭で出る)
			music.set_fever(t == "fever_start")
			_count("fever_layer_switch")
		"stage_end", "stage_fail":
			_result = e


func _count(key: String) -> void:
	seen[key] = int(seen.get(key, 0)) + 1


func _update_actor() -> void:
	if actor == null or snap.is_empty():
		return
	var p: Dictionary = snap["brawler"]
	actor.position = Vector2(p["pos"][0], FLOOR_Y - float(p["pos"][1]))
	var face: int = p["facing"]
	var ph: float = p["anim_beat_phase"]
	var anim: String = p["anim"]
	var frames: SpriteFrames = sheet["frames"]
	var has := func(a: String) -> bool: return frames.has_animation(a)
	match anim:
		"jump" when has.call("jump"):  # 宙に居る長さの進みで 1 回流す
			actor.show_frame("jump", floori(ph * frames.get_frame_count("jump")), face)
		"walk" when has.call("walk"):
			actor.show_frame("walk", _loop_frame("walk", ph), face)
		"light":
			actor.show_frame("light", floori(ph / float(sheet["beats"]["light"]) * frames.get_frame_count("light")), face)
		"heavy_wind" when has.call("heavy"):  # 強い殴りの前半(溜め)を、当たる拍までの進みで
			actor.show_frame("heavy", floori(ph * frames.get_frame_count("heavy") / 2.0), face)
		"heavy" when has.call("heavy"):  # 後半(当たった後)を 1 拍で
			var half := int(frames.get_frame_count("heavy") / 2.0)
			actor.show_frame("heavy", half + floori(ph * half), face)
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
	draws += 1
	view.draw_rect(Rect2(-40, FLOOR_Y, 1360, 200), Kit.C_BG_FLOOR)
	view.draw_line(Vector2(-40, FLOOR_Y), Vector2(1320, FLOOR_Y), Kit.C_FLOOR_LINE, 2.0)
	if world == null or snap.is_empty():
		return
	var now := Time.get_ticks_msec()
	_draw_ring()
	var lit := fx.flash_ids(now)
	for e: Dictionary in snap["enemies"]:
		if EnemyKinds.is_boss(e["kind"]):
			_draw_boss(e, now, int(e["id"]) in lit)
		else:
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


## 消え具合(倒れた敵)。{a, squash}。消え切ったら空。
func _fade(e: Dictionary, now: int) -> Dictionary:
	if e["state"] != "down":
		return {"a": 1.0, "squash": 1.0}
	var t := fx.down_t(int(e["id"]), now)
	if t < 0.0 or t >= 1.0:
		return {}
	return {"a": 1.0 - t, "squash": 1.0 - 0.5 * t}


## 数え 3・2・1(FR-8・D-5)。拍ごと(縮んだ数えは半拍ごと)に変わる。
func _draw_count(e: Dictionary, at: Vector2) -> void:
	if e["count"] == null:
		return
	view.draw_circle(at, 26.0, Kit.C_LINE)
	view.draw_arc(at, 26.0, 0, TAU, 32, Kit.C_COUNT, 3.0)
	view.draw_string(Kit.font(), at + Vector2(-26, 13), str(e["count"]), HORIZONTAL_ALIGNMENT_CENTER, 52, 36, Kit.C_COUNT)


## 形だけの敵(絵は Phase 5)。種類ごとに色と持ち物を変える。頭の上に数え(FR-8)。
func _draw_enemy(e: Dictionary, now: int, lit: bool) -> void:
	var fd := _fade(e, now)
	if fd.is_empty():
		return
	var a: float = fd["a"]
	var squash: float = fd["squash"]
	var x: float = e["pos"][0]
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
		if kind == "rusher" and e["state"] == "rush":  # 突進の筋(床を払う。跳んで越える)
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
			view.draw_string(Kit.font(), c + Vector2(-12, -r - 24), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, Kit.C_ATTACK)
	if lit:  # 白く光る 1 コマ(光を切ったら fx が空を返す)
		view.draw_circle(base + Vector2(0, -ENEMY_H * 0.5), 56.0, Color(1, 1, 1, 0.85))
	_draw_count(e, base + Vector2(0, -ENEMY_H - 46))


## ボス(形だけ。絵は Phase 5): 大きな丸い体に大きな拳 2 つ。色はボスごと(石拳・鉄盾・大太鼓・拍王は冠)。拳の型は前へ突き出し、地鳴らしは両拳を床に落として床に波、
## 構えの型は前に盾、突進は後ろに筋、太鼓の型は横の太鼓を拍で叩く。
func _draw_boss(e: Dictionary, now: int, lit: bool) -> void:
	var fd := _fade(e, now)
	if fd.is_empty():
		return
	var a: float = fd["a"]
	var f: int = e["facing"]
	var base := Vector2(float(e["pos"][0]), FLOOR_Y)
	var c := base + Vector2(0, -BOSS_R * 1.1 * float(fd["squash"]))
	var st: String = e["state"]
	var cols: Array = Kit.C_BOSSES[e["kind"]]
	var swinging: bool = (st == "attack" or st == "slam") and e["count"] == null
	var ph := float(snap["beat"]["phase"])
	if st == "slam" and e["count"] == null:  # 床を払う波(床ぜんぶ)
		for i in 3:
			var dx := (120.0 + 420.0 * ph) + 70.0 * i
			for s in [-1, 1]:
				view.draw_arc(base + Vector2(s * dx, 0), 30.0, PI, TAU, 12, Color(Kit.C_ATTACK, (1.0 - ph) * a), 5.0)
	if st == "rush":  # 突進の筋(床を払う。跳んで越える)
		for i in 3:
			view.draw_line(c + Vector2(-f * (BOSS_R + 20 + 30 * i), -30 + 30 * i), c + Vector2(-f * (BOSS_R + 120 + 30 * i), -30 + 30 * i),
				Color(Kit.C_TEXT, 0.6 * a), 6.0)
	if st == "drum":  # 太鼓の型: 横に大きな太鼓、拍で撥を振り下ろす
		var drum := base + Vector2(f * (BOSS_R + 60), -60)
		view.draw_rect(Rect2(drum - Vector2(48, 44), Vector2(96, 88)), Color(Kit.C_LINE, a))
		view.draw_rect(Rect2(drum - Vector2(44, 40), Vector2(88, 80)), Color(Kit.C_DRUM, a))
		view.draw_line(c + Vector2(f * BOSS_R * 0.6, 0), drum + Vector2(0, -44 - 60 * ph), Color(Kit.C_LINE, a), 8.0)
	view.draw_circle(c, BOSS_R + 4.0, Color(Kit.C_LINE, a))
	view.draw_circle(c, BOSS_R, Color(cols[0], a))
	view.draw_rect(Rect2(c + Vector2(-BOSS_R * 0.6, BOSS_R * 0.75), Vector2(BOSS_R * 0.4, BOSS_R * 0.4)), Color(Kit.C_LINE, a))
	view.draw_rect(Rect2(c + Vector2(BOSS_R * 0.2, BOSS_R * 0.75), Vector2(BOSS_R * 0.4, BOSS_R * 0.4)), Color(Kit.C_LINE, a))
	var eye := c + Vector2(f * BOSS_R * 0.45, -BOSS_R * 0.3)
	view.draw_rect(Rect2(eye - Vector2(14, 5), Vector2(28, 10)), Color(Kit.C_COUNT, a))
	for side in [-1, 1]:  # 拳(奥と手前)
		var rest := c + Vector2(f * BOSS_R * 0.7 + side * 18.0, BOSS_R * 0.35)
		var fist := rest
		if swinging and st == "attack" and side == 1:
			fist = c + Vector2(f * (BOSS_R + B.BOSS_FIST_REACH * 0.6), BOSS_R * 0.1)
		elif swinging and st == "slam":
			fist = base + Vector2(f * BOSS_R * 0.6 + side * 34.0, -26.0)
		elif e["attack"] == "slam" and e["count"] != null:  # 地鳴らしの数えの間は拳を振り上げる
			fist = c + Vector2(side * 50.0, -BOSS_R * 1.1)
		view.draw_circle(fist, 34.0, Color(Kit.C_LINE, a))
		view.draw_circle(fist, 30.0, Color(cols[1], a))
	if e["guard"]:  # 構えの型: 前に大きな盾(崩れたら消える)
		var at := c + Vector2(f * (BOSS_R + 24), -BOSS_R * 0.8)
		view.draw_rect(Rect2(at - Vector2(16, 2), Vector2(32, BOSS_R * 1.9 + 4)), Color(Kit.C_LINE, a))
		view.draw_rect(Rect2(at - Vector2(13, 0), Vector2(26, BOSS_R * 1.9)), Color(Kit.C_SHIELD, a))
	if e["kind"] == "boss_4":  # 拍王の冠
		var top_c := c + Vector2(0, -BOSS_R)
		view.draw_colored_polygon(PackedVector2Array([top_c + Vector2(-40, 6), top_c + Vector2(-30, -30), top_c + Vector2(-12, -6),
			top_c + Vector2(0, -38), top_c + Vector2(12, -6), top_c + Vector2(30, -30), top_c + Vector2(40, 6)]), Color(cols[1], a))
	if now - _stagger_at < B.JUDGE_TEXT_MS:
		view.draw_string(Kit.font(), c + Vector2(-80, -BOSS_R - 70), S.STAGGER, HORIZONTAL_ALIGNMENT_CENTER, 160, 30, Kit.C_COUNT)
	if lit:
		view.draw_circle(c, BOSS_R * 0.9, Color(1, 1, 1, 0.85))
	_draw_count(e, c + Vector2(0, -BOSS_R - 40))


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
		view.draw_string(Kit.font(), c + Vector2(-60, -60 - 20 * t), S.GUARDED, HORIZONTAL_ALIGNMENT_CENTER, 120, 22, g)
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


func _outlined(text: String, at: Vector2, align: HorizontalAlignment, width: float, size: int, outline: int, col: Color) -> void:
	top.draw_string_outline(Kit.font(), at, text, align, width, size, outline, Color(Kit.C_LINE, col.a))
	top.draw_string(Kit.font(), at, text, align, width, size, col)


func _draw_top() -> void:
	var font := Kit.font()
	if snap.is_empty():
		return
	var now := Time.get_ticks_msec()
	var bar := clampi(int(snap["beat"]["bar"]), 1, int(stage["bars"]))
	top.draw_string(font, Vector2(40, 44), S.HUD_STAGE % [stage_id, S.STAGE_NAMES.get(stage_id, ""), bar, int(stage["bars"])],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Kit.C_TEXT)
	# 体力(FR-10)
	top.draw_string(font, Vector2(40, 82), S.HUD_HP, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Kit.C_DIM)
	for i in B.PLAYER_HP:
		var at := Vector2(100 + 30 * i, 76)
		top.draw_circle(at, 11.0, Kit.C_LINE)
		top.draw_circle(at, 9.0, Kit.C_HP if i < int(snap["brawler"]["hp"]) else Kit.C_BG_FLOOR)
	if offset != 0:
		top.draw_string(font, Vector2(40, 112), S.HUD_OFFSET % offset, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Kit.C_DIM)
	# 乗り続けた数(大きく出すのはここ 1 か所)
	var n: int = snap["streak"]
	var size := int(56 * fx.bump(now))
	top.draw_string(font, Vector2(0, 70), S.HUD_STREAK_LABEL, HORIZONTAL_ALIGNMENT_CENTER, 1280, 20, Kit.C_DIM)
	_outlined(S.HUD_STREAK % n, Vector2(0, 70 + size), HORIZONTAL_ALIGNMENT_CENTER, 1280, size, 8, Kit.C_TEXT if n > 0 else Kit.C_DIM)
	# フィーバー(FR-9)
	if snap["fever"]["active"]:
		var pulse := 1.0 - float(snap["beat"]["phase"])
		_outlined(S.FEVER, Vector2(880, 52), HORIZONTAL_ALIGNMENT_RIGHT, 360, 40, 8, Color(Kit.C_FEVER, 0.6 + 0.4 * pulse))
		top.draw_string(font, Vector2(880, 82), S.FEVER_LEFT % int(snap["fever"]["bars_left"]), HORIZONTAL_ALIGNMENT_RIGHT, 360, 18, Kit.C_DIM)
	_draw_boss_hud(now)
	var head := Vector2(float(snap["brawler"]["pos"][0]) - 100 + view.position.x, FLOOR_Y - 190 - float(snap["brawler"]["pos"][1]))
	# 見切り避けの次の技(FR-4)
	if snap["brawler"]["counter"]:
		_outlined(S.COUNTER_READY % int(B.COUNTER_MUL), head + Vector2(0, 52), HORIZONTAL_ALIGNMENT_CENTER, 200, 18, 5, Kit.C_COUNT)
	var ct := fx.counter_t(now)
	if ct >= 0.0:
		_outlined(S.COUNTER, head + Vector2(0, -40 - 20 * ct), HORIZONTAL_ALIGNMENT_CENTER, 200, 34, 6, Color(Kit.C_COUNT, 1.0 - ct * ct))
	# 押した時の判定の字(殴る人の頭の上)
	var jt := fx.judge_t(now)
	if jt >= 0.0:
		var tc: Color = Kit.C_TIMING[fx.judge_text["timing"]]
		tc.a = 1.0 - jt * jt
		_outlined(S.JUDGE[fx.judge_text["timing"]], head + Vector2(0, -24 * jt), HORIZONTAL_ALIGNMENT_CENTER, 200, 30, 6, tc)
	if count_n > 0:  # 一時停止から戻る数え(FR-17)
		_outlined(S.COUNT_IN % count_n, Vector2(0, 360), HORIZONTAL_ALIGNMENT_CENTER, 1280, 120, 12, Kit.C_COUNT)
	if not _result.is_empty():
		var failed: bool = _result["type"] == "stage_fail"
		_outlined(S.FAILED if failed else S.STAGE_END, Vector2(0, 300), HORIZONTAL_ALIGNMENT_CENTER, 1280, 64, 10, Kit.C_ATTACK if failed else Kit.C_COUNT)
		if failed:
			top.draw_string(font, Vector2(0, 360), S.FAILED_RESTART, HORIZONTAL_ALIGNMENT_CENTER, 1280, 22, Kit.C_DIM)
	var keys := ["move_left", "move_right", "jump", "light", "heavy", "dodge", "pause"].map(func(a: String) -> String: return Kit.key_name(a))
	top.draw_string(font, Vector2(0, 700), S.CONTROLS % keys, HORIZONTAL_ALIGNMENT_CENTER, 1280, 16, Kit.C_DIM)


## ボスの体力の帯と名前・型。型が替わった時は大きく出す。
func _draw_boss_hud(now: int) -> void:
	for e: Dictionary in snap["enemies"]:
		if not EnemyKinds.is_boss(e["kind"]) or e["state"] == "down":
			continue
		var w := 520.0
		var r := clampf(float(e["hp"]) / float(B.ENEMY_HP[e["kind"]]), 0.0, 1.0)
		var at := Vector2(380, 640)
		top.draw_rect(Rect2(at - Vector2(3, 3), Vector2(w + 6, 22)), Kit.C_LINE)
		top.draw_rect(Rect2(at, Vector2(w * r, 16)), Kit.C_ATTACK)
		var phase: String = snap["boss_phase"]
		top.draw_string(Kit.font(), at + Vector2(0, -8), S.BOSS_HUD % [S.BOSS_NAMES[e["kind"]], S.BOSS_PHASE_NAMES.get(phase, "")],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Kit.C_TEXT)
	var t := float(now - _boss_text_at) / B.BOSS_TEXT_MS
	if t >= 0.0 and t < 1.0:
		_outlined(_boss_text, Vector2(0, 250), HORIZONTAL_ALIGNMENT_CENTER, 1280, 56, 10, Color(Kit.C_WARN, 1.0 - t * t))
