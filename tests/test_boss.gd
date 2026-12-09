# ボスのテスト(tick の単位、Phase 3・4 の案): 型は boss_phases の小節の頭で替わる・拳は近づいて 3・2・1 の後に殴る(避けられる)・
# 地鳴らしは床ぜんぶで跳ぶか避ける・速い拳は半拍の数え・構えは前の弱い殴りを受けず強い殴りで崩れる・突進は端まで横切り跳ぶか避ける・
# 太鼓は殴らずほかの敵の数えを縮める・吹き飛ばない・殴る拍の頭に先に当てた強い殴りで殴りが消える・ボス 4 体の全部の型で予兆の最短を守る。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")
const World := preload("res://core/world.gd")
const TW := preload("res://tests/test_world.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")


static func boss_stage(phases: Array, x: float = 480.0, bars: int = 8, kind: String = "boss_1") -> Dictionary:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": kind, "x": x}]}], bars)
	st["boss_phases"] = phases
	return st


static func attack_beats(evs: Array) -> Array:
	return TW.of_type(evs, "enemy_attack").map(func(e: Dictionary) -> int: return e["beat"])


func test_phase_switches_on_bar_heads() -> bool:
	var w := World.new(boss_stage([{"bar": 1, "phase": "fist"}, {"bar": 3, "phase": "slam"}], 1100.0), 1)
	var evs := TW.run(w, [], 5000)
	eq(TW.of_type(evs, "boss_phase").map(func(e: Dictionary) -> Array: return [e["bar"], e["phase"]]), [[1, "fist"], [3, "slam"]], "型の切り替え")
	eq(w.enemies[0].phase, "slam", "ボスの型")
	eq(w.snapshot()["boss_phase"], "slam", "snapshot の型")
	return true


func test_fist_counts_hits_and_can_be_dodged() -> bool:
	var st := boss_stage([{"bar": 1, "phase": "fist"}])
	var evs := TW.run(World.new(st, 1), [], 2400)
	var p: int = attack_beats(evs)[0]
	eq(TW.check_counts(evs), [], "拳の前に 3・2・1(1 拍ずつ)")
	eq(TW.of_type(evs, "hurt").size(), 1, "避けなければ当たる")
	var boss := EnemyKinds.make(0, "boss_1", 400.0 + B.BOSS_FIST_REACH - 10.0, 0)
	var punch := EnemyKinds.make(1, "puncher", 400.0 + B.BOSS_FIST_REACH - 10.0, 0)
	ok(EnemyKinds.reaches(boss, 400.0) and not EnemyKinds.reaches(punch, 400.0), "拳は普通の敵より遠くまで届く")
	var d := World.new(st, 1)
	evs = TW.run(d, [TW.press("dodge", int(Beat.beat_ms(p, 120, 0)) - 20)], 2400)
	eq(TW.of_type(evs, "hurt").size(), 0, "殴る拍で避ければ当たらない")
	ok(TW.of_type(evs, "dodge")[0]["counter"], "見切り避けになる")
	return true


func test_slam_hits_whole_floor_unless_jump_or_dodge() -> bool:
	var st := boss_stage([{"bar": 1, "phase": "slam"}], 1150.0)
	var evs := TW.run(World.new(st, 1), [], 2400)
	var p: int = attack_beats(evs)[0]
	eq(p, B.BOSS_SLAM_EVERY_BEATS - 1, "型に入った拍に数えを始め、3 拍後に地鳴らし")
	eq(TW.of_type(evs, "hurt").size(), 1, "遠くに居ても当たる(床ぜんぶ)")
	var pm := int(Beat.beat_ms(p, 120, 0))
	eq(TW.of_type(TW.run(World.new(st, 1), [TW.press("jump", pm - 150)], 2400), "hurt").size(), 0, "跳べば当たらない")
	eq(TW.of_type(TW.run(World.new(st, 1), [TW.press("dodge", pm)], 2400), "hurt").size(), 0, "避けても当たらない")
	ok(attack_beats(TW.run(World.new(st, 1), [], 4400)).size() >= 2, "%d 拍ごとに繰り返す" % B.BOSS_SLAM_EVERY_BEATS)
	return true


