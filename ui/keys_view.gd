# キーの割り当ての画面(FR-19、推奨): 動作(§9.1)ごとに今のキーを出し、選んで次に押したキーにする。Esc・パッド B でやめる。
# 変えた物は保存して changed で main に知らせ、main が InputMap に入れ直す。ゲームパッドの割り当ては変えない。初期に戻すもある。
# 写し元: parry-storm の ui/keys_view.gd(コミット 1c0a1b5)。
extends Control

const S := preload("res://core/strings.gd")
const Kit := preload("res://ui/kit.gd")
const Save := preload("res://save/save_store.gd")

signal chose(what: String, arg: Variant)
signal changed

var save: RefCounted  # save/save_store.gd
var waiting := ""  # キーを待っている動作
var rows := {}  # 動作 → ボタン


func _ready() -> void:
	Kit.fill(self)
	Kit.label(self, S.KEYS_TITLE, Vector2(0, 30), 36)
	Kit.label(self, S.KEYS_GUIDE, Vector2(0, 90), 18, Kit.C_DIM)
	var box := Kit.menu(self, Vector2(390, 140), 500)
	box.add_theme_constant_override("separation", 6)
	for a: String in Save.ACTIONS:
		var b := Kit.button(box, "", _wait.bind(a))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 22)
		rows[a] = b
	Kit.button(box, S.KEYS_RESET, func() -> void:
		save.reset_keys()
		changed.emit()
		refresh())
	Kit.button(box, S.BACK, func() -> void: chose.emit("back", null))
	refresh()
	focus_first()


func refresh() -> void:
	for a: String in rows:
		rows[a].text = S.KEY_ROW % [S.ACTION_NAMES[a], S.KEYS_WAIT if a == waiting else Kit.key_name(a)]


func _wait(action: String) -> void:
	waiting = action
	refresh()


## 待っている間の次のキーで割り当てる。Esc・パッド B はやめる。
func _input(event: InputEvent) -> void:
	if waiting != "" and event is InputEventJoypadButton and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		var was := waiting
		waiting = ""
		refresh()
		rows[was].grab_focus()
		return
	if waiting == "" or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()
	var key := (event as InputEventKey).physical_keycode
	var action := waiting
	waiting = ""
	if key != KEY_ESCAPE and key != KEY_NONE:
		save.set_key(action, key)
		changed.emit()
	refresh()
	rows[action].grab_focus()


func focus_first() -> void:
	rows[Save.ACTIONS[0]].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if waiting == "" and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		chose.emit("back", null)
