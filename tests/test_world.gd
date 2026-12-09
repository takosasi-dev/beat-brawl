# core の芯のテスト(tick の単位): 拍の判定(AC-5・AC-6)・乗り続けた数・判定のずれ(INV-5)・曲の位置の tick(INV-2・§10)・
# ヒットストップの間も拍が進む・弱い殴りの 3 回目・強い殴りは次の拍・避けるの無敵・敵の数え(INV-4・AC-7)・記録の再生(INV-1・AC-4)。
# 曲の位置は作り物(入力の song_ms と advance_to に渡す値)で進める。音は鳴らさない。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")
const World := preload("res://core/world.gd")
const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")


static func stage_of(waves: Array, bars: int = 8, bpm: float = 120.0, offset: int = 0) -> Dictionary:
	return {"version": 1, "id": "t", "bpm": bpm, "bars": bars, "offset_ms": offset,
		"music": {"base": "base.wav", "fever": "fever.wav"}, "waves": waves}


static func press(action: String, ms: int, move_x: int = 0) -> Dictionary:
	var i := Bot.idle_input(ms)
	i["move_x"] = move_x
	if action != "":
		i[action] = true
	return i


## 入力を全部先に渡し(届いた位置の tick で効く)、until_ms まで回す。events を返す。
static func run(w: World, inputs: Array, until_ms: int) -> Array:
	for i: Dictionary in inputs:
		w.push_input(i)
	var evs: Array = []
	while w.advance_to(until_ms) > 0:
		evs.append_array(w.events())
	evs.append_array(w.events())
	return evs


static func of_type(evs: Array, t: String) -> Array:
	return evs.filter(func(e: Dictionary) -> bool: return e["type"] == t)


func test_ac5_judge_windows() -> bool:
	# 120 BPM・初期値: 拍との差 40 ms がぴったり、41 ms が良、100 ms が良、101 ms が外れ(早い側も同じ)
	var want := {540: "perfect", 541: "good", 600: "good", 601: "miss", 460: "perfect", 459: "good", 400: "good", 399: "miss"}
	for ms: int in want:
		var b := Beat.new(120, 0)
		eq(b.judge(ms)["timing"], want[ms], "%d ms" % ms)
	return true


func test_ac6_same_beat_twice_is_miss() -> bool:
	var b := Beat.new(120, 0)
	eq(b.judge(505)["timing"], "perfect", "1 回目")
	var second := b.judge(520)
	eq(second["timing"], "miss", "同じ拍の 2 回目は外れ(§9.6)")
	ok(second["broke"], "2 回目で乗り続けた数が切れる")
	eq(b.judge(1010)["timing"], "perfect", "次の拍はまた付く")
	return true


func test_streak_counts_and_breaks() -> bool:
	var b := Beat.new(120, 0)
	for k in 5:
		b.judge(500 * k + 10)
	eq(b.streak, 5, "良以上で 1 ずつ増える(FR-6)")
	var j := b.judge(2750)
	eq([j["timing"], b.streak, j["broke"]], ["miss", 0, true], "外れで 0")
	eq(b.judge(3500 + 200)["broke"], false, "0 の時の外れは切れたと言わない")
	return true


func test_inv5_judge_offset_only_moves_presses() -> bool:
	var st := stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 1100}]}])
	var a := World.new(st, 1, 0)
	var c := World.new(st, 1, 60)
	var ea := run(a, [press("light", 940)], 6000)
	var ec := run(c, [press("light", 940)], 6000)
	eq(of_type(ea, "judge")[0]["timing"], "good", "ずれ 0 で 60 ms 早い押しは良")
	eq(of_type(ec, "judge")[0]["timing"], "perfect", "ずれ +60 なら同じ押しがぴったり")
	var keep := func(e: Dictionary) -> bool: return e["type"] in ["beat", "enemy_count", "enemy_attack", "wave"]
	eq(ea.filter(keep), ec.filter(keep), "拍と敵の動きは判定のずれで変わらない")
	eq(a.snapshot()["enemies"], c.snapshot()["enemies"], "敵の位置も同じ")
	return true