func test_fast_fist_counts_by_half_beats() -> bool:
	var st := boss_stage([{"bar": 1, "phase": "fast"}])
	var w := World.new(st, 1)
	w.brawler.hp = 100
	var evs := TW.run(w, [], 6000)
	ok(TW.of_type(evs, "enemy_count").any(func(c: Dictionary) -> bool: return int(c["half"]) % 2 == 1), "裏拍に数えが出る")
	eq(TW.check_counts(evs, false), [], "半拍ずつでも 3・2・1(INV-4)")
	return true


func test_boss_not_knocked_and_heavy_on_attack_head_staggers() -> bool:
	var st := boss_stage([{"bar": 1, "phase": "fist"}])
	var p: int = attack_beats(TW.run(World.new(st, 1), [], 2400))[0]
	var w := World.new(st, 1)
	var evs := TW.run(w, [TW.press("heavy", int(Beat.beat_ms(p - 1, 120, 0)) + 5)], int(Beat.beat_ms(p, 120, 0)) + 300)
	eq(TW.of_type(evs, "heavy_land").size(), 1, "殴る拍の頭で強い殴りが当たる")
	eq(TW.of_type(evs, "stagger").size(), 1, "先に当てたので殴りが消える")
	eq(TW.of_type(evs, "hurt").size(), 0, "当たらない")
	eq(w.enemies[0].x, 480.0, "ボスは吹き飛ばない")
	# 拍を外した強い殴りでも吹き飛ばない
	var m := World.new(st, 1)
	TW.run(m, [TW.press("heavy", 760)], 1600)
	eq(m.enemies[0].x, 480.0, "外れの強い殴りでも動かない")
	return true


func test_telegraph_min_every_phase() -> bool:
	var st := boss_stage([{"bar": 1, "phase": "fist"}, {"bar": 3, "phase": "slam"}, {"bar": 5, "phase": "fast"}], 480.0, 8)
	var w := World.new(st, 1)
	w.brawler.hp = 1000
	var evs := TW.run(w, [], 17000)
	var first := {}
	var n := 0
	for e: Dictionary in evs:
		if e["type"] == "enemy_count" and e["n"] == 3:
			first[e["id"]] = e["half"]
		elif e["type"] == "enemy_attack":
			n += 1
			ok(int(e["half"]) - int(first[e["id"]]) >= B.TELEGRAPH_MIN_HALVES, "予兆 %d 半拍" % (int(e["half"]) - int(first[e["id"]])))
	ok(n >= 6, "何度も殴った %d" % n)
	eq(TW.check_counts(evs, false), [], "数え 3・2・1")
	return true


func test_every_boss_every_phase_telegraph_min() -> bool:
	# ボス 4 体: 全部の型を 2 小節ずつ。太鼓の型の間も殴る敵が居るように puncher を足す(縮んだ数えでも 3・2・1 と予兆の最短)
	for kind: String in B.BOSSES:
		var list: Array = B.BOSS_PHASES[kind]
		var phases: Array = []
		for i in list.size():
			phases.append({"bar": 1 + 2 * i, "phase": list[i]})
		var bars := 2 * list.size() + 2
		var st := boss_stage(phases, 600.0, bars, kind)
		st["waves"].append({"bar": 1, "enemies": [{"kind": "puncher", "x": 1150}]})
		var w := World.new(st, 1)
		w.brawler.hp = 100000
		var evs := TW.run(w, [], bars * 2000 + 500)
		var first := {}
		var n := 0
		for e: Dictionary in evs:
			if e["type"] == "enemy_count" and e["n"] == 3:
				first[e["id"]] = e["half"]
			elif e["type"] == "enemy_attack":
				n += 1
				ok(int(e["half"]) - int(first[e["id"]]) >= B.TELEGRAPH_MIN_HALVES, "%s 予兆 %d 半拍" % [kind, int(e["half"]) - int(first[e["id"]])])
		ok(n >= list.size(), "%s が何度も殴った %d" % [kind, n])
		eq(TW.check_counts(evs, false), [], "%s の数え 3・2・1" % kind)
		var seen := TW.of_type(evs, "boss_phase").map(func(e: Dictionary) -> String: return e["phase"])
		eq(seen, list, "%s の型が順に替わる" % kind)
	return true


