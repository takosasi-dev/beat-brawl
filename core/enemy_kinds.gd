# 敵 6 種とボス 4 体と、拍ごとの動き(§9.7・§9.8)。敵は拍の頭で 1 つ動きを決め(歩く・数えを始める・構える・叩く)、数えと殴りは半拍の予定で進む。
# 殴る半拍(attack_half)は必ず偶数 = 拍の頭。数えは 3・2・1 を step(2 = 1 拍、縮んだ数えは 1 = 半拍)ごとに出す(INV-4)。ボスも同じ予定に乗る。
# 当たり・被弾・構えの崩れは world が決める。ここは敵 1 体の状態と、拍の頭の決め方・半拍の数え・tick ごとの動き(歩く・突進・吹き飛ぶ)だけ。
extends RefCounted

const B := preload("res://core/balance.gd")

const KINDS := ["dummy", "puncher", "rusher", "guard", "drummer", "twin", "boss_1", "boss_2", "boss_3", "boss_4"]


static func is_boss(kind: String) -> bool:
	return kind in B.BOSSES


class Enemy:
	var id := 0
	var kind := ""
	var x := 0.0
	var facing := -1
	var hp := 0.0
	var state := "idle"  # idle・walk・count・attack・rush・drum・knock・down
	var count := 0  # いま出している数え(3・2・1)。出していなければ 0
	var attack_half := -1  # 殴る半拍の番号(偶数)。数えを決めた時に置き、吹き飛ぶと -1
	var step := B.COUNT_HALVES  # 数えの刻み(半拍の数)
	var counted_at := -1000000  # 数えを決めた拍(twin の 2 体目が見る)
	var attack_beat := -1  # 殴った拍(当たりはその拍の頭から ENEMY_HIT_MS の間)
	var attack_done := false  # この殴りの当たりはもう決めた(窓の終わり。決定 2026-12-05)
	var hit_seen := false  # 窓の間に、無敵でなく届く所に居た tick があった
	var hit_dodged := false  # 窓の間に、一度でも無敵だった(避けた)
	var walk_left := 0  # 歩く残りの tick
	var walk_v := 0.0  # 1 tick に歩く px
	var vx := 0.0  # 吹き飛ばしの速さ(px/秒)
	var born_beat := 0  # 出た拍(rusher の周期)
	var partner := -1  # twin の相方の id
	var lead := true  # twin の 1 体目(先に殴る)
	var guard_up := false  # 構え(guard と、構えの型のボス): 前からの弱い殴りは効かない
	var broken_until := -1  # この拍まで構えが崩れている
	var rush_from := 0.0  # 突進を始めた x(rusher と、突進の型のボス)
	var phase := ""  # ボス: いまの型(B.BOSS_PHASES。面の json の boss_phases で曲の区切りごとに world が入れる)
	var phase_beat := 0  # ボス: いまの型になった拍
	var attack_kind := ""  # いま数えている・出した殴りの形(fist・slam・rush)


static func make(id: int, kind: String, x: float, born: int) -> Enemy:
	var e := Enemy.new()
	e.id = id
	e.kind = kind
	e.x = x
	e.hp = float(B.ENEMY_HP[kind])
	e.born_beat = born
	e.guard_up = kind == "guard"
	return e


## ボスの型が替わった(world が小節の頭で呼ぶ)。構えの型なら構え、ほかの型は構えを下ろす。
static func set_phase(e: Enemy, phase: String, b: int) -> void:
	e.phase = phase
	e.phase_beat = b
	e.guard_up = phase == "guard"
	e.broken_until = -1


## 面の json の 1 体ぶんから出す敵。twin は 2 体(1 体目は x、2 体目は面の左右で写した位置。1 拍ずらして殴る)。
static func spawn(next_id: int, kind: String, x: float, born: int) -> Array:
	var a := make(next_id, kind, x, born)
	if kind != "twin":
		return [a]
	var b := make(next_id + 1, kind, B.STAGE_MIN_X + B.STAGE_MAX_X - x, born)
	a.partner = b.id
	b.partner = a.id
	b.lead = false
	return [a, b]


static func _find(all: Array, id: int) -> Enemy:
	for o: Enemy in all:
		if o.id == id:
			return o
	return null


static func _face(e: Enemy, player_x: float) -> void:
	e.facing = 1 if player_x >= e.x else -1


