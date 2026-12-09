# 本番の曲(面の json に "song" の台本がある面。tools/gen_beat.py --stage が作る)のテスト: 拍の表(面の json の bpm・offset_ms)と曲の WAV がずれない。
# base の層は全部の拍の頭に打音(キック)の立ち上がりがあり、fever の層は 2・4 拍に打音がある。拍の表を 1/4 拍ずらすと外れる(見ている事の確かめ)。
# 長さは bars × 4 拍と 1 ms 以内・2 層は同じサンプル数・曲の頭と尻の振幅は 0 近く(切りっぱなしにしない)。
extends "res://tests/suite.gd"

const Beat := preload("res://core/beat.gd")
const Chart := preload("res://core/chart.gd")

const ONSET_MS := 20.0  # 立ち上がりを見る前後の窓(キックの低い音(50 Hz 前後)の 1 周期。短いと、伸ばしたベースとのうなりを立ち上がりと見る)
const SEARCH_MS := 25.0  # 拍の頭のこの前後で、一番強い立ち上がりを探す
# 一番強い立ち上がりと拍の頭の差の許し。台本はキックを拍の頭のサンプルちょうどに置く。測ると大半は 0.5 ms 以内、間奏で全音のベースが
# キックの低い音と近い所だけ 5 ms 弱後ろに出る(3-3)。判定の窓(ぴったり 40 ms)よりずっと小さい
const TOLERANCE_MS := 6.0
const ONSET_RISE := 1.5  # 立ち上がりと見るのは、後ろの窓が前の窓のこの倍以上の時(打音の無い所で、たまたま差が一番の所を拾わない)
const EDGE := 0.01  # 頭と尻の振幅(最大 1)


## {rate, data(PCM の PackedByteArray), samples}。16 bit モノラルの WAV でなければ空。
static func read_wav(path: String) -> Dictionary:
	var d := FileAccess.get_file_as_bytes(path)
	if d.size() < 12 or d.slice(0, 4).get_string_from_ascii() != "RIFF":
		return {}
	var out := {}
	var p := 12
	while p + 8 <= d.size():
		var id := d.slice(p, p + 4).get_string_from_ascii()
		var size := d.decode_u32(p + 4)
		if id == "fmt " and (d.decode_u16(p + 10) != 1 or d.decode_u16(p + 22) != 16):
			return {}
		if id == "fmt ":
			out["rate"] = d.decode_u32(p + 12)
		elif id == "data":
			out["data"] = d.slice(p + 8, p + 8 + size)
			out["samples"] = size / 2
		p += 8 + size + (size % 2)
	return out if out.size() == 3 else {}


## サンプル i の値(−1〜1)。外は 0。
static func _at(w: Dictionary, i: int) -> float:
	return w["data"].decode_s16(2 * i) / 32768.0 if i >= 0 and i < w["samples"] else 0.0


## 拍 k の頭(サンプル)の前後 SEARCH_MS で、「後ろの窓の大きさ − 前の窓の大きさ」が一番大きい所と頭の差(ms)。
static func onset_error_ms(w: Dictionary, center: int) -> float:
	var rate: int = w["rate"]
	var win := int(ONSET_MS * rate / 1000.0)
	var search := int(SEARCH_MS * rate / 1000.0)
	var lo := center - search - win
	var acc := PackedFloat64Array()  # |x| の累積(lo から)
	acc.resize(2 * search + 2 * win + 2)
	var s := 0.0
	for i in acc.size() - 1:
		s += absf(_at(w, lo + i))
		acc[i + 1] = s
	var best := -INF
	var best_at := center
	var rise := false
	var step := maxi(1, int(rate / 2000.0))  # 0.5 ms 刻み
	for p in range(center - search, center + search + 1, step):
		var j := p - lo
		var after := acc[j + win] - acc[j]
		var before := acc[j] - acc[j - win]
		if after - before > best:
			best = after - before
			best_at = p
			rise = after >= ONSET_RISE * before and after > 0.0
	return (best_at - center) * 1000.0 / rate if rise else INF


## 拍の表(bpm・offset_ms)の拍 k = first, first + every, … のうち、立ち上がりが TOLERANCE_MS より離れている拍の数と、見た数。
static func misaligned(w: Dictionary, bpm: float, offset_ms: float, beats: int, first: int, every: int) -> Array:
	var bad := 0
	var seen := 0
	var where: Array = []  # 外れた拍と差(最初の 5 つ。失敗の説明に出す)
	for k in range(first, beats, every):
		var center := roundi((offset_ms + Beat.beat_ms(k, bpm, 0)) * w["rate"] / 1000.0)
		seen += 1
		var err := onset_error_ms(w, center)
		if absf(err) > TOLERANCE_MS:
			bad += 1
			if where.size() < 5:
				where.append("拍 %d: %+.1f ms" % [k, err])
	return [bad, seen, where]


static func song_ids() -> Array:
	return Chart.list_ids().filter(func(id: String) -> bool: return Chart.load_stage(id)["stage"].has("song"))


func test_songs_follow_the_beat_table() -> bool:
	var ids := song_ids()
	# 区域 2〜4 の面に曲の台本があることは test_stage の AC-10 が見る
	for id: String in ids:
		var st: Dictionary = Chart.load_stage(id)["stage"]
		var dir := Chart.path_of(id).get_base_dir()
		var bpm := float(st["bpm"])
		var beats := int(st["bars"]) * 4
		var base := read_wav(dir.path_join(st["music"]["base"]))
		var fever := read_wav(dir.path_join(st["music"]["fever"]))
		ok(not base.is_empty() and not fever.is_empty(), "%s の 2 層を 16 bit モノラルの WAV として読める" % id)
		if base.is_empty() or fever.is_empty():
			continue
		var want_ms := beats * Beat.period_ms(bpm)
		ok(absf(base["samples"] * 1000.0 / base["rate"] - want_ms) <= 1.0, "%s の長さ(bars × 4 拍と 1 ms 以内)" % id)
		eq(fever["samples"], base["samples"], "%s の 2 層のサンプル数" % id)
		eq(misaligned(base, bpm, st["offset_ms"], beats, 0, 1), [0, beats, []], "%s: base の全部の拍の頭に打音" % id)
		eq(misaligned(fever, bpm, st["offset_ms"], beats, 1, 2), [0, beats / 2, []], "%s: fever の 2・4 拍の頭に打音" % id)
		# 1/4 拍ずらした表は大半が外れる(全部でないのは、低いベースとキックの音が近い所で、うなりの山を立ち上がりと見るため。2-2 で 2 割弱)
		var shifted := misaligned(base, bpm, float(st["offset_ms"]) + Beat.period_ms(bpm) / 4.0, beats, 0, 4)
		ok(shifted[0] >= shifted[1] * 0.7, "%s: 拍の表を 1/4 拍ずらすと外れる(%d / %d)" % [id, shifted[0], shifted[1]])
		var drift := misaligned(base, bpm * 1.002, st["offset_ms"], beats, 0, 4)  # 速さが 0.2% 違うと曲の後ろほどずれる
		ok(drift[0] >= drift[1] * 0.75, "%s: 速さが 0.2%% 違う表は外れる(%d / %d)" % [id, drift[0], drift[1]])
		for w: Dictionary in [base, fever]:
			ok(absf(_at(w, 0)) <= EDGE and absf(_at(w, w["samples"] - 1)) <= EDGE, "%s: 曲の頭と尻が 0 近く" % id)
	return true
