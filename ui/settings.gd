# 設定の画面(FR-15・FR-18・FR-19): 曲と効果音の音量・画面の揺れ(普通・半分・なし)・白い光・判定のずれ(−100〜+100 ms、5 ms 刻み)。
# 変えたらすぐ保存し、changed で main に知らせてすぐ効かせる。タイミング合わせ・キーの割り当ての画面へも入れる(chose)。Esc・B でもどる。
# 写し元: parry-storm の ui/settings.gd(コミット 1c0a1b5)。曲の音量を足し、ずれを ms にした。
extends Control

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Kit := preload("res://ui/kit.gd")

signal chose(what: String, arg: Variant)
signal changed

var save: RefCounted  # save/save_store.gd
var music: HSlider
var sfx: HSlider
var shake: Button
var flash: CheckButton
var offset: HSlider
var _labels := {}


func _ready() -> void:
	Kit.fill(self)
	Kit.label(self, S.SETTINGS, Vector2(0, 30), 40)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.position = Vector2(180, 110)
	grid.add_theme_constant_override("h_separation", 32)
	grid.add_theme_constant_override("v_separation", 16)
	add_child(grid)
	var st: Dictionary = save.settings()
	music = _slider(grid, "music", S.SET_MUSIC, 0.0, 1.0, B.VOLUME_STEP, float(st["music"]))
	sfx = _slider(grid, "sfx", S.SET_SFX, 0.0, 1.0, B.VOLUME_STEP, float(st["sfx"]))
	_name(grid, S.SET_SHAKE)
	shake = Kit.button(grid, "", _next_shake)
	shake.custom_minimum_size = Vector2(240, 0)
	grid.add_child(Control.new())
	_name(grid, S.SET_FLASH)
	flash = CheckButton.new()
	flash.focus_mode = Control.FOCUS_ALL
	flash.button_pressed = bool(st["flash"])
	flash.toggled.connect(func(on: bool) -> void:
		save.set_setting("flash", on)
		_changed())
	grid.add_child(flash)
	grid.add_child(Control.new())
	offset = _slider(grid, "offset", S.SET_OFFSET, B.OFFSET_MIN_MS, B.OFFSET_MAX_MS, B.OFFSET_STEP_MS, save.offset())
	Kit.label(self, S.SET_OFFSET_NOTE, Vector2(0, 420), 18, Kit.C_DIM)
	var box := Kit.menu(self, Vector2(440, 470), 400)
	Kit.button(box, S.SET_CALIB, func() -> void: chose.emit("calib", null))
	Kit.button(box, S.SET_KEYS, func() -> void: chose.emit("keys", null))
	Kit.button(box, S.BACK, func() -> void: chose.emit("back", null))
	refresh()
	focus_first()


func _name(grid: GridContainer, text: String) -> void:
	var l := Label.new()
	l.text = text
	grid.add_child(l)


## つまみ。key は保存の名前(music・sfx は設定、offset は判定のずれ)。値の字はつまみの右。
func _slider(grid: GridContainer, key: String, text: String, lo: float, hi: float, step: float, value: float) -> HSlider:
	_name(grid, text)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(360, 32)
	s.focus_mode = Control.FOCUS_ALL
	grid.add_child(s)
	var l := Label.new()
	l.custom_minimum_size = Vector2(200, 0)
	grid.add_child(l)
	_labels[key] = l
	s.value_changed.connect(func(v: float) -> void:
		if key == "offset":
			save.set_offset(int(v))
		else:
			save.set_setting(key, snappedf(v, step))
		_changed())
	return s


func _next_shake() -> void:
	var now: String = save.settings()["shake"]
	save.set_setting("shake", B.SHAKE_ORDER[(B.SHAKE_ORDER.find(now) + 1) % B.SHAKE_ORDER.size()])
	_changed()


func _changed() -> void:
	refresh()
	changed.emit()


## 保存の値を画面に出し直す(タイミング合わせでずれが変わった後にも呼ぶ)。
func refresh() -> void:
	var st: Dictionary = save.settings()
	offset.set_value_no_signal(save.offset())
	_labels["music"].text = S.VOLUME % roundi(100.0 * float(st["music"]))
	_labels["sfx"].text = S.VOLUME % roundi(100.0 * float(st["sfx"]))
	_labels["offset"].text = S.OFFSET_VALUE % save.offset()
	shake.text = S.SHAKE_NAMES[st["shake"]]
	flash.text = S.ON if st["flash"] else S.OFF


func focus_first() -> void:
	music.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		chose.emit("back", null)
