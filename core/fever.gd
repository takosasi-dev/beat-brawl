# フィーバー(D-6・FR-9): 入っていない間に拍に乗った数が FEVER_STREAK に届くと、次の小節の頭から FEVER_BARS 小節の間フィーバー。
# 入る・終わるは小節の頭だけ(曲の fever の層の切り替えと同じ時)。途中で外れても終わらない。終わった後は、また 0 から貯める。
# 届いた後・小節の頭の前に外れても、届いた分は消えない(次の頭で入る)。技の強さ(FEVER_MUL)を掛けるのは world。
extends RefCounted

const B := preload("res://core/balance.gd")

var active := false
var bars_left := 0  # 終わる小節の頭までの残り(入った小節を含む)
var charge := 0  # 入っていない間に乗った数(外れ・被弾で 0)
var pending := false  # 届いた。次の小節の頭で入る


func on_streak() -> void:
	if active or pending:
		return
	charge += 1
	pending = charge >= B.FEVER_STREAK


func on_break() -> void:
	charge = 0


## 小節 bar の頭。起きた事(fever_start・fever_end)を events に足す。
func on_bar(bar: int, events: Array) -> void:
	if active:
		bars_left -= 1
		if bars_left <= 0:
			active = false
			events.append({"type": "fever_end", "bar": bar})
	elif pending:
		pending = false
		active = true
		bars_left = B.FEVER_BARS
		charge = 0
		events.append({"type": "fever_start", "bar": bar})