func test_guard_phase_blocks_front_light_until_heavy() -> bool:
	var st := boss_stage([{"bar": 1, "phase": "guard"}, {"bar": 5, "phase": "fast"}], 480.0, 8, "boss_2")
	var w := World.new(st, 1)
	w.brawler.hp = 100
	var evs := TW.run(w, [TW.press("light", 500)], 700)
	var h := TW.of_type(evs, "hit")
	eq([h[0]["damage"], h[0]["guarded"]], [0.0, true], "構えの型: 前からの弱い殴りは効かない")
	ok(w.snapshot()["enemies"][0]["guard"], "snapshot に構え")
	evs = TW.run(w, [TW.press("heavy", 1000)], 1600)
	eq(TW.of_type(evs, "guard_break").size(), 1, "強い殴りで構えが崩れる")
	ok(w.enemies[0].hp < B.ENEMY_HP["boss_2"], "強い殴りは効く")
	eq(w.enemies[0].x, 480.0, "崩れても吹き飛ばない")
	evs = TW.run(w, [TW.press("light", 2000)], 2100)
	ok(TW.of_type(evs, "hit")[0]["damage"] > 0.0, "崩れている間は弱い殴りが効く")
	TW.run(w, [], int(Beat.beat_ms(16, 120, 0)) + 100)
	ok(not w.enemies[0].guard_up, "構えの型が終われば構えを下ろす")
	return true


func test_charge_crosses_and_can_be_jumped_or_dodged() -> bool:
	var st := boss_stage([{"bar": 1, "phase": "charge"}], 1100.0, 4, "boss_2")
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 2000)
	var p: int = attack_beats(evs)[0]
	eq(p, 3, "型に入った拍に数えを始め、3 拍後に突進")
	eq(TW.check_counts(evs), [], "突進の前に 3・2・1")
	eq(TW.of_type(evs, "hurt").size(), 1, "前の列に居れば当たる(離れていても)")
	eq(w.enemies[0].x, B.STAGE_MIN_X, "面の端まで横切る")
	var pm := int(Beat.beat_ms(p, 120, 0))
	eq(TW.of_type(TW.run(World.new(st, 1), [TW.press("jump", pm - 150)], 2000), "hurt").size(), 0, "跳べば当たらない")
	eq(TW.of_type(TW.run(World.new(st, 1), [TW.press("dodge", pm)], 2000), "hurt").size(), 0, "避けても当たらない")
	return true


func test_drum_phase_shrinks_counts_and_does_not_attack() -> bool:
	var st := boss_stage([{"bar": 1, "phase": "drum"}], 1150.0, 6, "boss_3")
	st["waves"].append({"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]})
	var w := World.new(st, 1)
	w.brawler.hp = 100
	var evs := TW.run(w, [], 10000)
	eq(w.enemies[0].state, "drum", "ボスは叩き続ける")
	ok(TW.of_type(evs, "enemy_attack").all(func(e: Dictionary) -> bool: return e["id"] != 0), "太鼓の型のボスは殴らない")
	ok(TW.of_type(evs, "enemy_count").any(func(c: Dictionary) -> bool: return int(c["half"]) % 2 == 1), "ほかの敵の数えが半拍ずつに縮む")
	eq(TW.check_counts(evs, false), [], "縮んでも 3・2・1")
	# 太鼓の型が終わった拍(地鳴らしに替わる)に始める地鳴らしは、普通の数え(1 拍ずつ)
	var after := World.new(boss_stage([{"bar": 1, "phase": "drum"}, {"bar": 3, "phase": "slam"}], 1150.0, 6, "boss_3"), 1)
	after.brawler.hp = 100
	var ev2 := TW.run(after, [], 6000)
	var slam_counts := TW.of_type(ev2, "enemy_count").filter(func(c: Dictionary) -> bool: return c["id"] == 0)
	ok(not slam_counts.is_empty() and slam_counts.all(func(c: Dictionary) -> bool: return int(c["half"]) % 2 == 0), "太鼓の後の地鳴らしの数えは拍の頭だけ")
	eq(int(slam_counts[0]["beat"]) if not slam_counts.is_empty() else -1, 8, "型が替わった拍に 3 を出す")
	return true
