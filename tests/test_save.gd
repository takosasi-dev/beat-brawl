# 保存のテスト(save/save_store.gd): 無い時は既定・壊れた save.json は save.broken.json に退避して新しく始める(共通 §3・§10)・
# 面の最高は評価が上か、同じ評価で割合が高い時だけ置き換える・前の面が B 以上で次の面が開く・ボスで次の区域が開く(FR-16)・
# 設定と割り当てとずれが読み直しても残る。写し元: parry-storm の tests/test_save.gd(コミット 1c0a1b5)。
extends "res://tests/suite.gd"

const B := preload("res://core/balance.gd")
const Save := preload("res://save/save_store.gd")

const PATH := "user://test_save.json"
const IDS := ["1-1", "1-2", "1-3", "1-b"]


func _clean() -> void:
	for p: String in [PATH, "user://test_save.broken.json"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _write(text: String) -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func test_missing_file_starts_with_defaults() -> bool:
	_clean()
	var s := Save.new(PATH)
	eq(s.data, Save.defaults(), "既定")
	ok(not s.broken, "壊れていない")
	ok(not FileAccess.file_exists(PATH), "読むだけでは書かない")
	_clean()
	return true


func test_broken_save_is_moved_aside_and_new_one_starts() -> bool:
	for text: String in ["{ これは json でない", "[1, 2]", "{\"version\": 99, \"areas_open\": 4}", ""]:
		_clean()
		_write(text)
		var s := Save.new(PATH)
		ok(s.broken, "壊れていると分かる: %s" % text)
		eq(s.broken_path(), "user://test_save.broken.json", "退避先の名前")
		ok(FileAccess.file_exists(s.broken_path()), "save.broken.json ができる")
		eq(FileAccess.get_file_as_string(s.broken_path()), text, "退避した物は元のまま")
		eq(Save.parse(FileAccess.get_file_as_string(PATH)), Save.defaults(), "新しい save.json は既定の形で読める")
		eq(s.areas_open(), 1, "新しく始まる")
	_clean()
	return true


func test_bad_values_fall_back_one_by_one() -> bool:
	_clean()
	_write(JSON.stringify({"version": 1, "areas_open": 9, "offset_ms": -77,
		"stages": {"1-1": {"grade": "Z", "perfect_rate": 0.5, "good_rate": 0.5}, "1-2": {"grade": "A", "perfect_rate": 2.0, "good_rate": 0.8}},
		"settings": {"music": -1, "sfx": 3, "shake": "big", "flash": "yes"}, "keymap": {"jump": 75, "dance": 70, "light": -1}}))
	var s := Save.new(PATH)
	ok(not s.broken, "形は読める")
	eq(s.areas_open(), B.AREAS, "区域は上限まで")
	eq(s.offset(), -75, "ずれは 5 ms 刻みに")
	eq(s.data["stages"], {"1-2": {"grade": "A", "perfect_rate": 1.0, "good_rate": 0.8}}, "知らない評価は捨て、割合は 0〜1 に切る")
	eq(s.settings(), {"music": 0.0, "sfx": 1.0, "shake": "full", "flash": true}, "変な設定は既定に戻す(音量は切る)")
	eq(s.keymap(), {"jump": 75}, "知らない動作と変な値は捨てる")
	_clean()
	return true


func test_best_record_rules() -> bool:
	_clean()
	var s := Save.new(PATH)
	var r := s.record_stage("1-1", 1, false, "B", 0.3, 0.6)
	ok(r["new_best"] and r["prev"] == null, "初めては最高")
	ok(s.record_stage("1-1", 1, false, "A", 0.1, 0.7)["new_best"], "評価が上なら割合が低くても最高")
	ok(not s.record_stage("1-1", 1, false, "C", 0.9, 0.9)["new_best"], "評価が下なら違う")
	ok(not s.record_stage("1-1", 1, false, "A", 0.1, 0.7)["new_best"], "同じは違う")
	ok(s.record_stage("1-1", 1, false, "A", 0.2, 0.7)["new_best"], "同じ評価でぴったりが多ければ最高")
	ok(s.record_stage("1-1", 1, false, "A", 0.2, 0.8)["new_best"], "ぴったりが同じで良以上が多ければ最高")
	eq(Save.new(PATH).best("1-1"), {"grade": "A", "perfect_rate": 0.2, "good_rate": 0.8}, "読み直しても残る")
	eq(r["opened_area"], 0, "普通の面では区域は開かない")
	_clean()
	return true


func test_stages_open_in_order_by_grade() -> bool:
	_clean()
	var s := Save.new(PATH)
	eq(IDS.map(func(id: String) -> bool: return s.stage_open(1, IDS, IDS.find(id))), [true, false, false, false], "最初は 1-1 だけ")
	s.record_stage("1-1", 1, false, "C", 0.0, 0.0)
	ok(not s.stage_open(1, IDS, 1), "C では次が開かない")
	s.record_stage("1-1", 1, false, B.UNLOCK_GRADE, 0.0, 0.0)
	ok(s.stage_open(1, IDS, 1), "%s で次が開く" % B.UNLOCK_GRADE)
	ok(not s.stage_open(2, ["2-1"], 0), "区域 2 はまだ")
	_clean()
	return true


func test_boss_opens_next_area_once() -> bool:
	_clean()
	var s := Save.new(PATH)
	eq(s.record_stage("1-b", 1, true, "C", 0.5, 0.5)["opened_area"], 0, "ボスを C では開かない")
	eq(s.record_stage("1-b", 1, true, "A", 0.5, 0.8)["opened_area"], 2, "ボス 1 で区域 2")
	eq(s.record_stage("1-b", 1, true, "S", 0.9, 0.9)["opened_area"], 0, "2 回目は開けない")
	eq(Save.new(PATH).areas_open(), 2, "読み直しても開いている")
	ok(s.stage_open(2, ["2-1"], 0), "区域 2 の 1 面目が開く")
	eq(s.record_stage("4-b", 4, true, "A", 0.5, 0.8)["opened_area"], 0, "区域 4 の先は無い")
	_clean()
	return true


func test_settings_offset_and_keys_persist() -> bool:
	_clean()
	var s := Save.new(PATH)
	s.set_setting("shake", "0")
	s.set_setting("flash", false)
	s.set_setting("music", 0.0)
	s.set_setting("sfx", 0.3)
	s.set_offset(-35)
	s.set_key("light", KEY_U)
	var t := Save.new(PATH)
	eq(t.settings(), {"music": 0.0, "sfx": 0.3, "shake": "0", "flash": false}, "設定が残る")
	eq(t.offset(), -35, "ずれが残る")
	eq(t.keymap(), {"light": KEY_U}, "割り当てが残る")
	t.set_offset(999)
	eq(t.offset(), B.OFFSET_MAX_MS, "ずれは範囲に切る")
	t.set_offset(12)
	eq(t.offset(), 10, "5 ms 刻み(FR-15)")
	t.reset_keys()
	eq(Save.new(PATH).keymap(), {}, "初期に戻す")
	_clean()
	return true
