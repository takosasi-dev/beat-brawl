# 敵 6 種のテスト(tick の単位、§9.8): rusher の 2 小節ごとの突進・guard の構え・drummer の縮めた数え・twin の 1 拍ずらし。
# 「この並びでこう動き、こう倒せる」を種類ごとに見る。全部の攻撃で数え 3・2・1 と予兆の最短(TELEGRAPH_MIN_HALVES)が守られることも見る(INV-4)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")
const World := preload("res://core/world.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")
const TW := preload("res://tests/test_world.gd")
const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")


static func attacks_of(evs: Array, id: int) -> Array:
	return TW.of_type(evs, "enemy_attack").filter(func(e: Dictionary) -> bool: return e["id"] == id).map(
		func(e: Dictionary) -> int: return e["beat"])


func test_rusher_rushes_every_two_bars() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "rusher", "x": 1150}]}], 8)
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 4100)
	eq(attacks_of(evs, 0), [7], "出て 4 拍目に数え、7 拍目に突進")
	eq(TW.of_type(evs, "enemy_count").map(func(e: Dictionary) -> int: return e["beat"]), [4, 5, 6], "3・2・1 は 4・5・6 拍目")
	eq(TW.of_type(evs, "hurt").size(), 1, "前の列に居れば遠くても当たる(横切る)")
	eq(w.enemies[0].x, B.STAGE_MIN_X, "反対の端まで横切った")
	evs = TW.run(w, [], 8100)
	eq(attacks_of(evs, 0), [15], "2 小節後にまた(今度は右へ)")
	eq(w.enemies[0].x, B.STAGE_MAX_X, "右の端まで")
	# 突進の拍で避ければ当たらない
	var d := World.new(st, 1)
	evs = TW.run(d, [TW.press("dodge", 3480)], 4100)
	eq(TW.of_type(evs, "hurt").size(), 0, "突進の拍で避ける")
	return true


func test_rusher_can_be_beaten_at_its_edge() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "rusher", "x": 500}]}], 8)
	var w := World.new(st, 1)
	var evs := TW.run(w, [TW.press("light", 500), TW.press("light", 1000), TW.press("heavy", 1500)], 3000)
	eq(TW.of_type(evs, "down").size(), 1, "待っている間に殴って倒せる(ぴったり 1.5+1.5+4.5 ≥ 6)")
	eq(TW.of_type(evs, "enemy_attack").size(), 0, "倒せば突進しない")
	return true


func test_guard_blocks_front_light_until_heavy() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "guard", "x": 480}]}], 8)
	var w := World.new(st, 1)
	var evs := TW.run(w, [TW.press("light", 500)], 700)
	var h := TW.of_type(evs, "hit")
	eq([h[0]["damage"], h[0]["guarded"]], [0.0, true], "前からの弱い殴りは効かない")
	eq(w.enemies[0].hp, B.ENEMY_HP["guard"], "体力そのまま")
	evs = TW.run(w, [TW.press("heavy", 1000)], 1700)
	eq(TW.of_type(evs, "guard_break").size(), 1, "強い殴りで構えが崩れる")
	ok(w.enemies[0].hp < B.ENEMY_HP["guard"], "強い殴りは効く")
	ok(not w.enemies[0].guard_up, "崩れている")
	eq(w.enemies[0].x, 480.0, "構えを崩す強い殴りは吹き飛ばさない(続けて殴れる)")
	var hp: float = w.enemies[0].hp
	evs = TW.run(w, [TW.press("light", 2500)], 2700)
	ok(TW.of_type(evs, "hit")[0]["damage"] > 0.0 and w.enemies[0].hp < hp, "崩れている間は弱い殴りも効く")
	TW.run(w, [], 1500 + 500 * (B.GUARD_BREAK_BEATS + 1))
	ok(w.enemies[0].guard_up, "%d 拍で構え直す" % B.GUARD_BREAK_BEATS)
	eq(TW.of_type(TW.run(w, [], 4000), "enemy_attack").size(), 0, "guard は殴らない(構えて待つ)")
	return true


