# タイミング合わせの試作(FR-14・R-1)。押した曲の位置ごとに一番近い拍との差を貯め、中央値・標準偏差・提案するずれを出す。
# 1 つの拍には最初の押しだけを数える(§9.6 と同じ考え)。写し元: parry-duel の core/calib.gd(コミット df8197f)の suggest の形。
# ずれの符号: 判定に使う位置 = song_ms + ずれ(§9.6)。だから提案は −中央値(同じ押し方に足すと、中央値が 0 の近くになる)。
extends RefCounted

const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")

var bpm: float
var song_offset_ms: int  # 曲のファイルの頭から最初の拍まで(面の json の offset_ms)
var judge_offset_ms: int  # 判定のずれ(押した位置にだけ足す。INV-5)
var diffs: Array = []  # 数えた押しの差(ms)
var _beats := {}  # 数えた拍の番号


func _init(bpm_: float, song_offset: int, judge_offset: int = 0) -> void:
	bpm = bpm_
	song_offset_ms = song_offset
	judge_offset_ms = judge_offset


## 押した。数えたら差(ms)、数えなければ null(最初の拍より前・同じ拍の 2 回目・測定済み)。
func press(song_ms: int) -> Variant:
	if done():
		return null
	var n := Beat.nearest(song_ms + judge_offset_ms, bpm, song_offset_ms)
	var k: int = n["index"]
	if k < 0 or _beats.has(k):
		return null
	_beats[k] = true
	diffs.append(n["diff_ms"])
	return n["diff_ms"]


func done() -> bool:
	return diffs.size() >= B.CALIB_PRESSES


## 中央値(偶数個なら真ん中の 2 つの平均)。空なら 0。
static func median(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s := a.duplicate()
	s.sort()
	@warning_ignore("integer_division")
	var m := s.size() / 2
	return float(s[m]) if s.size() % 2 == 1 else (float(s[m - 1]) + float(s[m])) / 2.0


## 母標準偏差(n で割る)。空なら 0。
static func stddev(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var mean := 0.0
	for v: float in a:
		mean += v
	mean /= a.size()
	var sq := 0.0
	for v: float in a:
		sq += (v - mean) * (v - mean)
	return sqrt(sq / a.size())


## 提案するずれ(ms): −中央値を 5 ms 刻みに丸め、−100〜+100 に切り詰める(FR-15)。押しが CALIB_MIN_VALID 未満なら null。
static func suggest(a: Array) -> Variant:
	if a.size() < B.CALIB_MIN_VALID:
		return null
	var v := int(snappedf(-median(a), B.OFFSET_STEP_MS))
	return clampi(v, B.OFFSET_MIN_MS, B.OFFSET_MAX_MS)