func test_beat_ticks_agree() -> bool:
	for bpm: float in [60.0, 90.0, 120.0, 128.0, 135.0, 174.0]:
		for k in 200:
			var t := Beat.tick_of_beat(k, bpm)
			eq(Beat.beat_of_tick(t, bpm), k, "%s BPM の拍 %d の頭" % [bpm, k])
			if t > 0:
				eq(Beat.beat_of_tick(t - 1, bpm), k - 1, "%s BPM の拍 %d の 1 つ前" % [bpm, k])
	eq(Beat.tick_of_beat(3, 120), 180, "120 BPM は 60 tick ごと")
	return true


func test_inv2_never_past_song_tick_and_carry_over() -> bool:
	var w := World.new(stage_of([]), 1)
	eq(w.advance_to(-50), 0, "曲の頭より前は回さない")
	eq(w.advance_to(100), 13, "100 ms = tick 0〜12")
	eq(w.tick, 12, "tick")
	eq(w.advance_to(90), 0, "曲の位置が戻っても戻らない・進まない")
	var n := w.advance_to(1000)
	eq(n, B.MAX_STEPS_PER_FRAME, "1 回は上限まで(§10)")
	ok(w.tick < Beat.tick_at(1000, 0, 0), "残りは次へ")
	while w.advance_to(1000) > 0:
		pass
	eq(w.tick, 120, "次の呼び出しで追いつく。曲の位置の tick より先へは行かない(INV-2)")
	return true


func test_hitstop_does_not_stop_beats() -> bool:
	var w := World.new(stage_of([{"bar": 1, "enemies": [{"kind": "dummy", "x": 480}]}]), 1)
	var evs := run(w, [press("light", 1000), press("light", 1500), press("light", 2000)], 3100)
	var hits := of_type(evs, "hit")
	eq(hits.size(), 3, "3 回当たる")
	eq(hits[0]["timing"], "perfect", "拍の頭")
	var beats := of_type(evs, "beat").map(func(e: Dictionary) -> int: return e["index"])
	eq(beats, [0, 1, 2, 3, 4, 5, 6], "ヒットストップがあっても拍は抜けない")
	eq(w.tick, Beat.tick_at(3100, 0, 0), "曲の位置に追いついている")
	return true


func test_light_combo_third_knocks() -> bool:
	var w := World.new(stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}]), 1)
	run(w, [press("light", 500)], 520)
	eq(w.enemies[0].state, "count", "近いので数え始めた")
	w.enemies[0].hp = 100.0  # 3 回目までに倒れないように
	var evs := run(w, [press("light", 1000), press("light", 1500)], 1520)
	evs = of_type(evs, "hit")
	eq(evs.map(func(e: Dictionary) -> float: return e["damage"]), [1.5, 3.0], "2・3 回目の重さ(ぴったり 1.5 倍)")
	eq(w.enemies[0].state, "knock", "3 回目で吹き飛ぶ(FR-2)")
	eq(w.enemies[0].count, 0, "吹き飛ぶと数えは取り消し")
	eq(w.brawler.combo, 3, "3 回目")
	run(w, [press("light", 3000)], 3020)
	eq(w.brawler.combo, 1, "間が空けば 1 回目から")
	return true


func test_offbeat_is_weaker_but_still_hits() -> bool:
	var w := World.new(stage_of([{"bar": 1, "enemies": [{"kind": "dummy", "x": 480}]}]), 1)
	var evs := run(w, [press("light", 750)], 800)
	var h := of_type(evs, "hit")
	eq(h.size(), 1, "外れても技は出る(D-3)")
	eq([h[0]["timing"], h[0]["damage"]], ["miss", 0.5], "外れは弱い(OFFBEAT_MUL)")
	eq(w.hitstop_left, 0, "外れはヒットストップ 0")
	return true


func test_heavy_lands_next_beat_and_wide_on_beat() -> bool:
	var two := [{"bar": 1, "enemies": [{"kind": "dummy", "x": 520}, {"kind": "dummy", "x": 260}]}]
	var w := World.new(stage_of(two), 1)
	var evs := run(w, [press("heavy", 1010)], 1490)
	eq(of_type(evs, "hit").size(), 0, "押した拍ではまだ当たらない")
	eq(w.brawler.act, "heavy_wind", "溜めている")
	evs = run(w, [], 1600)
	var land := of_type(evs, "heavy_land")
	eq(land.size(), 1, "当たった")
	var hits := of_type(evs, "hit")
	eq(hits.map(func(e: Dictionary) -> int: return e["target"]), [0, 1], "拍に乗れば後ろの敵も巻き込む(FR-3)")
	eq(hits[0]["damage"], B.HEAVY_DAMAGE * 1.5, "ぴったりの強い殴り")
	# 拍を外すと前の 1 体だけ
	var m := World.new(stage_of(two), 1)
	evs = run(m, [press("heavy", 1250)], 2100)
	hits = of_type(evs, "hit")
	eq(hits.map(func(e: Dictionary) -> int: return e["target"]), [0], "外れは前の 1 体")
	return true