func test_guard_back_is_open() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "guard", "x": 480}]}], 8)
	var w := World.new(st, 1)
	TW.run(w, [], 10)
	w.enemies[0].facing = 1  # 人に背を向けている(次の拍で向き直す)
	var evs := TW.run(w, [TW.press("light", 200)], 300)
	var h := TW.of_type(evs, "hit")
	eq(h[0]["guarded"], false, "後ろからの弱い殴りは効く")
	ok(h[0]["damage"] > 0.0, "ダメージ")
	return true


func test_drummer_shrinks_counts() -> bool:
	# 殴る敵がすぐ前、太鼓は遠く。太鼓が叩き始めた後に決めた数えは半拍ずつ(3 は裏拍、殴るのは 2 拍後の頭)
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "drummer", "x": 1150}, {"kind": "puncher", "x": 480}]}], 8)
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 6000)
	var c := TW.of_type(evs, "enemy_count").filter(func(e: Dictionary) -> bool: return e["id"] == 1)
	var a := TW.of_type(evs, "enemy_attack")
	eq(c.slice(0, 3).map(func(e: Dictionary) -> Array: return [e["half"], e["n"]]), [[0, 3], [2, 2], [4, 1]], "最初の数え(拍 0)は太鼓が叩く前なので普段どおり")
	eq(a[0]["beat"], 3, "最初の殴り")
	eq(c.slice(3, 6).map(func(e: Dictionary) -> Array: return [e["half"], e["n"]]), [[9, 3], [10, 2], [11, 1]], "拍 4 に決めた数えは半拍ずつ")
	eq(a[1]["half"], 12, "殴るのは拍 6 の頭(偶数の半拍)")
	eq(TW.check_counts(evs, false), [], "3・2・1 は守る")
	ok(not TW.check_counts(evs, true).is_empty(), "縮んだ数えがある(普段の刻みだけの検査には落ちる)")
	eq(w.enemies[0].state, "drum", "太鼓は叩き続ける")
	eq(TW.of_type(evs, "enemy_attack").filter(func(e: Dictionary) -> bool: return e["id"] == 0).size(), 0, "太鼓は殴らない")
	return true


func test_drummer_beaten_restores_counts() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "drummer", "x": 480}, {"kind": "puncher", "x": 330}]}], 8)
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 10)
	w.enemies[0].hp = 0.5
	evs.append_array(TW.run(w, [TW.press("light", 500)], 6000))
	eq(TW.of_type(evs, "down").map(func(e: Dictionary) -> int: return e["id"]), [0], "太鼓を倒した")
	eq(TW.check_counts(evs, true), [], "倒した後の数えは普段どおり")
	return true


func test_twin_pair_one_beat_apart() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "twin", "x": 520}]}], 8)
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 1)
	eq(w.enemies.size(), 2, "1 つの書き方で 2 体")
	eq(EnemyKinds.spawn(0, "twin", 520.0, 0).map(func(e: EnemyKinds.Enemy) -> float: return e.x), [520.0, B.STAGE_MIN_X + B.STAGE_MAX_X - 520.0],
		"2 体目は左右で写した位置から")
	evs.append_array(TW.run(w, [], 4000))
	var a0 := attacks_of(evs, 0)
	var a1 := attacks_of(evs, 1)
	ok(a0.size() >= 1 and a1.size() >= 1, "2 体とも殴った %s %s" % [a0, a1])
	eq(a1.map(func(b: int) -> int: return b - 1), a0.slice(0, a1.size()), "2 体目は 1 拍遅れ")
	eq(TW.check_counts(evs), [], "2 体とも 3・2・1")
	return true


func test_twin_follower_alone_after_lead_down() -> bool:
	var st := TW.stage_of([{"bar": 1, "enemies": [{"kind": "twin", "x": 480}]}], 8)
	var w := World.new(st, 1)
	var evs := TW.run(w, [], 10)
	w.enemies[0].hp = 0.5
	evs.append_array(TW.run(w, [TW.press("light", 500)], 600))
	eq(w.enemies[0].state, "down", "1 体目を倒した")
	evs.append_array(TW.run(w, [], 8000))
	ok(attacks_of(evs, 1).size() >= 1, "2 体目はひとりで近づいて殴る")
	eq(TW.check_counts(evs), [], "数え")
	return true


