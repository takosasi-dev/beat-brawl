# 区域選択の画面(§2・FR-16): 上に区域 1〜4 の札、下に選んだ区域の面(普通 3 とボス 1)と最高の評価・割合。
# 開いていない区域・まだ無い区域・開いていない面は押せない(前の面を UNLOCK_GRADE 以上で開く)。面を読めなかった時は main が理由を error に入れる(§10)。
# Esc・B でタイトルへ。写し元: parry-storm の ui/area_select.gd(コミット 1c0a1b5)。
extends Control

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Kit := preload("res://ui/kit.gd")
const Chart := preload("res://core/chart.gd")

signal chose(what: String, arg: Variant)

var save: RefCounted  # save/save_store.gd
var area := 1
var error := ""
var stage_buttons: Array = []  # 面のボタン(区域の並びの順。押せない物も入る)
var area_buttons: Array = []


func _ready() -> void:
	Kit.fill(self)
	_build()


func _build() -> void:
	for c: Node in get_children():
		if not c is ColorRect:
			c.queue_free()
	stage_buttons = []
	area_buttons = []
	Kit.label(self, S.AREA_TITLE, Vector2(0, 40), 36)
	var tabs := HBoxContainer.new()
	tabs.position = Vector2(80, 120)
	tabs.add_theme_constant_override("separation", 12)
	add_child(tabs)
	for a in range(1, B.AREAS + 1):
		var has: bool = Chart.exists(Chart.area_ids(a)[0])
		var open: bool = a <= save.areas_open()
		var text: String = S.AREA_TAB % a if open and has else (S.AREA_NONE % a if not has else S.AREA_LOCKED % [a, B.UNLOCK_GRADE])
		var b := Kit.button(tabs, text, _pick_area.bind(a))
		b.disabled = not open or not has
		b.add_theme_font_size_override("font_size", 18)
		area_buttons.append(b)
	var box := Kit.menu(self, Vector2(200, 210), 880)
	var ids := Chart.area_ids(area)
	for i in ids.size():
		var id: String = ids[i]
		if not Chart.exists(id):
			continue
		var open: bool = save.stage_open(area, ids, i)
		var best: Variant = save.best(id)
		var info := S.NOT_PLAYED
		if not open:
			info = S.STAGE_LOCKED % B.UNLOCK_GRADE
		elif best is Dictionary:
			info = S.BEST % [best["grade"], roundi(100.0 * float(best["perfect_rate"])), roundi(100.0 * float(best["good_rate"]))]
		var tag: String = "(%s)" % S.BOSS_TAG if id.ends_with("-b") else ""
		var b := Kit.button(box, S.STAGE_ROW % [id, S.STAGE_NAMES.get(id, ""), tag, info], func() -> void: chose.emit("play", id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not open
		stage_buttons.append(b)
	Kit.button(box, S.BACK, func() -> void: chose.emit("back", null))
	if error != "":
		Kit.label(self, error, Vector2(0, 600), 18, Kit.C_HP)
	focus_first()


func _pick_area(a: int) -> void:
	area = a
	error = ""
	_build()


## 開いている面のうち、まだ B 以上を取っていない最初の物(無ければ最後に開いている物)を選ぶ。
func focus_first() -> void:
	var pick: Button = null
	for b: Button in stage_buttons:
		if not b.disabled:
			pick = b
	for i in stage_buttons.size():
		var b: Button = stage_buttons[i]
		var best: Variant = save.best(Chart.area_ids(area)[i])
		if not b.disabled and not (best is Dictionary and save.passes(best["grade"])):
			pick = b
			break
	if pick != null:
		pick.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		chose.emit("back", null)
