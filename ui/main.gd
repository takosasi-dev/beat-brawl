# 画面の切り替え(§2): タイトル → 区域選択 → 面 → 結果、面の上の一時停止、設定(タイミング合わせ・キーの割り当て)。
# 土台の画面(screen)の上に重ねる画面(stack)を積む。積むと下の画面は止めて隠す(一時停止の下の面は見せる)。保存を持ち、設定をすぐ効かせる
# (音量・揺れ・白い光・判定のずれ・キー)。窓から離れた・パッドが抜けた時は面を自動で止める(FR-17)。--smoke は ui/smoke.gd、--stage=<id> はその面から始める。
extends Node2D

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")
const Save := preload("res://save/save_store.gd")
const Sprites := preload("res://ui/sprites.gd")
const Kit := preload("res://ui/kit.gd")
const StageView := preload("res://ui/stage_view.gd")
const Title := preload("res://ui/title.gd")
const AreaSelect := preload("res://ui/area_select.gd")
const Result := preload("res://ui/result.gd")
const Pause := preload("res://ui/pause.gd")
const Settings := preload("res://ui/settings.gd")
const CalibView := preload("res://ui/calib_view.gd")
const KeysView := preload("res://ui/keys_view.gd")
const Smoke := preload("res://ui/smoke.gd")

const SMOKE_SAVE := "user://smoke_save.json"  # --smoke は手元の保存に触らない(毎回消して決まった状態から)
const BUSES := ["Music", "SFX"]  # 曲と効果音の音量の母線(audio/music.gd・audio/sfx.gd が使う)
# キーボードとゲームパッドの初期の割り当て(§9.1)。[キー, ボタン, 軸, 軸の向き]
const BINDINGS := {
	"move_left": [KEY_A, JOY_BUTTON_DPAD_LEFT, JOY_AXIS_LEFT_X, -1.0],
	"move_right": [KEY_D, JOY_BUTTON_DPAD_RIGHT, JOY_AXIS_LEFT_X, 1.0],
	"jump": [KEY_SPACE, JOY_BUTTON_A, -1, 0.0],
	"light": [KEY_J, JOY_BUTTON_X, -1, 0.0],
	"heavy": [KEY_K, JOY_BUTTON_Y, -1, 0.0],
	"dodge": [KEY_L, JOY_BUTTON_B, -1, 0.0],
	"pause": [KEY_ESCAPE, JOY_BUTTON_START, -1, 0.0],
}

var save_path := Save.PATH  # テストは別の置き場を入れてから足す
var save: Save
var sheet: Dictionary = {}
var screen: Node = null  # 土台の画面
var stack: Array = []  # 重ねた画面(上が後ろ)
var stage_view: Node2D = null  # 今の面(土台が面の時だけ)
var stage_id := ""
var bot_play := false  # 真なら、次に始める面は bot の記録の入力を流す(--smoke)
var no_audio := false  # 曲の位置が進まなかった(タイトルに出す)


static func register_inputs() -> void:
	for action: String in BINDINGS:
		if InputMap.has_action(action):  # light・jump は project.godot にある
			continue
		var b: Array = BINDINGS[action]
		InputMap.add_action(action, 0.5)
		var key := InputEventKey.new()
		key.physical_keycode = b[0]
		InputMap.action_add_event(action, key)
		var pad := InputEventJoypadButton.new()
		pad.button_index = b[1]
		InputMap.action_add_event(action, pad)
		if int(b[2]) >= 0:
			var axis := InputEventJoypadMotion.new()
			axis.axis = b[2]
			axis.axis_value = b[3]
			InputMap.action_add_event(action, axis)


## 曲と効果音の母線を作る(無ければ)。Master に流す。
static func ensure_buses() -> void:
	for name: String in BUSES:
		if AudioServer.get_bus_index(name) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, name)
			AudioServer.set_bus_send(i, "Master")


## 起動引数の面(--stage=<id>)。無ければ空(タイトルから)。
static func stage_from_args(args: Array) -> String:
	for a: String in args:
		if a.begins_with("--stage="):
			return a.trim_prefix("--stage=")
	return ""


static func area_of(id: String) -> int:
	return int(id.get_slice("-", 0))