func test_heavy_lands_on_beat_tick() -> bool:
	var w := World.new(stage_of([{"bar": 1, "enemies": [{"kind": "dummy", "x": 500}]}]), 1)
	w.push_input(press("heavy", 980))  # 拍 2(1000 ms)の少し前 → 当たるのは拍 3(1500 ms = tick 180)
	var land_tick := -1
	for ms in range(0, 1700, 4):  # 1 回に 1 tick 以下
		w.advance_to(ms)
		for e: Dictionary in w.events():
			if e["type"] == "heavy_land":
				land_tick = w.tick
	eq(land_tick, Beat.tick_of_beat(3, 120), "押した拍の次の拍の頭(FR-3)")
	return true


func test_dodge_invuln_against_punch() -> bool:
	# 殴る敵がすぐ前に居る。数え 3・2・1 の後の拍で殴る
	var st := stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}])
	var hit := World.new(st, 1)
	var evs := run(hit, [], 2400)
	var att := of_type(evs, "enemy_attack")
	eq(att.size(), 1, "1 回殴る")
	var p: int = att[0]["beat"]
	eq(of_type(evs, "hurt").size(), 1, "避けなければ当たる")
	var dodge := World.new(st, 1)
	evs = run(dodge, [press("dodge", int(Beat.beat_ms(p, 120, 0)) - 20)], 2400)
	eq(of_type(evs, "hurt").size(), 0, "殴る拍で避ければ当たらない(FR-4)")
	var d := of_type(evs, "dodge")
	eq([d[0]["timing"], d[0]["counter"]], ["perfect", true], "避けるの判定。殴る拍の避けるは見切り避け(D-5)")
	ok(dodge.brawler.x < B.PLAYER_START_X - B.DODGE_DIST + 1.0, "後ろへ下がった: %s" % dodge.brawler.x)
	return true


func test_dodge_timing_against_punch() -> bool:
	# 殴る拍 p の頭から ENEMY_HIT_MS(120 ms = 14 tick)が窓。当たりは窓の終わりで決める(決定 2026-12-05):
	# 窓の間に一度でも避けて(無敵で)いれば当たらない。+116 ms は窓の最後の tick(13)で避けられ、+117 ms は窓の後なので当たる
	var st := stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}])
	var p: int = of_type(run(World.new(st, 1), [], 2400), "enemy_attack")[0]["beat"]
	var want := {-90: 0, -20: 0, 0: 0, 8: 0, 9: 0, 20: 0, 100: 0, 116: 0, 117: 1}
	for d: int in want:
		var w := World.new(st, 1)
		var evs := run(w, [press("dodge", int(Beat.beat_ms(p, 120, 0)) + d)], 2400)
		eq(of_type(evs, "hurt").size(), want[d], "殴る拍 %+d ms の避ける" % d)
	return true


func test_dodge_early_edge_at_wall() -> bool:
	# 壁際(下がれない)で、無敵の長さだけで窓に届くかを見る。無敵 24 tick: −191 ms(tick −23)は窓の最初の tick まで無敵、−192 ms(tick −24)は届かない
	var st := stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 400}]}])
	var want := {-191: 0, -192: 1}
	var p: int = of_type(run(World.new(st, 1), [], 2400), "enemy_attack")[0]["beat"]
	for d: int in want:
		var w := World.new(st, 1)
		run(w, [], 10)  # 拍 0 で数えを始めた後に、人を壁際へ、敵をその右へ置く
		w.brawler.x = B.STAGE_MIN_X
		w.enemies[0].x = B.STAGE_MIN_X + 60.0
		w.enemies[0].facing = -1
		var evs := run(w, [press("dodge", int(Beat.beat_ms(p, 120, 0)) + d)], 2400)
		eq(of_type(evs, "hurt").size(), want[d], "壁際で殴る拍 %+d ms の避ける" % d)
	return true