func test_telegraph_min_all_attacks() -> bool:
	# 全部の種類を 1 面に並べ、避けずに(体力を多くして倒れずに)曲の終わりまで。全部の攻撃が 3・2・1 の後・拍の頭・最短の予兆以上かを見る
	var waves := [{"bar": 1, "enemies": [{"kind": "puncher", "x": 900}, {"kind": "rusher", "x": 1180}, {"kind": "guard", "x": 700}]},
		{"bar": 3, "enemies": [{"kind": "drummer", "x": 1150}, {"kind": "twin", "x": 1000}]}]
	var st := TW.stage_of(waves, 8)
	var w := World.new(st, 1)
	w.brawler.hp = 1000
	var evs := TW.run(w, [], 17000)
	eq(w.state(), "ended", "曲の終わりまで")
	var att := TW.of_type(evs, "enemy_attack")
	ok(att.size() >= 6, "何度も殴った %d" % att.size())
	var by := {}
	for e: Dictionary in att:
		by[w.enemies[e["id"]].kind + ("" if w.enemies[e["id"]].lead else "_2")] = true
	for k: String in ["puncher", "rusher", "twin", "twin_2"]:
		ok(by.has(k), "%s が殴った(%s)" % [k, by.keys()])
	ok(att.any(func(e: Dictionary) -> bool: return TW.of_type(evs, "enemy_count").any(
		func(c: Dictionary) -> bool: return c["id"] == e["id"] and int(c["half"]) == int(e["half"]) - 1)), "縮んだ数えの殴りがある")
	eq(TW.check_counts(evs, false), [], "数え 3・2・1(INV-4)")
	var first := {}  # id → 最後に出した 3 の半拍
	for e: Dictionary in evs:
		if e["type"] == "enemy_count" and e["n"] == 3:
			first[e["id"]] = e["half"]
		elif e["type"] == "enemy_attack":
			ok(int(e["half"]) - int(first[e["id"]]) >= B.TELEGRAPH_MIN_HALVES, "敵 %d の予兆 %d 半拍" % [e["id"], int(e["half"]) - int(first[e["id"]])])
	return true


func test_bot_plays_check_stage() -> bool:
	# 確認用の面 check(smoke が使う): bot は 6 種を全部倒し、突進・twin・縮んだ数え・見切り避け・フィーバーの入り・終わりを通る
	var st: Dictionary = Chart.load_stage("check")["stage"]
	var rec := Bot.record(st)
	var evs: Array = rec["events"]
	eq(rec["snapshot"]["state"], "ended", "曲の終わりまで")
	var kinds := {}
	for e: Dictionary in rec["snapshot"]["enemies"]:
		ok(e["state"] == "down", "敵 %d(%s)を倒した" % [e["id"], e["kind"]])
		kinds[e["kind"]] = true
	eq(kinds.size(), 5, "dummy 以外の 5 種が出る")
	var att := {}
	for e: Dictionary in TW.of_type(evs, "enemy_attack"):
		att[rec["snapshot"]["enemies"][e["id"]]["kind"]] = true
	ok(att.has("rusher") and att.has("twin"), "突進と twin の殴り: %s" % [att.keys()])
	ok(TW.of_type(evs, "enemy_count").any(func(e: Dictionary) -> bool: return int(e["half"]) % 2 == 1), "縮んだ数え")
	ok(TW.of_type(evs, "dodge").any(func(e: Dictionary) -> bool: return e["counter"]), "見切り避け")
	eq([TW.of_type(evs, "fever_start").size(), TW.of_type(evs, "fever_end").size()], [1, 1], "フィーバーに入って終わる")
	eq(TW.of_type(evs, "hurt").size(), 0, "bot は全部避ける")
	eq(TW.of_type(evs, "stage_end")[0]["grade"], "S", "評価")
	var idle: Array = rec["inputs"].map(func(i: Dictionary) -> Dictionary: return Bot.idle_input(i["song_ms"]))
	eq(Bot.replay(st, idle)["snapshot"]["state"], "failed", "押さなければ倒れる(smoke の 1 回目)")
	eq(Bot.replay(st, rec["inputs"])["snapshot"], rec["snapshot"], "記録を流し直すと同じ(AC-4)")
	return true
