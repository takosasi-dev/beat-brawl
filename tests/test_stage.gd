# 面の json の検査(§9.4・AC-2): 同梱の全部の面が、取り込んだ曲の長さと合わせて検査を通る。壊した面は通さない。
# 区域 1(Phase 3): 3 面とボス面がある・1 面 = 1 曲 2.5〜3.5 分(§1)・bot が全部の面を C でなく通す(倒し残しが無い)・ボス面でボスの型が全部出て倒せる。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")
const TW := preload("res://tests/test_world.gd")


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


func test_area1_three_stages_and_boss() -> bool:
	eq(Chart.area_ids(1), ["1-1", "1-2", "1-3", "1-b"], "区域 1 の面の並び")
	for id: String in Chart.area_ids(1):
		var st: Dictionary = Chart.load_stage(id)["stage"]
		ok(not st.is_empty(), "%s がある" % id)
		var sec := int(st["bars"]) * 4 * 60.0 / float(st["bpm"])
		ok(sec >= 150.0 and sec <= 210.0, "%s は 1 曲 2.5〜3.5 分(§1): %.1f 秒" % [id, sec])
	var boss: Dictionary = Chart.load_stage("1-b")["stage"]
	ok(boss["waves"].any(func(w: Dictionary) -> bool: return w["enemies"].any(func(e: Dictionary) -> bool: return e["kind"] == "boss_1")),
		"ボス面にボス 1")
	eq(Chart.area_ids(2).filter(func(id: String) -> bool: return Chart.exists(id)), [], "区域 2 はまだ無い(Phase 4)")
	return true


func test_first_stage_teaches_in_16_bars() -> bool:
	var st: Dictionary = Chart.load_stage("1-1")["stage"]
	var by := Chart.waves_by_beat(st)
	eq(by[0][0]["kind"], "dummy", "小節 1 は木の人形(§1)")
	eq(by[16][0]["kind"], "puncher", "小節 5 から殴る敵(§1)")
	eq(int(st["safe_until_bar"]), 8, "小節 8 までは当たっても体力が減らない(§1)")
	return true


func test_bot_clears_area1_without_c() -> bool:
	for id: String in Chart.area_ids(1):
		var rec := Bot.record(Chart.load_stage(id)["stage"])
		var res: Dictionary = rec["snapshot"]["result"]
		eq(rec["snapshot"]["state"], "ended", "%s を曲の終わりまで" % id)
		ok(res["all_down"], "%s で倒し残しが無い(全部倒せる並び)" % id)
		ok(res["grade"] != "C", "%s の評価 %s" % [id, res["grade"]])
	return true


func test_boss_stage_shows_every_phase_and_boss_falls() -> bool:
	var st: Dictionary = Chart.load_stage("1-b")["stage"]
	var rec := Bot.record(st)
	var evs: Array = rec["events"]
	var phases := {}
	var boss_id := -1
	for e: Dictionary in rec["snapshot"]["enemies"]:
		if e["kind"] == "boss_1":
			boss_id = e["id"]
	for e: Dictionary in evs:
		if e["type"] == "boss_phase":
			phases[e["phase"]] = true
	eq(phases.keys().size(), B.BOSS_PHASES.size(), "型が全部出る: %s" % [phases.keys()])
	ok(TW.of_type(evs, "jump").size() >= 1, "地鳴らしを跳んで越える")
	ok(TW.of_type(evs, "down").any(func(e: Dictionary) -> bool: return e["id"] == boss_id), "bot がボスを倒す")
	return true


func test_validate_rejects_bad_stages() -> bool:
	var good: Dictionary = Chart.load_stage("1-1")["stage"]
	var bars := int(good["bars"])
	var cases := {
		"version": func(d: Dictionary) -> void: d["version"] = 2,
		"bpm0": func(d: Dictionary) -> void: d["bpm"] = 0,
		"bpm_str": func(d: Dictionary) -> void: d["bpm"] = "120",
		"bpm_fast": func(d: Dictionary) -> void: d["bpm"] = B.MAX_BPM + 1.0,
		"bars": func(d: Dictionary) -> void: d["bars"] = 0,
		"offset": func(d: Dictionary) -> void: d["offset_ms"] = -5,
		"music": func(d: Dictionary) -> void: d["music"].erase("fever"),
		"bar0": func(d: Dictionary) -> void: d["waves"][0]["bar"] = 0,
		"bar_over": func(d: Dictionary) -> void: d["waves"][0]["bar"] = bars + 1,
		"bar_late": func(d: Dictionary) -> void: d["waves"][0]["bar"] = bars - B.LAST_WAVE_MARGIN_BARS + 1,
		"kind": func(d: Dictionary) -> void: d["waves"][0]["enemies"][0]["kind"] = "dragon",
		"x": func(d: Dictionary) -> void: d["waves"][0]["enemies"][0]["x"] = 5000,
		"waves": func(d: Dictionary) -> void: d.erase("waves"),
		"boss_no_phase": func(d: Dictionary) -> void: d["waves"][0]["enemies"][0]["kind"] = "boss_1",
		"phase_kind": func(d: Dictionary) -> void: d["boss_phases"] = [{"bar": 1, "phase": "dance"}],
		"phase_bar": func(d: Dictionary) -> void: d["boss_phases"] = [{"bar": bars + 1, "phase": "fist"}],
	}
	for name: String in cases:
		var d: Dictionary = good.duplicate(true)
		cases[name].call(d)
		ok(not Chart.validate(d).is_empty(), "検査が %s を通した" % name)
	var late: Dictionary = good.duplicate(true)
	late["waves"][0]["bar"] = bars - B.LAST_WAVE_MARGIN_BARS
	eq(Chart.validate(late), [], "曲の終わりの %d 小節前の波は通す" % B.LAST_WAVE_MARGIN_BARS)
	# 曲の長さ: 1 小節(120 BPM で 2000 ms)未満の差は通し、1 小節以上は落とす(§9.4・§10)
	var ms := bars * 2000.0
	eq(Chart.validate(good, ms), [], "曲の長さが合う")
	eq(Chart.validate(good, ms + 1900.0), [], "1 小節未満の差")
	ok(not Chart.validate(good, ms + 2000.0).is_empty(), "1 小節の差は落とす")
	ok(not Chart.validate(good, 64000.0).is_empty(), "32 小節の曲は落とす")
	eq(Chart.load_stage("9-9")["errors"].size(), 1, "無い面は読めないと返す(落ちない)")
	return true
