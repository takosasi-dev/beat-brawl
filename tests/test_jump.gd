# 跳ぶ(FR-1、Phase 3)のテスト(tick の単位): JUMP_BEATS 拍で降りる・判定しない・宙では技と避けるを出さず歩くは効く・
# 突進(床を払う殴り)は跳んでいれば当たらない・殴る敵の殴りは宙でも当たる・ヒットストップの間は宙で止まる。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")
const World := preload("res://core/world.gd")
const TW := preload("res://tests/test_world.gd")


func test_jump_arc_and_no_judge() -> bool:
	var w := World.new(TW.stage_of([]), 1)
	var evs := TW.run(w, [TW.press("jump", 1000)], 1250)
	eq(TW.of_type(evs, "jump").size(), 1, "跳んだ")
	eq(TW.of_type(evs, "judge").size(), 0, "跳ぶは判定しない")
	ok(w.brawler.height() > B.JUMP_HEIGHT * 0.9, "半拍で一番高い所の近く: %s" % w.brawler.height())
	eq(w.snapshot()["brawler"]["anim"], "jump", "絵は跳ぶ")
	eq(w.snapshot()["brawler"]["pos"][1], w.brawler.height(), "snapshot の pos の 2 つ目が高さ")
	TW.run(w, [], 1520)
	eq(w.brawler.height(), 0.0, "1 拍で降りる")
	ok(not w.brawler.airborne(), "床の上")
	return true


func test_no_techniques_in_air_but_walk() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "dummy", "x": 480}]}])
	var w := World.new(st, 1)
	var evs := TW.run(w, [TW.press("jump", 1000), TW.press("light", 1100), TW.press("dodge", 1150), TW.press("heavy", 1200, 1)], 1400)
	eq(TW.of_type(evs, "judge").size(), 0, "宙では弱い殴り・避ける・強い殴りを出さない")
	ok(w.brawler.x > B.PLAYER_START_X + 50.0, "宙でも歩く: %s" % w.brawler.x)
	evs = TW.run(w, [TW.press("light", 1600)], 1800)
	eq(TW.of_type(evs, "judge").size(), 1, "降りたら出せる")
	return true


func test_jump_over_rush_but_not_punch() -> bool:
	# 突進は 7 拍目(3500 ms)。床に居れば当たり、跳んで高い所に居れば当たらない
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "rusher", "x": 1150}]}], 8)
	eq(TW.of_type(TW.run(World.new(st, 1), [], 4100), "hurt").size(), 1, "床に居れば突進に当たる")
	for at: int in [3300, 3400]:
		var w := World.new(st, 1)
		eq(TW.of_type(TW.run(w, [TW.press("jump", at)], 4100), "hurt").size(), 0, "%d ms に跳べば突進の上を越える" % at)
	var late := World.new(st, 1)
	eq(TW.of_type(TW.run(late, [TW.press("jump", 3490)], 4100), "hurt").size(), 1, "跳ぶのが遅いと低くて当たる")
	# 殴る敵の殴りは宙でも当たる
	var pst := TW.stage_of([{"bar": 1, "enemies": [{"kind": "puncher", "x": 480}]}])
	var p: int = TW.of_type(TW.run(World.new(pst, 1), [], 2400), "enemy_attack")[0]["beat"]
	var pw := World.new(pst, 1)
	var evs := TW.run(pw, [TW.press("jump", int(Beat.beat_ms(p, 120, 0)) - 200)], 2400)
	eq(TW.of_type(evs, "hurt").size(), 1, "殴る敵の殴りは跳んでも当たる(避けるで)")
	return true


func test_cannot_jump_while_winding_or_dodging() -> bool:
	var w := World.new(TW.stage_of([]), 1)
	var evs := TW.run(w, [TW.press("heavy", 1000), TW.press("jump", 1100), TW.press("dodge", 2000), TW.press("jump", 2050)], 2300)
	eq(TW.of_type(evs, "jump").size(), 0, "強い殴りの溜めと避けるの間は跳ばない")
	return true