func _ready() -> void:
	ensure_buses()
	sheet = Sprites.load_sheet("brawler")
	var args := Array(OS.get_cmdline_user_args()) + Array(OS.get_cmdline_args())
	var smoke := "--smoke" in args
	if smoke and FileAccess.file_exists(SMOKE_SAVE):
		DirAccess.remove_absolute(SMOKE_SAVE)
	save = Save.new(SMOKE_SAVE if smoke else save_path)
	apply_keys()
	apply_settings()
	Input.joy_connection_changed.connect(_on_joy)
	var first := stage_from_args(args)
	if first != "" and not smoke:
		start_stage(first)
	else:
		show_title()
	if smoke:
		var s := Smoke.new()
		s.main = self
		add_child(s)


# ---------- 土台の画面 ----------

func _set_screen(n: Node) -> Node:
	while not stack.is_empty():
		stack.pop_back().queue_free()
	if screen != null:
		screen.queue_free()
	screen = n
	stage_view = n if n is StageView else null
	add_child(n)
	return n


func show_title() -> void:
	var t := Title.new()
	if save.broken:
		t.notes.append(S.SAVE_BROKEN)
	if no_audio:
		t.notes.append(S.NO_AUDIO)
	t.chose.connect(_on_title)
	_set_screen(t)


func _on_title(what: String, _arg: Variant) -> void:
	match what:
		"area":
			var a := save.areas_open()  # 開いている一番先の区域(面がまだ無い区域は飛ばす)
			while a > 1 and not Chart.exists(Chart.area_ids(a)[0]):
				a -= 1
			show_area(a)
		"settings":
			open_settings()
		"quit":
			get_tree().quit()


func show_area(area: int, error: String = "") -> void:
	var a := AreaSelect.new()
	a.save = save
	a.area = clampi(area, 1, B.AREAS)  # 区域の外の面(check など)から戻った時は区域 1
	a.error = error
	a.chose.connect(func(what: String, arg: Variant) -> void:
		if what == "play":
			start_stage(arg)
		else:
			show_title())
	_set_screen(a)


## 面を始める。読めない面(§10)は始めず、区域選択へ戻して理由を出す。
func start_stage(id: String) -> void:
	var got := StageView.load_checked(id)
	if got["error"] != "":
		show_area(area_of(id) if area_of(id) >= 1 else 1, "%s\n%s" % [S.STAGE_ERROR, got["error"]])
		return
	no_audio = false
	var v: Node2D = StageView.new()
	v.stage_id = id
	v.stage = got["stage"]
	v.sheet = sheet
	if bot_play:
		v.bot_inputs = Bot.record(got["stage"], 1, save.offset())["inputs"]
	v.finished.connect(_on_stage_finished)
	v.pause_requested.connect(open_pause.bind(""))
	v.no_audio.connect(func() -> void:
		no_audio = true
		show_title())
	stage_id = id
	_apply_to_stage(v)
	_set_screen(v)


func _on_stage_finished(res: Dictionary) -> void:
	var area := area_of(stage_id)
	var ids := Chart.area_ids(area)
	var i := ids.find(stage_id)
	var next_id: String = ids[i + 1] if i >= 0 and i + 1 < ids.size() and Chart.exists(ids[i + 1]) else ""
	var was_open: bool = next_id != "" and save.stage_open(area, ids, i + 1)
	var rec: Dictionary = save.record_stage(stage_id, area, stage_id.ends_with("-b"), res["grade"], float(res["perfect_rate"]), float(res["good_rate"]))
	var next_open: bool = next_id != "" and save.stage_open(area, ids, i + 1)
	var next_area: String = Chart.area_ids(area + 1)[0] if area >= 1 and area < B.AREAS else ""
	if stage_id.ends_with("-b") and next_area != "" and Chart.exists(next_area):  # ボスの後は次の区域の最初の面へ(開いていれば)
		next_id = next_area
		next_open = save.areas_open() > area
		was_open = true  # 開いた時は「区域が開いた」を出す(次の面の字は重ねない)
	var r := Result.new()
	r.info = {"id": stage_id, "area": area, "next_id": next_id, "next_open": next_open, "was_open": was_open, "result": res, "rec": rec}
	r.chose.connect(func(what: String, arg: Variant) -> void:
		if what == "play":
			start_stage(arg)
		else:
			show_area(int(arg)))
	_set_screen(r)


