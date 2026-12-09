# Phase 2 の決まりのテスト(tick の単位): 見切り避けと次の技(FR-4)・フィーバーは小節の頭で入って FEVER_BARS 小節(FR-9)・
# 被弾で体力 −1 と短い無敵、同じ tick に 2 体でも 1 回(FR-10)・最初の面の安全な小節・体力 0 で倒れる(FR-11)・評価(§9.10)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")
const World := preload("res://core/world.gd")
const Grade := preload("res://core/grade.gd")
const TW := preload("res://tests/test_world.gd")


static func attack_beat_of(st: Dictionary) -> int:
	return TW.of_type(TW.run(World.new(st, 1), [], 2400), "enemy_attack")[0]["beat"]


func test_counter_dodge_doubles_next_technique() -> bool:
	# 殴る敵が前、木の人形が後ろ。殴る拍で避けると人形の前まで下がり、次の弱い殴りが 2 倍
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}, {"kind": "dummy", "x": 330}]}])
	var p := attack_beat_of(st)
	var pm := int(Beat.beat_ms(p, 120, 0))
	var w := World.new(st, 1)
	var evs := TW.run(w, [TW.press("dodge", pm - 20), TW.press("light", pm + 500), TW.press("light", pm + 1000)], pm + 1200)
	eq(TW.of_type(evs, "dodge")[0]["counter"], true, "殴る拍で避けた(見切り避け)")
	eq(TW.of_type(evs, "hurt").size(), 0, "当たらない")
	var hits := TW.of_type(evs, "hit")
	eq(hits.map(func(e: Dictionary) -> Array: return [e["target"], e["damage"], e["counter"]]),
		[[1, 1.0 * 1.5 * B.COUNTER_MUL, true], [1, 1.5, false]], "次の技だけ COUNTER_MUL 倍(使い切る)")
	# 殴る拍でない避ける・外れた避けるは見切りにならない
	for d: int in [-500, 110]:
		var m := World.new(st, 1)
		var e2 := TW.run(m, [TW.press("dodge", pm + d)], pm + 600)
		eq(TW.of_type(e2, "dodge")[0]["counter"], false, "殴る拍 %+d ms の避けるは見切りでない" % d)
	eq(TW.of_type(TW.run(World.new(st, 1), [TW.press("dodge", pm + 110)], pm + 600), "hurt").size(), 0, "+110 ms(外れ)でも窓の内なら避けられる")
	return true


## 毎拍ぴったりで木の人形を弱い殴りで叩く入力(拍 from から to まで)。
static func every_beat(from: int, to: int, skip: Array = []) -> Array:
	var out: Array = []
	for k in range(from, to):
		if not k in skip:
			out.append(TW.press("light", 500 * k + 5))
	return out


func test_fever_starts_and_ends_on_bar_heads() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "dummy", "x": 480}]}], 24)
	var w := World.new(st, 1)
	TW.run(w, [], 10)
	w.enemies[0].hp = 10000.0
	var inputs := every_beat(0, 80)
	inputs.append(TW.press("light", 10250))  # フィーバー中(拍 20 と 21 の間)に外れを 1 回: 乗り続けた数は切れるがフィーバーは終わらない
	inputs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["song_ms"] < b["song_ms"])
	var evs := TW.run(w, inputs, 47000)
	var fev := evs.filter(func(e: Dictionary) -> bool: return e["type"] in ["fever_start", "fever_end"])
	var brk := evs.find({"type": "streak_break"})
	ok(brk > evs.find(fev[0]) and brk < evs.find(fev[1]), "フィーバーの間に途切れた")
	# 拍 0〜15 の 16 回で届く → 小節 5 の頭(拍 16)で入る → 8 小節後の小節 13 の頭で終わる。拍 48〜63 の 16 回で → 小節 17 の頭で、また
	eq(fev, [{"type": "fever_start", "bar": 5}, {"type": "fever_end", "bar": 13}, {"type": "fever_start", "bar": 17}], "入る・終わる小節")
	for f: Dictionary in fev:  # 小節の頭の拍の event の直後に出る
		var i := evs.find(f)
		var bi := i - 1
		while evs[bi]["type"] != "beat":
			bi -= 1
		eq(evs[bi]["index"], (int(f["bar"]) - 1) * 4, "%s は小節の頭" % f["type"])
	var hits := TW.of_type(evs, "hit")
	eq([hits[15]["fever"], hits[16]["fever"]], [false, true], "拍 15 は入る前、拍 16 から強い")
	var h16: Dictionary = hits[16]
	var base: float = h16["damage"] / B.FEVER_MUL / 1.5
	ok(base in B.LIGHT_DAMAGE, "フィーバー中は FEVER_MUL 倍(%s)" % h16["damage"])
	return true


func test_fever_snapshot_and_streak_break_keeps_charge_rule() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "dummy", "x": 480}]}], 24)
	var w := World.new(st, 1)
	TW.run(w, [], 10)
	w.enemies[0].hp = 10000.0
	TW.run(w, every_beat(0, 15), 7600)
	eq(w.snapshot()["fever"], {"active": false, "bars_left": 0}, "15 回では入らない")
	var evs := TW.run(w, [TW.press("light", 7750)], 7900)  # 外れで貯めが 0 に
	eq(w.fever.charge, 0, "外れで貯めは 0")
	evs = TW.run(w, every_beat(16, 33), 17000)
	eq(TW.of_type(evs, "fever_start").map(func(e: Dictionary) -> int: return e["bar"]), [9], "16 回貯め直してから(拍 16〜31 で届き、小節 9 の頭 = 拍 32)")
	eq(w.snapshot()["fever"]["active"], true, "snapshot")
	return true


