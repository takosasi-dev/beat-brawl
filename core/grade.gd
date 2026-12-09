# 評価(§9.10・FR-16): C = 倒し残しがある(決定 2026-12-05)か立っていない、S = ぴったりの割合 ≥ S_PERFECT_RATE かつ被弾 ≤ 1、
# A = 良以上の割合 ≥ A_GOOD_RATE、B = それ以外(最後まで立っていて全部倒した)。割合の分母は判定した押しの数(空振りも数える)。
# 押していなければ割合は 0。体力 0 は面のやり直しなので、面の終わりの評価に出る C は倒し残しの時。
extends RefCounted

const B := preload("res://core/balance.gd")


static func rate(n: int, judged: int) -> float:
	return float(n) / judged if judged > 0 else 0.0


static func of(perfect: int, good: int, judged: int, hurts: int, all_down: bool, standing: bool) -> String:
	if not standing or not all_down:
		return "C"
	if rate(perfect, judged) >= B.S_PERFECT_RATE and hurts <= 1:
		return "S"
	if rate(perfect + good, judged) >= B.A_GOOD_RATE:
		return "A"
	return "B"