# ---------- 重ねる画面 ----------

func top() -> Node:
	return screen if stack.is_empty() else stack.back()


## n を上に積む。下の画面は止める。hide_below が偽なら下を見せたまま(一時停止の下の面)。
func push(n: Node, hide_below: bool = true) -> Node:
	var below := top()
	below.process_mode = Node.PROCESS_MODE_DISABLED
	if hide_below:
		below.visible = false
	stack.append(n)
	add_child(n)
	return n


## 一番上を外し、下の画面を動かして選ぶ所を戻す。
func pop() -> void:
	stack.pop_back().queue_free()
	var below := top()
	below.process_mode = Node.PROCESS_MODE_INHERIT
	below.visible = true
	if below.has_method("focus_first"):
		below.focus_first()


## 面を一時停止する(FR-17)。reason は自動で止めた理由(手で止めた時は空)。面の外・面が済んだ後・もう止まっている時は何もしない。
func open_pause(reason: String) -> void:
	if stage_view == null or not stack.is_empty() or not stage_view.pause():
		return
	var p := Pause.new()
	p.reason = reason
	p.chose.connect(_on_pause)
	push(p, false)


func _on_pause(what: String, _arg: Variant) -> void:
	match what:
		"resume":
			pop()
			stage_view.resume()  # 1 小節の数えの後に止めた所から(FR-17)
		"retry":
			start_stage(stage_id)
		"settings":
			open_settings()
		"area":
			show_area(area_of(stage_id))


func open_settings() -> void:
	var s := Settings.new()
	s.save = save
	s.changed.connect(apply_settings)
	s.chose.connect(_on_settings)
	push(s)


func _on_settings(what: String, _arg: Variant) -> void:
	match what:
		"calib":
			open_calib()
		"keys":
			open_keys()
		"back":
			pop()


func open_calib() -> void:
	var c := CalibView.new()
	c.sheet = sheet
	c.current_offset = save.offset()
	c.chose.connect(func(what: String, arg: Variant) -> void:
		if what == "approve" and arg != null:  # 承認した時だけ設定に入れる(FR-14)
			save.set_offset(int(arg))
			apply_settings()
		pop()
		if top().has_method("refresh"):
			top().refresh())
	push(c)


func open_keys() -> void:
	var k := KeysView.new()
	k.save = save
	k.changed.connect(apply_keys)
	k.chose.connect(func(_what: String, _arg: Variant) -> void: pop())
	push(k)


# ---------- 設定を効かせる ----------

## 曲と効果音の音量(母線。再生は止めないので音量 0 でも曲の位置は進む。AC-8)と、面があれば揺れ・白い光・判定のずれ。設定を変えるたびに呼ぶ。
func apply_settings() -> void:
	var st: Dictionary = save.settings()
	for pair: Array in [["Music", float(st["music"])], ["SFX", float(st["sfx"])]]:
		var i := AudioServer.get_bus_index(pair[0])
		AudioServer.set_bus_mute(i, pair[1] <= 0.0)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(pair[1], 0.001)))
	if stage_view != null:
		_apply_to_stage(stage_view)


func _apply_to_stage(v: Node2D) -> void:
	var st: Dictionary = save.settings()
	v.apply(float(B.SHAKE_LEVELS[st["shake"]]), bool(st["flash"]), save.offset())


## キーボードの割り当てを保存の物にする。初期に戻してから、変えた動作のキーだけ差し替える(パッドはそのまま)。
func apply_keys() -> void:
	InputMap.load_from_project_settings()
	register_inputs()
	Kit.add_pad_menu_keys()
	var km: Dictionary = save.keymap()
	for action: String in km:
		for e: InputEvent in InputMap.action_get_events(action):
			if e is InputEventKey:
				InputMap.action_erase_event(action, e)
		var k := InputEventKey.new()
		k.physical_keycode = int(km[action])
		InputMap.action_add_event(action, k)


# ---------- 自動で止める(FR-17) ----------

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		open_pause(S.PAUSE_FOCUS)


func _on_joy(_device: int, connected: bool) -> void:
	if not connected:
		open_pause(S.PAUSE_PAD)
