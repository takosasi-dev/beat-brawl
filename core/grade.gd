# 評価(§9.10・FR-16): S = ぴったりの割合 ≥ S_PERFECT_RATE かつ被弾 ≤ 1 かつ敵を全部倒した、A = 良以上の割合 ≥ A_GOOD_RATE、B = 最後まで立っていた。
# 割合の分母は判定した押しの数(弱い殴り・強い殴り・避ける。空振りも数える)。押していなければ割合は 0。
# C は §9.10 に定義が無い。体力 0(立っていない)を C にした(体力 0 は面のやり直しなので、面の終わりの評価には出ない。依頼者に確かめる)。
extends RefCounted

const B := preload("res://core/balance.gd")


static func rate(n: int, judged: int) -> float:
	return float(n) / judged if judged > 0 else 0.0


static func of(perfect: int, good: int, judged: int, hurts: int, all_down: bool, standing: bool) -> String:
	if not standing:
		return "C"
	if rate(perfect, judged) >= B.S_PERFECT_RATE and hurts <= 1 and all_down:
		return "S"
	if rate(perfect + good, judged) >= B.A_GOOD_RATE:
		return "A"
	return "B"