func test_hurt_loses_hp_and_fails_at_zero() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}], 16)
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 32000)
	var hurts := TW.of_type(evs, "hurt")
	eq(hurts.map(func(e: Dictionary) -> int: return e["hp"]), [4, 3, 2, 1, 0], "1 回ごとに体力 −1(FR-10)")
	eq(w.state(), "failed", "体力 0 で倒れる(FR-11)")
	var fail := TW.of_type(evs, "stage_fail")
	eq(fail.size(), 1, "倒れた event")
	eq(fail[0]["grade"], "C", "立っていないので C")
	eq(TW.of_type(evs, "stage_end").size(), 0, "面の終わりは出ない")
	ok(w.tick < w.end_tick, "倒れた所で止まる")
	var t := w.tick
	TW.run(w, [], 40000)
	eq(w.tick, t, "倒れた後は進まない(やり直しは ui が新しい world で)")
	return true


func test_hurt_invuln_is_short() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}])
	var p := attack_beat_of(st)
	var w := World.new(st, 1)
	TW.run(w, [], int(Beat.beat_ms(p, 120, 0)) + 130)
	var t := w.tick
	ok(w.brawler.invuln(t) and w.brawler.act == "hurt", "被弾の直後は無敵")
	ok(not w.brawler.invuln(t + B.HURT_INVULN_TICKS), "%d tick で切れる" % B.HURT_INVULN_TICKS)
	ok(B.HURT_INVULN_TICKS + w._hit_ticks < 60, "120 BPM の 1 拍より短い(twin の 2 体目を消さない)")
	return true


func test_two_attacks_same_tick_cost_one_hp() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}, {"kind": "puncher", "x": 480}]}])
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 2400)
	eq(TW.of_type(evs, "enemy_attack").size(), 2, "2 体が同じ拍に殴る")
	eq(TW.of_type(evs, "hurt").size(), 1, "減るのは 1 回")
	eq(w.brawler.hp, B.PLAYER_HP - 1, "体力")
	return true


func test_twin_second_hit_lands_after_first() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "twin", "x": 520}]}])
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 6000)
	var by := TW.of_type(evs, "hurt").map(func(e: Dictionary) -> int: return e["by"])
	ok(by.slice(0, 2) == [0, 1], "1 体目・2 体目の順に 2 回当たる(被弾の無敵で 2 体目が消えない): %s" % [by])
	return true


func test_safe_bars_keep_hp() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}], 8)
	st["safe_until_bar"] = 2
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 16000)
	var hurts := TW.of_type(evs, "hurt")
	eq(hurts.map(func(e: Dictionary) -> bool: return e["safe"]).slice(0, 3), [true, true, false], "小節 2 までは安全(拍 3・7 の殴り)、拍 11 から減る")
	eq(hurts[1]["hp"], B.PLAYER_HP, "安全な小節は減らない")
	eq(hurts[2]["hp"], B.PLAYER_HP - 1, "その後は減る")
	return true


func test_grade_rules() -> bool:
	eq(Grade.of(6, 0, 10, 1, true, true), "S", "ぴったり 0.6・被弾 1・全部倒した")
	eq(Grade.of(6, 0, 10, 2, true, true), "B", "被弾 2 は S でない。良以上 0.6 は A でない")
	eq(Grade.of(6, 1, 10, 2, true, true), "A", "良以上 0.7")
	eq(Grade.of(9, 0, 10, 0, false, true), "C", "倒し残しがあれば C(決定 2026-12-05)")
	eq(Grade.of(0, 0, 0, 5, false, true), "C", "倒し残しは割合に関わらず C")
	eq(Grade.of(5, 9, 20, 0, true, true), "A", "ぴったり 0.25・良以上 0.7")
	eq(Grade.of(0, 0, 0, 0, true, true), "B", "押していなければ割合 0")
	eq(Grade.of(10, 0, 10, 0, true, false), "C", "立っていない")
	return true


func test_dummy_left_is_not_c_but_other_left_is() -> bool:
	# 倒し残しは C(決定 2026-12-05)。ただし木の人形(殴らない教える用)は数えない
	var dummy := World.new(TW.stage_of([{"bar": 1, "enemies": [{"kind": "dummy", "x": 900}]}], 2), 1)
	var evs := TW.run(dummy, [], 5000)
	eq(TW.of_type(evs, "stage_end")[0]["grade"], "B", "人形だけ残っても C でない")
	var guard := World.new(TW.stage_of([{"bar": 1, "enemies": [{"kind": "guard", "x": 900}]}], 2), 1)
	evs = TW.run(guard, [], 5000)
	eq(TW.of_type(evs, "stage_end")[0]["grade"], "C", "盾が残れば C")
	return true


func test_heavy_landing_on_attack_beat_wins() -> bool:
	# 数えの 1 の拍で強い殴りを押すと、殴る拍の頭で当たる。拍の頭で先に当てた方が勝ち: 敵は吹き飛び、殴りは消える(決定 2026-12-05)。
	# 窓の途中で吹き飛ばした時は今までどおり当たる(test_world の test_knock_mid_window_keeps_phase1_result)
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}])
	var p := attack_beat_of(st)
	var w := World.new(st, 1)
	TW.run(w, [], 10)
	w.enemies[0].hp = 100.0
	var evs := TW.run(w, [TW.press("heavy", int(Beat.beat_ms(p - 1, 120, 0)) + 5)], int(Beat.beat_ms(p, 120, 0)) + 300)
	eq(TW.of_type(evs, "heavy_land").size(), 1, "殴る拍の頭で当たった")
	ok(w.enemies[0].x > 500.0, "敵は吹き飛んだ: %s" % w.enemies[0].x)
	eq(TW.of_type(evs, "hurt").size(), 0, "先に当てたので殴りは消える")
	return true