## 近ければ true。遠ければ 1 拍で近づく歩きを始める。
static func _approach(e: Enemy, player_x: float) -> bool:
	_face(e, player_x)
	var dist := absf(player_x - e.x)
	if dist <= B.PUNCHER_RANGE + 1.0:
		return true
	e.state = "walk"
	var go := minf(B.PUNCHER_STEP, dist - B.PUNCHER_RANGE)
	e.walk_left = B.PUNCHER_STEP_TICKS
	e.walk_v = go * e.facing / B.PUNCHER_STEP_TICKS
	return false


## 拍 b で数えを決める。普段は 3 をこの拍に出し、3 拍後に殴る。縮めた数え(fast)は 3 を裏拍に出し、2 拍後の頭で殴る。kind = 殴りの形。
static func start_count(e: Enemy, b: int, fast: bool, kind: String = "fist") -> void:
	e.attack_kind = "rush" if e.kind == "rusher" else kind
	e.step = B.COUNT_HALVES_DRUM if fast else B.COUNT_HALVES
	var first := 2 * b + (3 * e.step) % 2  # 殴る半拍が偶数(拍の頭)になるように、3 を出す半拍を合わせる
	_count_to(e, b, first + 3 * e.step)


static func _count_to(e: Enemy, b: int, attack_half: int) -> void:
	e.state = "count"
	e.count = 0
	e.counted_at = b
	e.attack_half = attack_half
	e.walk_left = 0


## 拍 b の頭の決め方。fast = いま drummer が叩いている(この拍に始める数えは縮む)。all は全部の敵(twin の相方を見る)。
static func on_beat(e: Enemy, b: int, player_x: float, fast: bool, all: Array) -> void:
	if e.state == "down" or e.state == "knock" or e.state == "rush" or e.kind == "dummy":
		return
	if e.kind == "drummer":  # 離れて叩く。動かない・殴らない
		_face(e, player_x)
		e.state = "drum"
		return
	if e.attack_half >= 2 * b:  # 数えている(殴る拍はまだ先か、この拍)
		return
	if e.state != "walk":
		e.state = "idle"
	if is_boss(e.kind):
		_boss_beat(e, b, player_x, fast)
		return
	match e.kind:
		"puncher":
			if _approach(e, player_x):
				start_count(e, b, fast)
		"guard":  # 構えて待つ(殴らない)。崩れた構えは GUARD_BREAK_BEATS 拍で戻る
			_face(e, player_x)
			if not e.guard_up and b >= e.broken_until:
				e.guard_up = true
		"rusher":  # その場で待ち、RUSH_EVERY_BEATS 拍ごとに数えて横切る
			_face(e, player_x)
			if (b - e.born_beat) % B.RUSH_EVERY_BEATS == B.RUSH_COUNT_AT:
				start_count(e, b, fast)
		"twin":
			var p := _find(all, e.partner)
			if e.lead or p == null or p.state == "down":
				if _approach(e, player_x):
					start_count(e, b, fast)
			elif p.counted_at == b - 1 and p.attack_half > 2 * b:  # 相方が前の拍に数えを決めた → 1 拍遅れで同じ刻み
				_face(e, player_x)
				_count_to(e, b, p.attack_half + 2)
				e.step = p.step
				e.attack_kind = "fist"
			else:
				_approach(e, player_x)


## ボスの拍の頭。型は曲の区切りで替わる(boss_phases)。どの殴りも start_count の予定に乗る(数え 3・2・1 の後。INV-4)。
## 拳 = 近づいて殴る・地鳴らし = 動かず床ぜんぶを払う・速い拳 = 半拍の数えで殴る・構え = 前からの弱い殴りを受けず拳で殴る(強い殴りで崩れる)・
## 突進 = 動かず BOSS_CHARGE_EVERY_BEATS 拍ごとに面の端まで横切る(床を払う)・太鼓 = 殴らず叩き、その間ほかの敵の数えが縮む(drummer と同じ)。
static func _boss_beat(e: Enemy, b: int, player_x: float, fast: bool) -> void:
	match e.phase:
		"fist":
			if _approach(e, player_x):
				start_count(e, b, fast, "fist")
		"slam":
			_face(e, player_x)
			if (b - e.phase_beat) % B.BOSS_SLAM_EVERY_BEATS == 0:
				start_count(e, b, fast, "slam")
		"fast":
			if _approach(e, player_x):
				start_count(e, b, true, "fist")
		"guard":
			if not e.guard_up and b >= e.broken_until:
				e.guard_up = true
			if _approach(e, player_x):
				start_count(e, b, fast, "fist")
		"charge":
			_face(e, player_x)
			if (b - e.phase_beat) % B.BOSS_CHARGE_EVERY_BEATS == 0:
				start_count(e, b, fast, "rush")
		"drum":
			_face(e, player_x)
			e.state = "drum"


