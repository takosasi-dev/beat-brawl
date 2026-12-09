# 1 面の全状態(§9.2): 殴る人・敵・拍の判定・乗り続けた数・フィーバー・被弾と体力・評価・ヒットストップ。ui は毎フレーム push_input → advance_to(曲の位置) を呼ぶ。
# 時計は曲の位置(D-1): tick は曲の位置から求め、その tick より先へ進まない(INV-2)。1 回に回す step は MAX_STEPS_PER_FRAME まで(残りは次へ。§10)。
# 入力は届いた曲の位置の tick で効かせる(フレームの切れ方で結果が変わらない)。同じ面・同じ入力の列なら snapshot は毎回同じ(INV-1)。
extends RefCounted

const B := preload("res://core/balance.gd")
const Rng := preload("res://core/rng.gd")
const Beat := preload("res://core/beat.gd")
const Brawler := preload("res://core/brawler.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")
const Chart := preload("res://core/chart.gd")
const Fever := preload("res://core/fever.gd")
const Grade := preload("res://core/grade.gd")

const PRESSES := ["light", "heavy", "dodge"]

var stage: Dictionary
var bpm: float
var song_offset_ms: int
var beat: Beat  # 判定と乗り続けた数
var rng: Rng  # まだ使わない(敵は拍で決まった動きだけ)。種は INV-1 の口として持つ
var tick := -1  # 最後に回した tick(0 = 最初の拍)
var end_tick := 0  # 曲の終わり(bars × 4 拍目の頭)
var hitstop_left := 0
var brawler := Brawler.new()
var enemies: Array = []  # EnemyKinds.Enemy、id の順
var hurt_count := 0
var fever := Fever.new()
var judged := 0  # 判定した押しの数(評価の割合の分母)
var perfect_count := 0
var good_count := 0
var result := {}  # 面の終わり・倒れた時の評価(stage_end・stage_fail と同じ中身)
var _safe_until_bar := 0  # この小節までは被弾で体力が減らない(面の json の safe_until_bar。§1)
var _target := -1  # 曲の位置から求めた tick(戻らない)
var _ticks_per_beat := 0.0
var _chain_ticks := 0
var _hit_ticks := 0
var _waves := {}
var boss_phase := ""  # ボスのいまの型(面の json の boss_phases。曲の区切りの小節の頭で替わる)
var _boss_phases := {}  # 小節 → 型
var _next_id := 0
var _pending: Array = []  # 届いた入力(届いた tick の順)
var _state := "playing"
var _events: Array = []


func _init(stage_doc: Dictionary, seed_value: int, judge_offset_ms: int = 0) -> void:
	stage = stage_doc
	bpm = float(stage["bpm"])
	song_offset_ms = int(stage["offset_ms"])
	beat = Beat.new(bpm, song_offset_ms, judge_offset_ms)
	rng = Rng.new(seed_value)
	end_tick = Beat.tick_of_beat(int(stage["bars"]) * 4, bpm)
	_ticks_per_beat = 60.0 * B.TICK_HZ / bpm
	_chain_ticks = int(B.LIGHT_CHAIN_BEATS * _ticks_per_beat)
	_hit_ticks = int(B.ENEMY_HIT_MS * B.TICK_HZ / 1000.0)
	_waves = Chart.waves_by_beat(stage)
	_safe_until_bar = int(stage.get("safe_until_bar", 0))
	for p: Dictionary in stage.get("boss_phases", []):
		_boss_phases[int(p["bar"])] = str(p["phase"])


func state() -> String:
	return _state


func events() -> Array:
	var out := _events
	_events = []
	return out


## 入力 {move_x, jump, light, heavy, dodge, song_ms}(§9.1)。jump・light・heavy・dodge は「このフレームで押した」。move_x は次の入力まで続く。
## 跳ぶは技でないので判定しない(乗り続けた数に関わらない)。
func push_input(input: Dictionary) -> void:
	var e := input.duplicate()
	e["tick"] = tick_of(int(input["song_ms"]))
	_pending.append(e)


## 曲の位置(ms)の tick(戻らないようにはしない。入力が効く tick)。
func tick_of(song_ms: int) -> int:
	return floori(float(song_ms - song_offset_ms) * B.TICK_HZ / 1000.0)


## 曲の位置(ms)の tick まで回す。1 回に MAX_STEPS_PER_FRAME まで。回した数を返す。
func advance_to(song_ms: int) -> int:
	_target = Beat.tick_at(song_ms, song_offset_ms, _target)
	var n := 0
	while tick < _target and n < B.MAX_STEPS_PER_FRAME and _state == "playing":
		step()
		n += 1
	return n


