# 一時停止の画面(FR-17): 面の上に暗い幕と、続ける(1 小節数えてから)・最初からやり直す・設定・区域選択へ。
# 窓から離れた・ゲームパッドが抜けたので自動で止めた時は reason に理由を入れて 1 行出す。Esc・Start・B でも続ける(続けた後は 1 小節の数えの間、入力を捨てるので押しは面に漏れない)。
# 写し元: parry-storm の ui/pause.gd(コミット 1c0a1b5)。
extends Control

const S := preload("res://core/strings.gd")
const Kit := preload("res://ui/kit.gd")

signal chose(what: String, arg: Variant)

var reason := ""
var first: Button


func _ready() -> void:
	Kit.fill(self, Color(Kit.C_BG, 0.75))
	Kit.label(self, S.PAUSE_TITLE, Vector2(0, 150), 44)
	if reason != "":
		Kit.label(self, reason, Vector2(0, 220), 20, Kit.C_WARN)
	var box := Kit.menu(self, Vector2(440, 290), 400)
	first = Kit.button(box, S.RESUME, func() -> void: chose.emit("resume", null))
	Kit.button(box, S.RESTART, func() -> void: chose.emit("retry", null))
	Kit.button(box, S.SETTINGS, func() -> void: chose.emit("settings", null))
	Kit.button(box, S.TO_AREA, func() -> void: chose.emit("area", null))
	focus_first()


func focus_first() -> void:
	first.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")) and not event.is_echo():
		get_viewport().set_input_as_handled()
		chose.emit("resume", null)
