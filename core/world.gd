# 1 面の全状態(§9.2): 殴る人・敵・拍の判定・乗り続けた数・ヒットストップ。ui は毎フレーム push_input → advance_to(曲の位置) を呼ぶ。
# 時計は曲の位置(D-1): tick は曲の位置から求め、その tick より先へ進まない(INV-2)。1 回に回す step は MAX_STEPS_PER_FRAME まで(残りは次へ。§10)。
# 入力は届いた曲の位置の tick で効かせる(フレームの切れ方で結果が変わらない)。同じ面・同じ入力の列なら snapshot は毎回同じ(INV-1)。
extends RefCounted

const B := preload("res://core/balance.gd")
const Rng := preload("res://core/rng.gd")
const Beat := preload("res://core/beat.gd")
const Brawler := preload("res://core/brawler.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")
const Chart := preload("res://core/chart.gd")

const PRESSES := ["light", "heavy", "dodge"]

var stage: Dictionary
var bpm: float
var song_offset_ms: int
var beat: Beat  # 判定と乗り続けた数
var rng: Rng  # Phase 1 では使わない。種は INV-1 の口として持つ
var tick := -1  # 最後に回した tick(0 = 最初の拍)
var end_tick := 0  # 曲の終わり(bars × 4 拍目の頭)
var hitstop_left := 0
var brawler := Brawler.new()
var enemies: Array = []  # EnemyKinds.Enemy、id の順
var hurt_count := 0
var _target := -1  # 曲の位置から求めた tick(戻らない)
var _ticks_per_beat := 0.0
var _chain_ticks := 0
var _hit_ticks := 0
var _waves := {}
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


func state() -> String:
	return _state


func events() -> Array:
	var out := _events
	_events = []
	return out


## 入力 {move_x, light, heavy, dodge, song_ms}(§9.1)。light・heavy・dodge は「このフレームで押した」。move_x は次の入力まで続く。
## jump は Phase 1 では使わない。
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
	var b := Beat.beat_of_tick(tick, bpm)
	if tick == Beat.tick_of_beat(b, bpm):
		_on_beat(b)
	if tick >= end_tick:
		_state = "ended"
		_events.append({"type": "stage_end", "grade": null})  # 評価は Phase 2
		return
	if hitstop_left > 0:  # 人と敵の動きを止める。入力は貯めたまま(共通 §4)。拍と敵の数え・殴りは曲の時計で進む
		_enemy_hits()
		hitstop_left -= 1
		return
	_take_inputs()  # 同じ tick に届いた避けるは、敵の当たりより先に効く(殴る拍ちょうどの避けるは当たらない)
	_enemy_hits()
	if brawler.act == "heavy_wind" and tick >= brawler.heavy_land_tick:
		_land_heavy()
	brawler.move(tick, _ticks_per_beat)
	for e: EnemyKinds.Enemy in enemies:
		EnemyKinds.move(e)


func _on_beat(b: int) -> void:
	var bar := floori(b / 4.0) + 1
	_events.append({"type": "beat", "index": b, "bar": bar})
	if _waves.has(b):
		_events.append({"type": "wave", "bar": bar})
		for en: Dictionary in _waves[b]:
			enemies.append(EnemyKinds.make(_next_id, str(en["kind"]), float(en["x"])))
			_next_id += 1
	for e: EnemyKinds.Enemy in enemies:
		EnemyKinds.on_beat(e, b, brawler.x, _events)


## 敵の殴りの当たり(§9.7): 殴る拍の頭から ENEMY_HIT_MS の間、前に届く所に居て無敵でなければ 1 回当たる。
func _enemy_hits() -> void:
	for e: EnemyKinds.Enemy in enemies:
		if e.attack_beat < 0 or e.attack_done or e.state == "down" or e.state == "knock":
			continue
		var start := Beat.tick_of_beat(e.attack_beat, bpm)
		if tick < start or tick >= start + _hit_ticks:
			continue
		var dx := (brawler.x - e.x) * e.facing
		if dx < -B.LIGHT_BACK or dx > B.PUNCHER_REACH or brawler.invuln(tick):
			continue
		e.attack_done = true
		hurt_count += 1
		_events.append({"type": "hurt", "hp": brawler.hp, "by": e.id})  # 体力は Phase 1 では減らない(Phase 2)
		if beat.break_streak():
			_events.append({"type": "streak_break"})