## 半拍 h の頭: 予定の数え(3・2・1)を出し、殴る半拍で殴る(rusher は突進を始める)。
static func on_half(e: Enemy, h: int, events: Array) -> void:
	if e.attack_half < 0 or e.state == "down" or e.state == "knock":
		return
	var d := e.attack_half - h
	if d > 0 and d % e.step == 0 and d <= 3 * e.step:
		e.count = floori(float(d) / e.step)
		events.append({"type": "enemy_count", "id": e.id, "n": e.count, "beat": floori(h / 2.0), "half": h})
	elif d == 0:
		e.count = 0
		e.state = {"rush": "rush", "slam": "slam"}.get(e.attack_kind, "attack")
		e.rush_from = e.x
		e.attack_beat = floori(h / 2.0)
		e.attack_done = false
		e.hit_seen = false
		e.hit_dodged = false
		events.append({"type": "enemy_attack", "id": e.id, "beat": e.attack_beat, "half": h})


## 1 tick の動き(ヒットストップの間は呼ばない)。
static func move(e: Enemy) -> void:
	if e.state == "walk" and e.walk_left > 0:
		e.x += e.walk_v
		e.walk_left -= 1
		if e.walk_left == 0:
			e.state = "idle"
	elif e.state == "rush":  # 面の端から端まで RUSH_TICKS で横切る
		e.x += e.facing * (B.STAGE_MAX_X - B.STAGE_MIN_X) / B.RUSH_TICKS
		if e.x <= B.STAGE_MIN_X or e.x >= B.STAGE_MAX_X:
			e.state = "idle"
	elif e.state == "knock":
		e.x += e.vx / B.TICK_HZ
		var dv := B.KNOCK_DECEL / B.TICK_HZ
		e.vx = 0.0 if absf(e.vx) <= dv else e.vx - signf(e.vx) * dv
		if e.vx == 0.0:
			e.state = "idle"
	e.x = clampf(e.x, B.STAGE_MIN_X, B.STAGE_MAX_X)


## 殴りが人に届くか。突進(rusher・ボスの突進)は前の列ぜんぶ(横切る)、ボスの地鳴らしは床ぜんぶ、ボスの拳は前へ BOSS_FIST_REACH、ほかは前へ PUNCHER_REACH。
static func reaches(e: Enemy, player_x: float) -> bool:
	if e.state == "slam":
		return true
	var from := e.rush_from if e.state == "rush" else e.x
	var dx := (player_x - from) * e.facing
	var reach := B.BOSS_FIST_REACH if is_boss(e.kind) else B.PUNCHER_REACH
	return dx >= -B.LIGHT_BACK and (e.attack_kind == "rush" or dx <= reach)


## 床を払う殴りか(跳んで JUMP_CLEAR より高ければ届かない)。突進とボスの地鳴らし。
static func sweeps_floor(e: Enemy) -> bool:
	return e.state == "rush" or e.state == "slam"


## ボスの殴りを、殴る拍の頭に先に当てた拍に乗った強い殴りで消す(決定 2026-12-05 の「先に当てた方が勝ち」をボスにも。ボスは吹き飛ばない)。
static func stagger(e: Enemy) -> void:
	e.state = "idle"
	e.count = 0
	e.attack_half = -1
	e.attack_beat = -1


## 吹き飛ばす(dir = +1 右・−1 左)。数えと殴りは取り消す(止まったら次の拍から決め直す。INV-4 は崩れない)。木の人形とボスは動かない(§9.8)。
static func knock(e: Enemy, dir: int) -> void:
	if e.state == "down" or e.kind == "dummy" or is_boss(e.kind):
		return
	e.state = "knock"
	e.vx = dir * B.KNOCK_SPEED
	e.count = 0
	e.attack_half = -1
	e.attack_beat = -1
	e.walk_left = 0


## いまの数え(3・2・1)。数えていなければ null(§9.3)。
static func count_of(e: Enemy) -> Variant:
	return e.count if e.count > 0 else null