func test_knock_mid_window_keeps_phase1_result() -> bool:
	# 窓の途中で吹き飛ばしても、それまで届く所に居たなら当たる(Phase 1 は窓の最初の tick で当たっていた)。窓の前に吹き飛ばせば当たらない
	var st := stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}])
	var p: int = of_type(run(World.new(st, 1), [], 2400), "enemy_attack")[0]["beat"]
	var pm := int(Beat.beat_ms(p, 120, 0))
	var want := {42: 1, -20: 0}  # 3 回目の弱い殴りを押す位置(殴る拍から)
	for d: int in want:
		var w := World.new(st, 1)
		run(w, [], 10)
		w.enemies[0].hp = 100.0
		var evs := run(w, [press("light", pm - 1000), press("light", pm - 500), press("light", pm + d)], 2400)
		ok(of_type(evs, "hit").size() == 3, "3 回当たった(%+d)" % d)
		eq(of_type(evs, "hurt").size(), want[d], "殴る拍 %+d ms で吹き飛ばした時の被弾" % d)
	return true


func test_dummy_does_not_slide() -> bool:
	var w := World.new(stage_of([{"bar": 1, "enemies": [{"kind": "dummy", "x": 480}]}]), 1)
	run(w, [press("light", 500), press("light", 1000), press("light", 1500), press("heavy", 2000)], 3200)
	eq(w.enemies[0].x, 480.0, "木の人形は 3 回目・強い殴りでも動かない(§9.8)")
	return true


func test_inv4_counts_before_attack() -> bool:
	var w := World.new(stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 900}]}]), 1)
	var evs := run(w, [], 7900)
	eq(check_counts(evs), [], "数え")
	ok(of_type(evs, "enemy_attack").size() >= 2, "何度か殴った")
	return true


## 面に縮んだ数え(半拍ずつの 3・2・1)が出ないか: drummer が居らず、ボスの速い拳・太鼓の型も無い。真なら check_counts は 1 拍ずつだけを通す。
static func strict_counts(st: Dictionary) -> bool:
	var drum: bool = st["waves"].any(func(w: Dictionary) -> bool: return w["enemies"].any(
		func(en: Dictionary) -> bool: return en["kind"] == "drummer"))
	var fast: bool = st.get("boss_phases", []).any(func(p: Dictionary) -> bool: return p["phase"] in ["fast", "drum"])
	return not (drum or fast)


## 敵の殴り(enemy_attack の半拍 a)の前に、同じ敵の数え 3・2・1 が半拍 a−3s・a−2s・a−s に出ているか(s は刻み)。外れた物の説明を返す。
## 殴りは拍の頭(a が偶数)。strict なら s は普段の刻み(1 拍)だけ、そうでなければ縮めた刻みも通す。
static func check_counts(evs: Array, strict: bool = true) -> Array:
	var bad: Array = []
	var counts := {}  # id → [[半拍, n], ...]
	var steps := [B.COUNT_HALVES] if strict else [B.COUNT_HALVES, B.COUNT_HALVES_DRUM]
	for e: Dictionary in evs:
		if e["type"] == "enemy_count":
			if not counts.has(e["id"]):
				counts[e["id"]] = []
			counts[e["id"]].append([e["half"], e["n"]])
		elif e["type"] == "enemy_attack":
			var c: Array = counts.get(e["id"], [])
			var a: int = e["half"]
			var s: int = a - int(c[-1][0]) if not c.is_empty() else 0
			if a % 2 != 0 or a != 2 * int(e["beat"]) or not s in steps or c.slice(-3) != [[a - 3 * s, 3], [a - 2 * s, 2], [a - s, 1]]:
				bad.append("敵 %d の半拍 %d の殴りの前: %s" % [e["id"], a, c.slice(-3)])
	return bad


func test_down_and_wave() -> bool:
	var w := World.new(stage_of([{"bar": 2, "enemies": [{"kind": "dummy", "x": 480}]}]), 1)
	var evs := run(w, [], 2100)
	eq(of_type(evs, "wave"), [{"type": "wave", "bar": 2}], "小節 2 の頭で出る")
	eq(w.enemies.size(), 1, "1 体")
	w.enemies[0].hp = 1.0
	evs = run(w, [press("light", 2500)], 2600)
	eq(of_type(evs, "down").size(), 1, "倒れた")
	eq(w.snapshot()["enemies"][0]["state"], "down", "snapshot も倒れた")
	return true


