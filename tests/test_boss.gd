# ボス 1「石拳」のテスト(tick の単位、Phase 3 の案): 型は boss_phases の小節の頭で替わる・拳は近づいて 3・2・1 の後に殴る(避けられる)・
# 地鳴らしは床ぜんぶで跳ぶか避ける・速い拳は半拍の数え・吹き飛ばない・殴る拍の頭に先に当てた強い殴りで殴りが消える・全部の型で予兆の最短を守る。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")
const World := preload("res://core/world.gd")
const TW := preload("res://tests/test_world.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")


static func boss_stage(phases: Array, x: float = 480.0, bars: int = 8) -> Dictionary:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "boss_1", "x": x}]}], bars)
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
