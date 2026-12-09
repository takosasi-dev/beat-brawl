# 自動で遊ぶ bot と入力の記録(テストと --smoke が使う。遊びの決まりは持たない。仕様書 §2 の tests/bot の役目、exe の smoke でも使うので core に置く)。
# snapshot と曲の位置だけを見る: 近くの敵へ歩き、拍の頭の直後に弱い殴り(4 拍目ごとと構えた guard には強い殴り)、次の拍に殴る敵が届くなら少し前に避ける(地鳴らしは跳ぶ)。
# record() は作り物の曲の位置(16・17・17 ms のフレーム)で 1 面を通し、[入力, ...](各入力に song_ms)を返す。
extends RefCounted

const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")
const World := preload("res://core/world.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")

const FRAMES_MS := [16, 17, 17]  # 60 fps 相当
const START_MS := -100  # 曲の頭より少し前から

var bpm: float
var offset_ms: int
var heavy_every := 4  # この拍ごとに強い殴り(0 なら使わない)
var _last_beat := -1000000  # 最後に押した拍


func _init(stage: Dictionary) -> void:
	bpm = float(stage["bpm"])
	offset_ms = int(stage["offset_ms"])


static func idle_input(song_ms: int) -> Dictionary:
	return {"move_x": 0, "jump": false, "light": false, "heavy": false, "dodge": false, "song_ms": song_ms}


func decide(snap: Dictionary, song_ms: int) -> Dictionary:
	var inp := idle_input(song_ms)
	var me: Dictionary = snap["brawler"]
	var me_x: float = me["pos"][0]
	var next_beat: int = int(snap["beat"]["index"]) + 1
	# 次の拍で殴る敵が届く所に居れば、その拍の少し前で避ける(ボスの地鳴らしは跳ぶ)
	for e: Dictionary in snap["enemies"]:
		if int(e["attack_half"]) == 2 * next_beat and _threat(e, me_x):
			var slam: bool = e["attack"] == "slam"
			var early: int = B.BOT_JUMP_EARLY_MS if slam else B.BOT_EARLY_MS
			if next_beat > _last_beat and song_ms >= Beat.beat_ms(next_beat, bpm, offset_ms) - early:
				inp["jump" if slam else "dodge"] = true
				_last_beat = next_beat
			return inp
	var target: Variant = null
	var best := INF
	for e: Dictionary in snap["enemies"]:
		if e["state"] != "down" and absf(float(e["pos"][0]) - me_x) < best:
			best = absf(float(e["pos"][0]) - me_x)
			target = e
	if target == null:
		return inp
	var dx: float = float(target["pos"][0]) - me_x
	var dir := 1 if dx >= 0.0 else -1
	if absf(dx) > B.LIGHT_REACH * 0.8 or int(me["facing"]) != dir:
		inp["move_x"] = dir
		return inp
	var k := floori(Beat.beat_pos(song_ms, bpm, offset_ms))
	if k > _last_beat and k >= 0 and song_ms - Beat.beat_ms(k, bpm, offset_ms) < B.PERFECT_MS:  # 拍の頭の直後だけ押す
		_last_beat = k
		if bool(target["guard"]) or (heavy_every > 0 and k % heavy_every == heavy_every - 1):
			inp["heavy"] = true
		else:
			inp["light"] = true
	return inp


static func _threat(e: Dictionary, me_x: float) -> bool:
	var dx := (me_x - float(e["pos"][0])) * int(e["facing"])
	if e["attack"] == "slam":
		return true
	if e["attack"] == "rush":  # 突進(rusher・ボスの突進の型)は前の列ぜんぶ
		return dx >= -B.LIGHT_BACK - 10.0
	return absf(dx) <= (B.BOSS_FIST_REACH if EnemyKinds.is_boss(e["kind"]) else B.PUNCHER_REACH) + 10.0


## 1 面を作り物の曲の位置で通す。{inputs, events, snapshot}(snapshot は終わった時の物)。
static func record(stage: Dictionary, seed_value: int = 1, judge_offset_ms: int = 0) -> Dictionary:
	var w := World.new(stage, seed_value, judge_offset_ms)
	var bot := new(stage)
	var inputs: Array = []
	var evs: Array = []
	var ms := START_MS
	var i := 0
	var snap := w.snapshot()
	while w.state() == "playing":
		var inp := bot.decide(snap, ms)
		inputs.append(inp)
		w.push_input(inp)
		w.advance_to(ms)
		evs.append_array(w.events())
		snap = w.snapshot()
		ms += int(FRAMES_MS[i % FRAMES_MS.size()])
		i += 1
	return {"inputs": inputs, "events": evs, "snapshot": snap}


## 記録を流し直す。chunk = 何フレームぶんの入力を貯めてから advance_to するか(1 = フレームごと)。{events, snapshot}
static func replay(stage: Dictionary, inputs: Array, seed_value: int = 1, judge_offset_ms: int = 0, chunk: int = 1) -> Dictionary:
	var w := World.new(stage, seed_value, judge_offset_ms)
	var evs: Array = []
	var last_ms := START_MS
	for i in inputs.size():
		w.push_input(inputs[i])
		last_ms = int(inputs[i]["song_ms"])
		if (i + 1) % chunk == 0:
			while w.advance_to(last_ms) > 0:
				evs.append_array(w.events())
	var guard := 0
	while w.state() == "playing" and guard < 100000:  # 曲の終わりまで
		last_ms += 17
		w.advance_to(last_ms)
		evs.append_array(w.events())
		guard += 1
	return {"events": evs, "snapshot": w.snapshot()}
