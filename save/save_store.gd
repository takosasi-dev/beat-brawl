# 保存の読み書き(§9.12・共通 §3): user://save.json。区域の解放・面ごとの最高(評価とぴったり・良以上の割合)・判定のずれ・設定・キーの割り当て。
# 読めない・形が違う時は壊れた物を save.broken.json に退避し、新しい save.json で始める(§10)。書けなくても止めない。
# 写し元: parry-storm の save/save_store.gd(コミット 1c0a1b5)。面の記録を割合に、ずれを ms に、設定に曲の音量を足した。
extends RefCounted

const B := preload("res://core/balance.gd")

const PATH := "user://save.json"
const VERSION := 1
const GRADES := ["C", "B", "A", "S"]  # 後ろほど良い
const ACTIONS := ["move_left", "move_right", "jump", "light", "heavy", "dodge", "pause"]  # 割り当てを変えられる動作(§9.1)

var path: String
var data: Dictionary = {}
var broken := false  # 起動した時に読めず、退避して新しく始めた(タイトルに 1 行出す)
var write_failed := false


func _init(p_path: String = PATH) -> void:
	path = p_path
	load_data()


static func defaults() -> Dictionary:
	return {"version": VERSION, "areas_open": 1, "stages": {}, "offset_ms": 0,
		"settings": {"music": B.DEFAULT_MUSIC, "sfx": B.DEFAULT_SFX, "shake": "full", "flash": true}, "keymap": {}}


## 退避する先(save.json → save.broken.json)。
func broken_path() -> String:
	return path.get_base_dir().path_join(path.get_file().get_basename() + ".broken.json")


func load_data() -> void:
	data = defaults()
	broken = false
	if not FileAccess.file_exists(path):
		return
	var read: Variant = parse(FileAccess.get_file_as_string(path))
	if read != null:
		data = read
		return
	broken = true
	DirAccess.copy_absolute(path, broken_path())
	save_data()


## 判定のずれを範囲と刻みに直す(FR-15: −100〜+100 ms、5 ms 刻み)。
static func clamp_offset(ms: int) -> int:
	return clampi(int(snappedf(ms, B.OFFSET_STEP_MS)), B.OFFSET_MIN_MS, B.OFFSET_MAX_MS)


## 保存の文字を決まった形に直す。読めない・辞書でない・version が違う時は null。中の値が変な時は、その値だけ既定に戻す。
static func parse(text: String) -> Variant:
	var j := JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		return null
	var v: Dictionary = j.data
	if not _is_num(v.get("version")) or int(v["version"]) != VERSION:
		return null
	var out := defaults()
	if _is_num(v.get("areas_open")):
		out["areas_open"] = clampi(int(v["areas_open"]), 1, B.AREAS)
	if _is_num(v.get("offset_ms")):
		out["offset_ms"] = clamp_offset(int(v["offset_ms"]))
	var st: Variant = v.get("stages")
	if st is Dictionary:
		for id: Variant in st:
			var r: Variant = st[id]
			if id is String and r is Dictionary and r.get("grade") in GRADES and _is_num(r.get("perfect_rate")) and _is_num(r.get("good_rate")):
				out["stages"][id] = {"grade": r["grade"], "perfect_rate": clampf(float(r["perfect_rate"]), 0.0, 1.0),
					"good_rate": clampf(float(r["good_rate"]), 0.0, 1.0)}
	var se: Variant = v.get("settings")
	if se is Dictionary:
		for k: String in ["music", "sfx"]:
			if _is_num(se.get(k)):
				out["settings"][k] = clampf(float(se[k]), 0.0, 1.0)
		if se.get("shake") in B.SHAKE_LEVELS:
			out["settings"]["shake"] = se["shake"]
		if se.get("flash") is bool:
			out["settings"]["flash"] = se["flash"]
	var km: Variant = v.get("keymap")
	if km is Dictionary:
		for a: Variant in km:
			if a in ACTIONS and _is_num(km[a]) and int(km[a]) > 0:
				out["keymap"][a] = int(km[a])
	return out


static func _is_num(v: Variant) -> bool:
	return v is float or v is int


func save_data() -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	write_failed = f == null
	if f != null:
		f.store_string(JSON.stringify(data, "  ", false))
		f.close()
	return not write_failed


## a が b より良い記録か(評価が上、同じ評価ならぴったりの割合、同じなら良以上の割合が高い)。
static func better(a: Dictionary, b: Variant) -> bool:
	if not (b is Dictionary):
		return true
	var ga := GRADES.find(a["grade"])
	var gb := GRADES.find(b["grade"])
	if ga != gb:
		return ga > gb
	if not is_equal_approx(float(a["perfect_rate"]), float(b["perfect_rate"])):
		return float(a["perfect_rate"]) > float(b["perfect_rate"])
	return float(a["good_rate"]) > float(b["good_rate"]) + 1e-9


func best(stage_id: String) -> Variant:
	return data["stages"].get(stage_id, null)


## 評価が解放の閾値(UNLOCK_GRADE)以上か。
static func passes(grade: String) -> bool:
	return GRADES.find(grade) >= GRADES.find(B.UNLOCK_GRADE)


## 区域 area の i 番目(0 始まり。ids はその区域の面の id の並び、最後がボス)が開いているか。
## 区域が開いていれば 1 番目は開いている。2 番目からは、前の面の最高が UNLOCK_GRADE 以上なら開く(§1「評価で次が開く」)。
func stage_open(area: int, ids: Array, i: int) -> bool:
	if area > areas_open():
		return false
	if i == 0:
		return true
	var prev: Variant = best(ids[i - 1])
	return prev is Dictionary and passes(prev["grade"])


## 面が済んだ時に呼ぶ。最高なら置き換え、ボス面を UNLOCK_GRADE 以上で済ませたら次の区域を開ける(FR-16)。
## {prev, new_best, opened_area(開けた区域。無ければ 0)}
func record_stage(stage_id: String, area: int, is_boss: bool, grade: String, perfect_rate: float, good_rate: float) -> Dictionary:
	var prev: Variant = best(stage_id)
	var now := {"grade": grade, "perfect_rate": perfect_rate, "good_rate": good_rate}
	var out := {"prev": prev, "new_best": better(now, prev), "opened_area": 0}
	if out["new_best"]:
		data["stages"][stage_id] = now
	if is_boss and passes(grade) and area + 1 <= B.AREAS and areas_open() < area + 1:
		data["areas_open"] = area + 1
		out["opened_area"] = area + 1
	save_data()
	return out


func areas_open() -> int:
	return int(data["areas_open"])


func settings() -> Dictionary:
	return data["settings"]


## 設定を変えてすぐ書く(すぐ効かせるのは呼んだ側)。
func set_setting(key: String, value: Variant) -> void:
	data["settings"][key] = value
	save_data()


func offset() -> int:
	return int(data["offset_ms"])


func set_offset(ms: int) -> void:
	data["offset_ms"] = clamp_offset(ms)
	save_data()


## キーボードの割り当て(動作 → physical_keycode)。書いていない動作は初期のまま。
func keymap() -> Dictionary:
	return data["keymap"]


func set_key(action: String, keycode: int) -> void:
	if keycode <= 0:
		data["keymap"].erase(action)
	else:
		data["keymap"][action] = keycode
	save_data()


func reset_keys() -> void:
	data["keymap"] = {}
	save_data()
