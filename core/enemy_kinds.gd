# 敵の種類と、拍ごとの動き(§9.7・§9.8)。Phase 1 は dummy(動かない・攻撃しない)と puncher(近づいて、数え 3・2・1 の次の拍で殴る)。
# 敵は拍の頭で 1 つ動きを決める(歩く・数える・殴る)。殴る拍は拍の番号で持つ(ヒットストップで拍はずれない)。INV-4: 殴る前に必ず 3 拍の数え。
# 当たり・被弾は world が決める。ここは敵 1 体の状態と、拍の頭の決め方・tick ごとの動き(歩く・吹き飛ぶ)だけ。
extends RefCounted

const B := preload("res://core/balance.gd")

const KINDS := ["dummy", "puncher"]


class Enemy:
	var id := 0
	var kind := ""
	var x := 0.0
	var facing := -1
	var hp := 0.0
	var state := "idle"  # idle・walk・count・attack・knock・down
	var count := 0  # 数えの残り(3・2・1)。数えていなければ 0
	var attack_beat := -1  # 殴る拍の番号(当たりはその拍の頭から ENEMY_HIT_MS の間)
	var attack_done := false  # この殴りはもう当たった
	var walk_left := 0  # 歩く残りの tick
	var walk_v := 0.0  # 1 tick に歩く px
	var vx := 0.0  # 吹き飛ばしの速さ(px/秒)


static func make(id: int, kind: String, x: float) -> Enemy:
	var e := Enemy.new()
	e.id = id
	e.kind = kind
	e.x = x
	e.hp = float(B.ENEMY_HP[kind])
	return e


## 拍 b の頭。起きた事を events に足す(enemy_count・enemy_attack)。
static func on_beat(e: Enemy, b: int, player_x: float, events: Array) -> void:
	if e.kind != "puncher" or e.state == "down":
		return
	if e.state == "knock":  # 吹き飛んでいる間は何もしない(止まったら、次の拍から数え直す)
		return
	if e.count > 0:
		e.count -= 1
		if e.count > 0:
			events.append({"type": "enemy_count", "id": e.id, "n": e.count, "beat": b})
		else:
			e.state = "attack"
			e.attack_beat = b
			e.attack_done = false
			events.append({"type": "enemy_attack", "id": e.id, "beat": b})
		return
	# 次を決める: 近ければ数えを始める(3)、遠ければ近づく
	var dx := player_x - e.x
	e.facing = 1 if dx >= 0.0 else -1
	var dist := absf(dx)
	if dist <= B.PUNCHER_RANGE + 1.0:
		e.state = "count"
		e.count = 3
		e.walk_left = 0
		events.append({"type": "enemy_count", "id": e.id, "n": 3, "beat": b})
	else:
		e.state = "walk"
		var go := minf(B.PUNCHER_STEP, dist - B.PUNCHER_RANGE)
		e.walk_left = B.PUNCHER_STEP_TICKS
		e.walk_v = go * e.facing / B.PUNCHER_STEP_TICKS


## 1 tick の動き(ヒットストップの間は呼ばない)。
static func move(e: Enemy) -> void:
	if e.state == "walk" and e.walk_left > 0:
		e.x += e.walk_v
		e.walk_left -= 1
		if e.walk_left == 0:
			e.state = "idle"
	elif e.state == "knock":
		e.x += e.vx / B.TICK_HZ
		var dv := B.KNOCK_DECEL / B.TICK_HZ
		e.vx = 0.0 if absf(e.vx) <= dv else e.vx - signf(e.vx) * dv
		if e.vx == 0.0:
			e.state = "idle"
	e.x = clampf(e.x, B.STAGE_MIN_X, B.STAGE_MAX_X)


## 吹き飛ばす(dir = +1 右・−1 左)。数えと殴りは取り消す(止まったら数え 3 からやり直す。INV-4 は崩れない)。木の人形は動かない(§9.8)。
static func knock(e: Enemy, dir: int) -> void:
	if e.state == "down" or e.kind == "dummy":
		return
	e.state = "knock"
	e.vx = dir * B.KNOCK_SPEED
	e.count = 0
	e.attack_beat = -1
	e.walk_left = 0


## いまの数え(3・2・1)。数えていなければ null(§9.3)。
static func count_of(e: Enemy) -> Variant:
	return e.count if e.count > 0 else null
