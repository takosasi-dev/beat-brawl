# 拍の位置と曲の位置の計算(仕様書 §9.5・§9.6)。拍に乗ったかの判定(良・ぴったり)は Phase 1 でここに足す(INV-3: ここだけが決める)。
# Phase 0 にあるのは、一番近い拍との差(ちょうど真ん中は後ろの拍。§10)と、曲の位置 → tick(戻らない)だけ。
extends RefCounted

const B := preload("res://core/balance.gd")


static func period_ms(bpm: float) -> float:
	return 60000.0 / bpm


## 拍 k の位置(ms) = offset_ms + k × 60000 / bpm。
static func beat_ms(k: int, bpm: float, offset_ms: int) -> float:
	return offset_ms + k * period_ms(bpm)


## 曲の位置を拍の数に直す(0 拍目 = 最初の拍。小数つき)。
static func beat_pos(t_ms: float, bpm: float, offset_ms: int) -> float:
	return (t_ms - offset_ms) / period_ms(bpm)


## {index, diff_ms}。diff_ms = t − 一番近い拍(+ は遅れて押した)。2 つの拍のちょうど真ん中は後ろの拍に付ける(§10)。
static func nearest(t_ms: float, bpm: float, offset_ms: int) -> Dictionary:
	var k := floori(beat_pos(t_ms, bpm, offset_ms) + 0.5)
	return {"index": k, "diff_ms": t_ms - beat_ms(k, bpm, offset_ms)}


## 曲の位置 → tick = floor((song_ms − offset_ms) × TICK_HZ / 1000)。前の tick より小さければ前の値のまま(§9.5)。
static func tick_at(song_ms: int, offset_ms: int, prev_tick: int) -> int:
	return maxi(prev_tick, floori(float(song_ms - offset_ms) * B.TICK_HZ / 1000.0))