func step() -> void:
	tick += 1
	var h := Beat.beat_of_tick(tick, bpm * 2.0)  # 半拍(偶数が拍の頭)
	if tick == Beat.tick_of_beat(h, bpm * 2.0):
		if h % 2 == 0:
			_on_beat(floori(h / 2.0))
		for e: EnemyKinds.Enemy in enemies:
			EnemyKinds.on_half(e, h, _events)
	if tick >= end_tick:
		_state = "ended"
		_finish("stage_end", true)
		return
	if hitstop_left > 0:  # 人と敵の動きを止める。入力は貯めたまま(共通 §4)。拍と敵の数え・殴りは曲の時計で進む
		_enemy_hits()
		hitstop_left -= 1
		return
	_take_inputs()  # 同じ tick に届いた避けるは、敵の当たりより先に効く(殴る拍ちょうどの避けるは当たらない)
	if brawler.act == "heavy_wind" and tick >= brawler.heavy_land_tick:
		_land_heavy()  # 敵の殴る拍の頭に当たる強い殴りは、先に当てた方が勝ち(吹き飛ばして殴りを消す。決定 2026-12-05)
	_enemy_hits()
	brawler.move(tick, _ticks_per_beat)
	for e: EnemyKinds.Enemy in enemies:
		EnemyKinds.move(e)


func _on_beat(b: int) -> void:
	var bar := floori(b / 4.0) + 1
	_events.append({"type": "beat", "index": b, "bar": bar})
	if b % 4 == 0:
		fever.on_bar(bar, _events)  # 入る・終わるは小節の頭(FR-9)
		if _boss_phases.has(bar):
			boss_phase = _boss_phases[bar]
			_events.append({"type": "boss_phase", "phase": boss_phase, "bar": bar})
	if _waves.has(b):
		_events.append({"type": "wave", "bar": bar})
		for en: Dictionary in _waves[b]:
			var made := EnemyKinds.spawn(_next_id, str(en["kind"]), float(en["x"]), b)
			enemies.append_array(made)
			_next_id += made.size()
	for e: EnemyKinds.Enemy in enemies:  # 型を先に替える(太鼓の型が終わった拍に始める数えは縮めない)
		if EnemyKinds.is_boss(e.kind) and e.phase != boss_phase:
			EnemyKinds.set_phase(e, boss_phase, b)
	# drummer か、太鼓の型のボスが叩いている
	var fast := enemies.any(func(e: EnemyKinds.Enemy) -> bool: return e.state == "drum" and (not EnemyKinds.is_boss(e.kind) or e.phase == "drum"))
	for e: EnemyKinds.Enemy in enemies:
		EnemyKinds.on_beat(e, b, brawler.x, fast, enemies)


## 敵の殴りの当たり(§9.7): 殴る拍の頭から ENEMY_HIT_MS の間が窓。当たりは窓の終わりの tick で決める(決定 2026-12-05):
## 窓の間に無敵でなく届く所に居た tick があり、かつ窓の間に一度も無敵でなければ 1 回当たる(一度でも避けていれば当たらない)。
## 避けるは効いた tick(ヒットストップで待たされたら、待った後)から数える。
func _enemy_hits() -> void:
	for e: EnemyKinds.Enemy in enemies:
		if e.attack_beat < 0 or e.attack_done or e.state == "down" or e.state == "knock":
			continue
		var start := Beat.tick_of_beat(e.attack_beat, bpm)
		if tick < start or tick >= start + _hit_ticks:
			continue
		if brawler.invuln(tick):
			e.hit_dodged = true
		elif EnemyKinds.reaches(e, brawler.x) and not (EnemyKinds.sweeps_floor(e) and brawler.height() >= B.JUMP_CLEAR):
			e.hit_seen = true  # 床を払う殴りは、跳んで高い所に居れば届かない
		if tick == start + _hit_ticks - 1:
			_resolve_attack(e)


## 殴りの当たりを決める(窓の終わり。窓の途中で吹き飛ばした・倒した時は、その時まで見た分で決める)。
func _resolve_attack(e: EnemyKinds.Enemy) -> void:
	if e.attack_beat < 0 or e.attack_done or tick < Beat.tick_of_beat(e.attack_beat, bpm):
		return
	e.attack_done = true
	if not e.hit_seen or e.hit_dodged:
		return
	if brawler.invuln(tick):  # 同じ tick に 2 体目が当てても、減るのは 1 回(被弾の無敵がもう効いている)
		return
	hurt_count += 1
	var bar := floori(Beat.beat_of_tick(tick, bpm) / 4.0) + 1
	var safe := bar <= _safe_until_bar
	brawler.hurt(tick, not safe)
	_events.append({"type": "hurt", "hp": brawler.hp, "by": e.id, "safe": safe})  # FR-10
	_break_streak()
	if brawler.hp <= 0 and _state == "playing":  # FR-11: 面の最初から(やり直しは ui)
		_state = "failed"
		_finish("stage_fail", false)


