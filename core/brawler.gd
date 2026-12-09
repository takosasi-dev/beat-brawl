# 殴る人の状態と動き(FR-1〜FR-4・FR-10): 歩く・跳ぶ・弱い殴り(3 回まで続く)・強い殴り(押した拍の次の拍で当たる)・避ける(後ろへ下がり無敵)・被弾。
# 拍の判定は beat.gd、当たりは world が決める。ここは「いま何をしているか」と、技を始められるか・tick ごとの動きだけ。
# 跳ぶは JUMP_BEATS 拍の放物線(高さは経った tick から決める)。宙では技・避けるを出せず、歩くは効く。見切り避けの次の技の強さもここで持つ。
extends RefCounted

const B := preload("res://core/balance.gd")

var x := B.PLAYER_START_X
var vx := 0.0  # この tick に動いた速さ(px/秒。snapshot 用)
var facing := 1
var move_x := 0  # −1・0・1(次の入力まで続く)
var hp := B.PLAYER_HP
var act := "idle"  # idle・walk・light・heavy_wind・heavy・dodge・hurt
var act_tick := 0  # いまの act を始めた tick
var lock_until := -1  # この tick まで次の技・歩くを受けない
var combo := 0  # 弱い殴りの何回目か(1〜3)
var last_light_tick := -1000000
var heavy_land_tick := -1  # 強い殴りが当たる tick(拍の頭)
var heavy_timing := ""  # 強い殴りを押した時の判定
var dodge_until := -1  # この tick まで下がる・無敵
var hurt_until := -1  # この tick まで被弾の無敵(FR-10)
var counter_ready := false  # 見切り避けをした。次の技が COUNTER_MUL 倍(FR-4)
var heavy_counter := false  # 溜めている強い殴りが見切り避けの次の技
var air_ticks := 0  # いまの跳びの長さ(tick)。0 なら床の上
var air_t := 0  # 跳んでから経った tick(ヒットストップの間は進まない)


func airborne() -> bool:
	return air_ticks > 0


## 床からの高さ(px)。放物線 4h·t(1−t)。
func height() -> float:
	if air_ticks <= 0:
		return 0.0
	var t := float(air_t) / air_ticks
	return 4.0 * B.JUMP_HEIGHT * t * (1.0 - t)


func invuln(tick: int) -> bool:
	return (act == "dodge" and tick < dodge_until) or tick < hurt_until


## 見切り避けの強さを使う(次の技を押した時。空振りでも使い切る)。
func take_counter() -> bool:
	var c := counter_ready
	counter_ready = false
	return c


## 技を始められるか。宙では何も始めない。避けるは避けている間だけ受けない(他の技の途中でも出せる)。跳ぶは避けるの間も受けない。
func can_start(action: String, tick: int) -> bool:
	if airborne():
		return false
	if action == "jump":
		return tick > lock_until and act != "heavy_wind" and act != "dodge"
	if action == "dodge":
		return not (act == "dodge" and tick < dodge_until)
	return tick > lock_until and act != "heavy_wind"


## 弱い殴りを始める。何回目か(1〜3)を返す。chain_ticks = 続けて数える長さ。
func start_light(tick: int, chain_ticks: int) -> int:
	combo = combo + 1 if combo < 3 and tick - last_light_tick <= chain_ticks else 1
	last_light_tick = tick
	_set_act("light", tick)
	lock_until = tick + B.LIGHT_LOCK_TICKS
	return combo


## 跳ぶ(FR-1)。air = 宙に居る tick の数。
func start_jump(air: int) -> void:
	air_ticks = maxi(air, 1)
	air_t = 0
	combo = 0


func start_heavy(tick: int, land_tick: int, timing: String) -> void:
	_set_act("heavy_wind", tick)
	heavy_land_tick = maxi(land_tick, tick + 1)
	heavy_timing = timing
	combo = 0


## 強い殴りが当たった(heavy_land_tick の tick)。
func land_heavy(tick: int) -> void:
	_set_act("heavy", tick)
	lock_until = tick + B.HEAVY_RECOVER_TICKS
	heavy_land_tick = -1


func start_dodge(tick: int) -> void:
	_set_act("dodge", tick)
	dodge_until = tick + B.DODGE_TICKS
	lock_until = dodge_until + B.DODGE_RECOVER_TICKS
	heavy_land_tick = -1
	combo = 0


## 殴られた(FR-10)。溜めている強い殴りは取り消す。lose_hp が偽なら体力は減らない(最初の面の安全な小節。§1)。
func hurt(tick: int, lose_hp: bool) -> void:
	if lose_hp:
		hp -= 1
	_set_act("hurt", tick)
	hurt_until = tick + B.HURT_INVULN_TICKS
	heavy_land_tick = -1
	combo = 0


func _set_act(a: String, tick: int) -> void:
	act = a
	act_tick = tick


## 1 tick の動き(ヒットストップの間は呼ばない)。ticks_per_beat は 1 拍の tick の数(弱い殴りの絵を 1 拍見せる)。
func move(tick: int, ticks_per_beat: float) -> void:
	vx = 0.0
	if airborne():
		air_t += 1
		if air_t >= air_ticks:
			air_ticks = 0
			air_t = 0
	if act == "dodge":
		if tick < dodge_until:
			vx = -facing * B.DODGE_DIST * B.TICK_HZ / B.DODGE_TICKS
		else:
			_set_act("idle", tick)
	if act == "heavy_wind" or act == "dodge":
		_advance()
		return
	if tick <= lock_until:
		return
	if move_x != 0:
		facing = move_x
		vx = move_x * B.WALK_SPEED
		if act != "walk":
			_set_act("walk", tick)
	elif act == "walk" or act == "heavy" or (act == "light" and tick - act_tick >= ticks_per_beat) or (act == "hurt" and tick >= hurt_until):
		_set_act("idle", tick)
	_advance()


func _advance() -> void:
	x = clampf(x + vx / B.TICK_HZ, B.STAGE_MIN_X, B.STAGE_MAX_X)
