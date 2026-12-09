# 面の json(§9.4)を読み、検査する。面は data/stages/<id>/<id>.json(曲の層は同じフォルダ)。読めない・検査に落ちた面は使わない(§10)。
# 曲の長さ(ms)は ui が読み込んだ曲から渡す(core は曲を読まない)。渡さなければ曲の長さの検査だけ飛ばす。
# waves_by_beat は「何拍目に何が出るか」(小節 n の頭 = 拍 (n − 1) × 4)。
extends RefCounted

const Beat := preload("res://core/beat.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")
const B := preload("res://core/balance.gd")

const DIR := "res://data/stages"


static func path_of(id: String) -> String:
	return DIR.path_join(id).path_join(id + ".json")


## 区域 area の面の id の並び(普通の面 STAGES_PER_AREA とボス面 <区域>-b)。無い面も含む(区域選択がまだ無いと出す)。
static func area_ids(area: int) -> Array:
	var out: Array = []
	for n in range(1, B.STAGES_PER_AREA + 1):
		out.append("%d-%d" % [area, n])
	out.append("%d-b" % area)
	return out


static func exists(id: String) -> bool:
	return FileAccess.file_exists(path_of(id))


## data/stages の下の面の id(フォルダの名前)。名前の順。
static func list_ids() -> Array:
	var out: Array = []
	for d: String in DirAccess.get_directories_at(DIR):
		if FileAccess.file_exists(path_of(d)):
			out.append(d)
	out.sort()
	return out


## {stage, errors}。errors が空でなければ stage は使わない。
static func load_stage(id: String, song_ms: float = -1.0) -> Dictionary:
	var path := path_of(id)
	if not FileAccess.file_exists(path):
		return {"stage": {}, "errors": ["%s が無い" % path]}
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(doc) != TYPE_DICTIONARY:
		return {"stage": {}, "errors": ["%s を json として読めない" % path]}
	var errors := validate(doc, song_ms)
	return {"stage": doc if errors.is_empty() else {}, "errors": errors}


static func _is_int(v: Variant) -> bool:
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and float(v) == floorf(float(v))


static func _is_num(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


## 検査(§9.4): 版・bpm が正・bars・offset_ms・曲の 2 層の名前・safe_until_bar・wave の bar が 1〜bars・敵の種類がある・敵の x が面の中
## (twin の 2 体目は x を面の左右で写すので、x が面の中なら 2 体目も面の中)。
## song_ms ≥ 0 なら、曲の長さ ÷ 1 小節の長さ と bars の差が 1 小節未満。
static func validate(doc: Dictionary, song_ms: float = -1.0) -> Array:
	var errors: Array = []
	if int(doc.get("version", 0)) != 1:
		errors.append("version が 1 でない")
	if typeof(doc.get("id")) != TYPE_STRING:
		errors.append("id が無い")
	var bpm: Variant = doc.get("bpm")
	if not _is_num(bpm) or float(bpm) <= 0.0:
		errors.append("bpm が正の数でない")
		return errors
	if float(bpm) > B.MAX_BPM:
		errors.append("bpm %s が上限 %s より速い" % [bpm, B.MAX_BPM])
	var bars: Variant = doc.get("bars")
	if not _is_int(bars) or int(bars) <= 0:
		errors.append("bars が正の整数でない")
		return errors
	var offset: Variant = doc.get("offset_ms")
	if not _is_int(offset) or int(offset) < 0:
		errors.append("offset_ms が 0 以上の整数でない")
		return errors
	var music: Variant = doc.get("music")
	if typeof(music) != TYPE_DICTIONARY or typeof(music.get("base")) != TYPE_STRING or typeof(music.get("fever")) != TYPE_STRING:
		errors.append("music の base・fever が無い")
	if song_ms >= 0.0:
		var bar_ms := 4.0 * Beat.period_ms(float(bpm))
		var got := (song_ms - int(offset)) / bar_ms
		if absf(got - int(bars)) >= 1.0:
			errors.append("bars %d が曲の長さ(%.2f 小節)と合わない" % [int(bars), got])
	var safe: Variant = doc.get("safe_until_bar", 0)  # 任意: この小節までは被弾で体力が減らない(最初の面の §1)
	if not _is_int(safe) or int(safe) < 0 or int(safe) > int(bars):
		errors.append("safe_until_bar が 0〜%d の整数でない" % int(bars))
	var waves: Variant = doc.get("waves")
	if typeof(waves) != TYPE_ARRAY:
		errors.append("waves が無い")
		return errors
	var last := int(bars) - B.LAST_WAVE_MARGIN_BARS  # 最後の波の後に倒す時間を残す
	var boss_bar := 0
	var boss := ""
	for w: Variant in waves:
		if typeof(w) != TYPE_DICTIONARY or not _is_int(w.get("bar")) or typeof(w.get("enemies")) != TYPE_ARRAY:
			errors.append("wave の形が違う: %s" % [w])
			continue
		var bar := int(w["bar"])
		if bar < 1 or bar > last:
			errors.append("wave の bar %d が 1〜%d の外(曲の終わりの %d 小節前まで)" % [bar, last, B.LAST_WAVE_MARGIN_BARS])
		for en: Variant in w["enemies"]:
			if typeof(en) != TYPE_DICTIONARY or not str(en.get("kind")) in EnemyKinds.KINDS:
				errors.append("知らない敵: %s" % [en])
			elif not _is_num(en.get("x")) or float(en["x"]) < B.STAGE_MIN_X or float(en["x"]) > B.STAGE_MAX_X:
				errors.append("敵の x が面の外: %s" % [en])
			elif EnemyKinds.is_boss(en["kind"]):
				if boss_bar == 0:
					boss_bar = bar
					boss = en["kind"]
				elif en["kind"] != boss:
					errors.append("1 つの面にボスは 1 種類: %s と %s" % [boss, en["kind"]])
	# ボスの型の切り替え(任意。ボスが居れば要る): [{bar, phase}]。最初の切り替えはボスが出る小節以前。型はそのボスの型(B.BOSS_PHASES)
	var phases: Variant = doc.get("boss_phases", [])
	if typeof(phases) != TYPE_ARRAY:
		errors.append("boss_phases が配列でない")
		return errors
	var allowed: Array = B.BOSS_PHASES[boss] if boss != "" else B.BOSS_FORMS
	var first := 1000000
	for p: Variant in phases:
		if typeof(p) != TYPE_DICTIONARY or not _is_int(p.get("bar")) or int(p["bar"]) < 1 or int(p["bar"]) > int(bars) \
				or not str(p.get("phase")) in allowed:
			errors.append("boss_phases の形が違う: %s" % [p])
		else:
			first = mini(first, int(p["bar"]))
	if boss_bar > 0 and first > boss_bar:
		errors.append("ボスが出る小節 %d までに boss_phases の型が無い" % boss_bar)
	return errors


## {拍の番号: [敵, ...]}。同じ小節の wave は 1 つにまとめる。
static func waves_by_beat(doc: Dictionary) -> Dictionary:
	var out := {}
	for w: Dictionary in doc["waves"]:
		var b := (int(w["bar"]) - 1) * 4
		if not out.has(b):
			out[b] = []
		out[b].append_array(w["enemies"])
	return out