func _break_streak() -> void:
	fever.on_break()
	if beat.break_streak():
		_events.append({"type": "streak_break"})


## 面の終わり(曲の終わり)と倒れた時の評価(§9.10)。
func _finish(type: String, standing: bool) -> void:
	# 倒し残し(C)に木の人形は数えない(殴らない教える用。§9.8。Phase 3 の担当の判断、依頼者に確かめる)
	var all_down := enemies.all(func(e: EnemyKinds.Enemy) -> bool: return e.state == "down" or e.kind == "dummy")
	result = {"type": type, "grade": Grade.of(perfect_count, good_count, judged, hurt_count, all_down, standing),
		"perfect_rate": Grade.rate(perfect_count, judged), "good_rate": Grade.rate(perfect_count + good_count, judged),
		"hurts": hurt_count, "all_down": all_down, "judged": judged}
	_events.append(result.duplicate())


func _take_inputs() -> void:
	while not _pending.is_empty() and int(_pending[0]["tick"]) <= tick:
		var inp: Dictionary = _pending.pop_front()
		brawler.move_x = clampi(int(inp.get("move_x", 0)), -1, 1)
		if bool(inp.get("jump", false)) and brawler.can_start("jump", tick):
			brawler.start_jump(roundi(B.JUMP_BEATS * _ticks_per_beat))
			_events.append({"type": "jump"})
		for p: String in PRESSES:
			if bool(inp.get(p, false)) and brawler.can_start(p, tick):
				_press(p, int(inp["song_ms"]))


func _judge(action: String, song_ms: int) -> Dictionary:
	var j := beat.judge(song_ms)
	_events.append({"type": "judge", "action": action, "timing": j["timing"], "diff_ms": j["diff_ms"], "beat": j["index"]})
	judged += 1
	if j["timing"] != "miss":
		perfect_count += 1 if j["timing"] == "perfect" else 0
		good_count += 1 if j["timing"] == "good" else 0
		_events.append({"type": "streak", "n": j["streak"]})
		fever.on_streak()
	else:
		fever.on_break()
		if j["broke"]:
			_events.append({"type": "streak_break"})
	return j


func _press(action: String, song_ms: int) -> void:
	var j := _judge(action, song_ms)
	var timing: String = j["timing"]
	match action:
		"light":
			var counter := brawler.take_counter()
			var n := brawler.start_light(tick, _chain_ticks)
			var target := _front_target(B.LIGHT_REACH)
			if target != null:
				_hit(target, timing, float(B.LIGHT_DAMAGE[n - 1]), "light", n == 3, counter)
		"heavy":
			# 押した拍の次の拍の頭で当たる(FR-3)。押した拍 = 判定で一番近かった拍
			var counter := brawler.take_counter()
			brawler.start_heavy(tick, Beat.tick_of_beat(int(j["index"]) + 1, bpm), timing)
			brawler.heavy_counter = counter
		"dodge":
			# 見切り避け(D-5・FR-4): 拍に乗った避けるで、その拍が届く所の敵の殴る拍(数えの 0)なら、次の技が COUNTER_MUL 倍
			var counter := false
			if timing != "miss":
				for e: EnemyKinds.Enemy in enemies:
					if e.attack_half == 2 * int(j["index"]) and EnemyKinds.reaches(e, brawler.x):
						counter = true
			brawler.start_dodge(tick)
			brawler.counter_ready = brawler.counter_ready or counter
			_events.append({"type": "dodge", "timing": timing, "counter": counter})


func _land_heavy() -> void:
	var timing := brawler.heavy_timing
	brawler.land_heavy(tick)
	_events.append({"type": "heavy_land", "timing": timing})
	if timing == "miss":
		var t := _front_target(B.HEAVY_REACH)
		if t != null:
			_hit(t, timing, B.HEAVY_DAMAGE, "heavy", true, brawler.heavy_counter)
		return
	for e: EnemyKinds.Enemy in enemies:  # 拍に乗っていれば周りの敵を全部(FR-3)
		if e.state != "down" and absf(e.x - brawler.x) <= B.HEAVY_WIDE:
			_hit(e, timing, B.HEAVY_DAMAGE, "heavy", true, brawler.heavy_counter)


## 前に届く、倒れていない敵のうち一番近い 1 体。無ければ null。
func _front_target(reach: float) -> EnemyKinds.Enemy:
	var best: EnemyKinds.Enemy = null
	var best_d := INF
	for e: EnemyKinds.Enemy in enemies:
		if e.state == "down":
			continue
		var dx := (e.x - brawler.x) * brawler.facing
		if dx >= -B.LIGHT_BACK and dx <= reach and absf(dx) < best_d:
			best = e
			best_d = absf(dx)
	return best