func _take_inputs() -> void:
	while not _pending.is_empty() and int(_pending[0]["tick"]) <= tick:
		var inp: Dictionary = _pending.pop_front()
		brawler.move_x = clampi(int(inp.get("move_x", 0)), -1, 1)
		for p: String in PRESSES:
			if bool(inp.get(p, false)) and brawler.can_start(p, tick):
				_press(p, int(inp["song_ms"]))


func _judge(action: String, song_ms: int) -> Dictionary:
	var j := beat.judge(song_ms)
	_events.append({"type": "judge", "action": action, "timing": j["timing"], "diff_ms": j["diff_ms"], "beat": j["index"]})
	if j["timing"] != "miss":
		_events.append({"type": "streak", "n": j["streak"]})
	elif j["broke"]:
		_events.append({"type": "streak_break"})
	return j


func _press(action: String, song_ms: int) -> void:
	var j := _judge(action, song_ms)
	var timing: String = j["timing"]
	match action:
		"light":
			var n := brawler.start_light(tick, _chain_ticks)
			var target := _front_target(B.LIGHT_REACH)
			if target != null:
				_hit(target, timing, float(B.LIGHT_DAMAGE[n - 1]), "light", n == 3)
		"heavy":
			# 押した拍の次の拍の頭で当たる(FR-3)。押した拍 = 判定で一番近かった拍
			brawler.start_heavy(tick, Beat.tick_of_beat(int(j["index"]) + 1, bpm), timing)
		"dodge":
			brawler.start_dodge(tick)
			_events.append({"type": "dodge", "timing": timing, "counter": false})  # 見切り避けは Phase 2


func _land_heavy() -> void:
	var timing := brawler.heavy_timing
	brawler.land_heavy(tick)
	_events.append({"type": "heavy_land", "timing": timing})
	if timing == "miss":
		var t := _front_target(B.HEAVY_REACH)
		if t != null:
			_hit(t, timing, B.HEAVY_DAMAGE, "heavy", true)
		return
	for e: EnemyKinds.Enemy in enemies:  # 拍に乗っていれば周りの敵を全部(FR-3)
		if e.state != "down" and absf(e.x - brawler.x) <= B.HEAVY_WIDE:
			_hit(e, timing, B.HEAVY_DAMAGE, "heavy", true)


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


func _hit(e: EnemyKinds.Enemy, timing: String, base: float, by: String, knock: bool) -> void:
	var dmg: float = base * float(B.TIMING_MUL[timing])
	e.hp = maxf(0.0, e.hp - dmg)
	_events.append({"type": "hit", "target": e.id, "timing": timing, "damage": dmg, "by": by})
	var stop: int = B.HITSTOP_TICKS[timing] + (B.HITSTOP_HEAVY_ADD if by == "heavy" and timing != "miss" else 0)
	hitstop_left = maxi(hitstop_left, stop)
	if e.hp <= 0.0:
		e.state = "down"
		e.count = 0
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
			"facing": e.facing})
	return {
		"tick": tick,
		"state": _state,
		"hitstop_left": hitstop_left,
		"brawler": {"pos": _xy(brawler.x), "vel": [brawler.vx, 0.0], "facing": brawler.facing, "anim": brawler.act,
			"anim_beat_phase": _anim_phase(pos), "hp": brawler.hp, "invuln": brawler.invuln(tick), "combo": brawler.combo},
		"beat": {"index": floori(pos), "phase": pos - floori(pos), "bar": floori(pos / 4.0) + 1},
		"streak": beat.streak,
		"fever": {"active": false, "bars_left": 0},  # フィーバーは Phase 2
		"enemies": list,
	}


## 絵の進み(D-8)。idle・walk は曲の拍の位置、heavy_wind は溜めの 0〜1、ほかは始めてからの拍の数。
func _anim_phase(pos: float) -> float:
	var a := brawler.act
	if a == "idle" or a == "walk":
		return pos
	if a == "heavy_wind":
		var span := maxi(brawler.heavy_land_tick - brawler.act_tick, 1)
		return clampf(float(tick - brawler.act_tick) / span, 0.0, 1.0)
	return float(tick - brawler.act_tick) / _ticks_per_beat
