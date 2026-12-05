# 拍の位置・拍に乗ったかの判定(ぴったり・良・外れ)・乗り続けた数(仕様書 §9.5・§9.6・FR-6)。INV-3: 拍に乗ったかはここだけが決める。
# static の関数は拍と曲の位置と tick の換算(一番近い拍は、ちょうど真ん中なら後ろの拍。§10)。1 面に 1 つ作り、judge() で押しを判定する。
# 判定のずれは押した位置にだけ足す(INV-5)。1 つの拍に「良以上」は 1 回だけ(2 回目からは外れ)。
extends RefCounted

const B := preload("res://core/balance.gd")

var bpm: float
var song_offset_ms: int  # 曲のファイルの頭から最初の拍まで(面の json の offset_ms)
var judge_offset_ms: int  # 判定のずれ(FR-15)
var streak := 0  # 乗り続けた数(FR-6)
var _good_beats := {}  # 「良以上」を付けた拍の番号


func _init(bpm_: float, song_offset: int, judge_offset: int = 0) -> void:
	bpm = bpm_
	song_offset_ms = song_offset
	judge_offset_ms = judge_offset


static func period_ms(bpm_: float) -> float:
	return 60000.0 / bpm_


## 拍 k の位置(ms) = offset_ms + k × 60000 / bpm。
static func beat_ms(k: int, bpm_: float, offset_ms: int) -> float:
	return offset_ms + k * period_ms(bpm_)


## 曲の位置を拍の数に直す(0 拍目 = 最初の拍。小数つき)。
static func beat_pos(t_ms: float, bpm_: float, offset_ms: int) -> float:
	return (t_ms - offset_ms) / period_ms(bpm_)


## {index, diff_ms}。diff_ms = t − 一番近い拍(+ は遅れて押した)。2 つの拍のちょうど真ん中は後ろの拍に付ける(§10)。
static func nearest(t_ms: float, bpm_: float, offset_ms: int) -> Dictionary:
	var k := floori(beat_pos(t_ms, bpm_, offset_ms) + 0.5)
	return {"index": k, "diff_ms": t_ms - beat_ms(k, bpm_, offset_ms)}


## 曲の位置 → tick = floor((song_ms − offset_ms) × TICK_HZ / 1000)。前の tick より小さければ前の値のまま(§9.5)。
static func tick_at(song_ms: int, offset_ms: int, prev_tick: int) -> int:
	return maxi(prev_tick, floori(float(song_ms - offset_ms) * B.TICK_HZ / 1000.0))


## tick(0 = 最初の拍)の時に何拍目か(拍の頭の tick からその拍)。
static func beat_of_tick(t: int, bpm_: float) -> int:
	return floori(t * bpm_ / (60.0 * B.TICK_HZ) + 1e-9)


## 拍 k が始まる tick(その拍の時刻以後の最初の tick)。beat_of_tick と食い違わない。
static func tick_of_beat(k: int, bpm_: float) -> int:
	return ceili(k * 60.0 * B.TICK_HZ / bpm_ - 1e-9)


## tick の時の拍の位置(小数つき)。拍の輪の明るさに使う。
static func beat_pos_of_tick(t: int, bpm_: float) -> float:
	return t * bpm_ / (60.0 * B.TICK_HZ)


## 差(ms)から ぴったり・良・外れ(D-4)。
static func timing_of(diff_ms: float) -> String:
	var d := absf(diff_ms)
	if d <= B.PERFECT_MS:
		return "perfect"
	if d <= B.GOOD_MS:
		return "good"
	return "miss"


## 押した(song_ms は届いたフレームの曲の位置。D-2)。{timing, index, diff_ms, streak, broke}。
## broke = この押しで乗り続けた数が 0 に戻った(前が 1 以上だった)。
func judge(song_ms: int) -> Dictionary:
	var n := nearest(song_ms + judge_offset_ms, bpm, song_offset_ms)
	var k: int = n["index"]
	var t := timing_of(n["diff_ms"])
	if t != "miss" and _good_beats.has(k):  # 同じ拍の 2 回目からは外れ(§9.6)
		t = "miss"
	var broke := false
	if t == "miss":
		broke = break_streak()
	else:
		_good_beats[k] = true
		streak += 1
	return {"timing": t, "index": k, "diff_ms": n["diff_ms"], "streak": streak, "broke": broke}


## 乗り続けた数を 0 に戻す(外れ・被弾。FR-6)。前が 1 以上なら true。
func break_streak() -> bool:
	var was := streak
	streak = 0
	return was > 0