## 当てる。強さ = 技の重さ × 判定(外れ 0.5・良 1・ぴったり 1.5)× フィーバー × 見切り避けの次の技。
func _hit(e: EnemyKinds.Enemy, timing: String, base: float, by: String, knock: bool, counter: bool = false) -> void:
	var dmg: float = base * float(B.TIMING_MUL[timing]) * (B.FEVER_MUL if fever.active else 1.0) * (B.COUNTER_MUL if counter else 1.0)
	var guarded := false
	if e.guard_up:  # guard と構えの型のボス: 前からの弱い殴りは効かない。強い殴りで構えが崩れる(§9.8)
		if by == "heavy":
			e.guard_up = false
			e.broken_until = Beat.beat_of_tick(tick, bpm) + B.GUARD_BREAK_BEATS
			knock = knock and EnemyKinds.is_boss(e.kind)  # guard は崩すだけで吹き飛ばさない(続けて殴れる)。ボスは殴る拍の頭なら殴りを消す
			_events.append({"type": "guard_break", "id": e.id})
		elif (brawler.x - e.x) * e.facing >= 0.0:
			guarded = true
			dmg = 0.0
			knock = false
	e.hp = maxf(0.0, e.hp - dmg)
	_events.append({"type": "hit", "target": e.id, "timing": timing, "damage": dmg, "by": by, "guarded": guarded, "counter": counter,
		"fever": fever.active})
	var stop: int = B.HITSTOP_TICKS[timing] + (B.HITSTOP_HEAVY_ADD if by == "heavy" and timing != "miss" else 0)
	hitstop_left = maxi(hitstop_left, stop)
	if e.hp <= 0.0 or (knock and e.kind != "dummy"):
		var at_head := e.attack_beat >= 0 and not e.attack_done and tick == Beat.tick_of_beat(e.attack_beat, bpm)
		_resolve_attack(e)  # 窓の途中で倒す・吹き飛ばすと、殴りはその時まで見た分で決まる(Phase 1 と同じ結果)
		if at_head and EnemyKinds.is_boss(e.kind) and e.hp > 0.0:  # ボスは吹き飛ばないので、殴る拍の頭に先に当てたら殴りを消すだけ
			EnemyKinds.stagger(e)
			_events.append({"type": "stagger", "id": e.id})
	if e.hp <= 0.0:
		e.state = "down"
		e.count = 0
		e.attack_half = -1
		e.attack_beat = -1
		_events.append({"type": "down", "id": e.id})
	elif knock:
		EnemyKinds.knock(e, 1 if e.x >= brawler.x else -1)


static func _xy(x: float) -> Array:
	return [x, 0.0]


## 描くための状態(§9.3)。位置は [x, 0](床の高さは ui が決める)。
func snapshot() -> Dictionary:
	var t := maxi(tick, 0)
	var pos := Beat.beat_pos_of_tick(t, bpm)
	var list: Array = []
	for e: EnemyKinds.Enemy in enemies:
		list.append({"id": e.id, "kind": e.kind, "pos": _xy(e.x), "hp": e.hp, "count": EnemyKinds.count_of(e), "state": e.state,
			"facing": e.facing, "attack_half": e.attack_half, "guard": e.guard_up, "lead": e.lead,
			"attack": e.attack_kind if e.attack_half >= 0 else ""})
	return {
		"tick": tick,
		"state": _state,
		"hitstop_left": hitstop_left,
		"brawler": {"pos": [brawler.x, brawler.height()], "vel": [brawler.vx, 0.0], "facing": brawler.facing,
			"anim": "jump" if brawler.airborne() and brawler.act != "hurt" else brawler.act,
			"anim_beat_phase": _anim_phase(pos), "hp": brawler.hp, "invuln": brawler.invuln(tick), "combo": brawler.combo,
			"counter": brawler.counter_ready},
		"beat": {"index": floori(pos), "phase": pos - floori(pos), "bar": floori(pos / 4.0) + 1},
		"streak": beat.streak,
		"fever": {"active": fever.active, "bars_left": fever.bars_left},
		"hurts": hurt_count,
		"boss_phase": boss_phase,
		"result": result,
		"enemies": list,
	}


## 絵の進み(D-8)。idle・walk は曲の拍の位置、heavy_wind は溜めの 0〜1、ほかは始めてからの拍の数。
func _anim_phase(pos: float) -> float:
	var a := brawler.act
	if brawler.airborne():
		return float(brawler.air_t) / brawler.air_ticks
	if a == "idle" or a == "walk":
		return pos
	if a == "heavy_wind":
		var span := maxi(brawler.heavy_land_tick - brawler.act_tick, 1)
		return clampf(float(tick - brawler.act_tick) / span, 0.0, 1.0)
	return float(tick - brawler.act_tick) / _ticks_per_beat