func test_stage_ends_with_song() -> bool:
	var w := World.new(stage_of([], 2), 1)
	var evs := run(w, [], 5000)
	eq(w.state(), "ended", "曲の終わりで面が終わる(D-9)")
	var end := of_type(evs, "stage_end")
	eq(end.size(), 1, "面の終わりは 1 回")
	eq([end[0]["grade"], end[0]["judged"]], ["B", 0], "押さずに立っていたので B(§9.10)")
	eq(w.tick, Beat.tick_of_beat(8, 120), "終わりの tick")
	return true


func test_snapshot_shape() -> bool:
	var w := World.new(stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 500}]}]), 1)
	run(w, [], 600)
	var s := w.snapshot()
	for k: String in ["brawler", "beat", "streak", "fever", "enemies", "tick"]:
		ok(s.has(k), "snapshot に %s(§9.3)" % k)
	for k: String in ["pos", "vel", "facing", "anim", "anim_beat_phase", "hp", "invuln"]:
		ok(s["brawler"].has(k), "brawler に %s" % k)
	for k: String in ["id", "kind", "pos", "hp", "count"]:
		ok(s["enemies"][0].has(k), "enemies に %s" % k)
	eq(s["enemies"][0]["count"], 2, "数え 3 の次の拍で 2")
	eq([s["beat"]["index"], s["beat"]["bar"]], [1, 1], "拍と小節")
	return true


func test_ac4_inv1_record_replays_same() -> bool:
	var st: Dictionary = Chart.load_stage("1-1")["stage"]
	var rec := Bot.record(st)
	var a := Bot.replay(st, rec["inputs"])
	var b := Bot.replay(st, rec["inputs"])
	eq(a["snapshot"], b["snapshot"], "同じ記録を 2 回流すと最後の snapshot が同じ(AC-4)")
	eq(a["snapshot"], rec["snapshot"], "記録を取った時とも同じ")
	eq(a["events"], rec["events"], "events も同じ")
	var c := Bot.replay(st, rec["inputs"], 1, 0, 7)
	eq(c["snapshot"], rec["snapshot"], "入力を 7 フレームずつまとめて回しても同じ(入力は届いた位置の tick で効く)")
	return true


func test_bot_plays_first_stage_through() -> bool:
	var st: Dictionary = Chart.load_stage("1-1")["stage"]
	var rec := Bot.record(st)
	var evs: Array = rec["events"]
	eq(rec["snapshot"]["state"], "ended", "曲の終わりまで遊べた")
	var hits := of_type(evs, "hit")
	var on := hits.filter(func(e: Dictionary) -> bool: return e["timing"] != "miss")
	ok(on.size() >= 15, "拍に乗った当たり %d" % on.size())
	ok(of_type(evs, "heavy_land").size() >= 3, "強い殴り")
	ok(of_type(evs, "dodge").size() >= 1, "避けた")
	eq(of_type(evs, "down").size(), rec["snapshot"]["enemies"].size(), "人形と殴る敵と盾を全部倒した")
	eq(of_type(evs, "hurt").size(), 0, "bot は全部避ける")
	eq(check_counts(evs), [], "殴りの前に毎回 3・2・1(AC-7)")
	var streaks := of_type(evs, "streak").map(func(e: Dictionary) -> int: return e["n"])
	ok(streaks.max() >= 16, "乗り続けた数 %s" % streaks.max())
	return true


func test_ac7_all_stages_counts() -> bool:
	for id: String in Chart.list_ids():
		var st: Dictionary = Chart.load_stage(id)["stage"]
		var rec := Bot.record(st)
		var strict := strict_counts(st)  # drummer・ボスの速い拳の面は、縮んだ数え(半拍ずつの 3・2・1)も通す
		eq(check_counts(rec["events"], strict), [], "%s の数え(AC-7)" % id)
		# 避けない時も(敵がより多く殴る。体力 0 で倒れた所まで)
		var idle: Array = rec["inputs"].map(func(i: Dictionary) -> Dictionary: return Bot.idle_input(i["song_ms"]))
		eq(check_counts(Bot.replay(st, idle)["events"], strict), [], "%s の数え(殴らない時)" % id)
	return true
