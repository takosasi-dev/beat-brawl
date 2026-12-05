# 面の json の検査(§9.4・AC-2): 同梱の全部の面が、取り込んだ曲の長さと合わせて検査を通る。壊した面は通さない。
extends "res://tests/suite.gd"

const Chart := preload("res://core/chart.gd")


## 面のフォルダの base の曲の長さ(ms)。読めなければ -1。
static func song_ms_of(id: String, doc: Dictionary) -> float:
	var path := Chart.path_of(id).get_base_dir().path_join(str(doc["music"]["base"]))
	var s := load(path) as AudioStream if ResourceLoader.exists(path) else null
	return s.get_length() * 1000.0 if s != null else -1.0


func test_ac2_all_stages_valid() -> bool:
	var ids := Chart.list_ids()
	ok("1-1" in ids, "最初の面 1-1 がある")
	for id: String in ids:
		var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chart.path_of(id)))
		var ms := song_ms_of(id, raw)
		ok(ms > 0.0, "%s の曲を読める" % id)
		var r := Chart.load_stage(id, ms)
		eq(r["errors"], [], "%s の検査" % id)
		eq(raw["id"], id, "%s の id とフォルダの名前" % id)
	return true


func test_first_stage_is_16_bars_with_dummy_then_puncher() -> bool:
	var st: Dictionary = Chart.load_stage("1-1")["stage"]
	eq(int(st["bars"]), 16, "最初の面の 16 小節(§12 の Phase 1)")
	var by := Chart.waves_by_beat(st)
	eq(by[0][0]["kind"], "dummy", "小節 1 は木の人形(§1)")
	eq(by[16][0]["kind"], "puncher", "小節 5 から殴る敵(§1)")
	return true


func test_validate_rejects_bad_stages() -> bool:
	var good: Dictionary = Chart.load_stage("1-1")["stage"]
	var cases := {
		"version": func(d: Dictionary) -> void: d["version"] = 2,
		"bpm0": func(d: Dictionary) -> void: d["bpm"] = 0,
		"bpm_str": func(d: Dictionary) -> void: d["bpm"] = "120",
		"bars": func(d: Dictionary) -> void: d["bars"] = 0,
		"offset": func(d: Dictionary) -> void: d["offset_ms"] = -5,
		"music": func(d: Dictionary) -> void: d["music"].erase("fever"),
		"bar0": func(d: Dictionary) -> void: d["waves"][0]["bar"] = 0,
		"bar_over": func(d: Dictionary) -> void: d["waves"][0]["bar"] = 17,
		"kind": func(d: Dictionary) -> void: d["waves"][0]["enemies"][0]["kind"] = "dragon",
		"x": func(d: Dictionary) -> void: d["waves"][0]["enemies"][0]["x"] = 5000,
		"waves": func(d: Dictionary) -> void: d.erase("waves"),
	}
	for name: String in cases:
		var d: Dictionary = good.duplicate(true)
		cases[name].call(d)
		ok(not Chart.validate(d).is_empty(), "検査が %s を通した" % name)
	# 曲の長さ: 16 小節 = 32000 ms。1 小節(2000 ms)未満の差は通し、1 小節以上は落とす(§9.4・§10)
	eq(Chart.validate(good, 32000.0), [], "曲の長さが合う")
	eq(Chart.validate(good, 33900.0), [], "1 小節未満の差")
	ok(not Chart.validate(good, 34000.0).is_empty(), "1 小節の差は落とす")
	ok(not Chart.validate(good, 64000.0).is_empty(), "32 小節の曲は落とす")
	eq(Chart.load_stage("9-9")["errors"].size(), 1, "無い面は読めないと返す(落ちない)")
	return true
