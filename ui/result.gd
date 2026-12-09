# 結果の画面(§2・§9.10・FR-16): 評価・ぴったりと良以上の割合・被弾・倒し残し、これまでの最高か「最高を更新」、開いた次の面・区域。
# 次の面・もう一度・区域選択へ。保存は main が済ませてから、その戻り(rec)を渡す。出てから RESULT_INPUT_DELAY_MS の間は決定を受けない。
# 写し元: parry-storm の ui/result.gd(コミット 1c0a1b5)。
extends Control

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Kit := preload("res://ui/kit.gd")

signal chose(what: String, arg: Variant)

## {id, area, next_id(次の面。無ければ ""), next_open, result: world の評価, rec: {prev, new_best, opened_area}}
var info: Dictionary = {}
var first: Button
var buttons: Array = []


func _ready() -> void:
	Kit.fill(self)
	var id: String = info["id"]
	var res: Dictionary = info["result"]
	Kit.label(self, S.RESULT_TITLE % [id, S.STAGE_NAMES.get(id, "")], Vector2(0, 60), 36)
	Kit.label(self, res["grade"], Vector2(0, 120), 120, Kit.C_WARN)
	Kit.label(self, S.RESULT_LINE % [roundi(100.0 * float(res["perfect_rate"])), roundi(100.0 * float(res["good_rate"])), int(res["hurts"]),
		S.YES if res["all_down"] else S.NO], Vector2(0, 300), 26)
	var rec: Dictionary = info["rec"]
	var prev: Variant = rec["prev"]
	if rec["new_best"]:
		Kit.label(self, S.NEW_BEST, Vector2(0, 350), 24, Kit.C_FEVER)
	elif prev is Dictionary:
		Kit.label(self, S.PREV_BEST % (S.BEST % [prev["grade"], roundi(100.0 * float(prev["perfect_rate"])), roundi(100.0 * float(prev["good_rate"]))]),
			Vector2(0, 350), 22, Kit.C_DIM)
	var y := 390
	if info["next_id"] != "" and info["next_open"] and not info.get("was_open", true):
		Kit.label(self, S.STAGE_OPENED % [info["next_id"], S.STAGE_NAMES.get(info["next_id"], "")], Vector2(0, y), 24, Kit.C_WARN)
		y += 36
	if int(rec["opened_area"]) > 0:
		Kit.label(self, S.AREA_OPENED % rec["opened_area"], Vector2(0, y), 26, Kit.C_WARN)
	var box := Kit.menu(self, Vector2(490, 470), 300)
	if info["next_id"] != "" and info["next_open"]:
		first = Kit.button(box, S.NEXT, func() -> void: chose.emit("play", info["next_id"]))
		buttons.append(first)
	var retry := Kit.button(box, S.RETRY, func() -> void: chose.emit("play", id))
	buttons.append(retry)
	buttons.append(Kit.button(box, S.TO_AREA, func() -> void: chose.emit("area", info["area"])))
	if first == null:
		first = retry
	for b: Button in buttons:  # 面の最後の押しが漏れないように、少しの間は押せない
		b.disabled = true
	get_tree().create_timer(B.RESULT_INPUT_DELAY_MS / 1000.0).timeout.connect(enable)
	focus_first()


func enable() -> void:
	for b: Button in buttons:
		b.disabled = false
	focus_first()


func focus_first() -> void:
	first.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not first.disabled:
		get_viewport().set_input_as_handled()
		chose.emit("area", info["area"])
