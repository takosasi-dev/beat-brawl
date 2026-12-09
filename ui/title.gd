# タイトルの画面(§2): はじめる(区域選択へ)・設定・終わる。保存を読めずに新しく始めた時・音の出力が見つからない時は 1 行出す(共通 §3・§10)。
# 選んだ事は chose で main に渡す。キーボードは矢印と Enter・Space、ゲームパッドは十字キーと A(Kit.add_pad_menu_keys)。
# 写し元: parry-storm の ui/title.gd(コミット 1c0a1b5)。
extends Control

const S := preload("res://core/strings.gd")
const Kit := preload("res://ui/kit.gd")

signal chose(what: String, arg: Variant)

var notes: Array = []
var first: Button


func _ready() -> void:
	Kit.fill(self)
	Kit.label(self, S.TITLE, Vector2(0, 130), 72)
	Kit.label(self, S.SUBTITLE, Vector2(0, 240), 24, Kit.C_DIM)
	var box := Kit.menu(self, Vector2(490, 330), 300)
	first = Kit.button(box, S.START, func() -> void: chose.emit("area", null))
	Kit.button(box, S.SETTINGS, func() -> void: chose.emit("settings", null))
	Kit.button(box, S.QUIT, func() -> void: chose.emit("quit", null))
	for i in notes.size():
		Kit.label(self, notes[i], Vector2(0, 560 + 30 * i), 18, Kit.C_WARN)
	Kit.label(self, S.HOW_TO, Vector2(0, 640), 16, Kit.C_DIM)
	Kit.label(self, S.VERSION % str(ProjectSettings.get_setting("application/config/version")), Vector2(0, 680), 16, Kit.C_DIM)
	focus_first()


func focus_first() -> void:
	first.grab_focus()
