# 画面の色の表(art_src/palette.py の PALETTE と同じ値。tests/test_art.gd が食い違いを見る)と、メニューの画面の部品(字体・Theme・ボタン・字)。
# 写し元: knock-chain の ui/kit.gd(コミット 242bcba)。メニューの部品は parry-storm の ui/kit.gd(コミット 1c0a1b5)から。色はこのゲームの物。
extends RefCounted

const PALETTE := {
	"skin": "#E9B48A",
	"hair": "#2B2233",
	"band": "#F2E14C",
	"shirt": "#2FB5A8",
	"pants": "#3B3550",
	"glove": "#E8443A",
	"shoe": "#F4F1EA",
	"line": "#1A1420",
	"eye": "#1A1420",
}


# 画面だけの色(絵の色の表 PALETTE とは別。形だけの敵・当たりの印・字)
const C_BG_FLOOR := Color(0.16, 0.14, 0.2)
const C_FLOOR_LINE := Color(1, 1, 1, 0.25)
const C_LINE := Color("#1A1420")
const C_TEXT := Color(0.96, 0.95, 0.92)
const C_DIM := Color(0.6, 0.58, 0.66)
const C_WOOD := Color("#B07A45")
const C_WOOD_DARK := Color("#7A5230")
const C_PUNCHER := Color("#8E5BD0")
const C_PUNCHER_FIST := Color("#F0A040")
const C_EYE_WHITE := Color(0.97, 0.97, 0.95)
const C_COUNT := Color("#F2E14C")
const C_ATTACK := Color("#FF5040")
const C_TIMING := {"perfect": Color("#FFD23C"), "good": Color("#5CE0D0"), "miss": Color("#9A96A6")}
const C_RUSHER := Color("#D9503A")
const C_RUSHER_HORN := Color("#F4F1EA")
const C_GUARD := Color("#4F7FBF")
const C_SHIELD := Color("#C9D3E0")
const C_DRUMMER := Color("#3FA66B")
const C_DRUM := Color("#C8813E")
const C_TWIN := [Color("#E07AB8"), Color("#B06AE0")]  # 1 体目・2 体目
const C_FEVER := Color("#FF6FD8")
const C_HP := Color("#E8443A")
const C_HURT := Color(1.0, 0.45, 0.45)
const C_BG := Color(0.105, 0.094, 0.125)
const C_WARN := Color("#F2E14C")
# ボスの体と拳(形だけ。絵は Phase 5): 石拳の石・鉄盾の鉄錆・大太鼓の朱・拍王の紫と金
const C_BOSSES := {"boss_1": [Color("#8A8F98"), Color("#5E636C")], "boss_2": [Color("#7C6A5A"), Color("#B5643A")],
	"boss_3": [Color("#C8503C"), Color("#6E2A22")], "boss_4": [Color("#5B3F8F"), Color("#E0B440")]}
const C_LOCK := Color(0.45, 0.43, 0.5)


static func color(key: String) -> Color:
	return Color(PALETTE[key])


const FONT := "res://assets/fonts/NotoSansJP-Subset.ttf"  # 同梱の字体(tools/subset_font.py で strings.gd の字に絞る)
static var _font: Font = null


## 画面の字体。project.godot の gui/theme/custom_font と同じ物(_draw で字を描く時に使う)。
static func font() -> Font:
	if _font == null:
		_font = load(FONT) if ResourceLoader.exists(FONT) else ThemeDB.fallback_font
	return _font


static var _theme: Theme = null


## メニューの画面の Theme: 同梱の字体と、読める大きさの既定の字の大きさ。
static func theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		_theme.default_font = font()
		_theme.default_font_size = 26
	return _theme


## メニューの画面の土台: 1280×720 を覆う Control に Theme を付ける。bg が透明でなければ塗る。
static func fill(c: Control, bg: Color = C_BG) -> void:
	c.position = Vector2.ZERO
	c.size = Vector2(1280, 720)
	c.theme = theme()
	if bg.a > 0.0:
		var r := ColorRect.new()
		r.color = bg
		r.size = c.size
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(r)


## 縦に並べるボタンの箱。pos は左上、width は幅。
static func menu(parent: Node, pos: Vector2, width: float) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.position = pos
	box.size = Vector2(width, 0)
	box.add_theme_constant_override("separation", 12)
	parent.add_child(box)
	return box


static func button(parent: Node, text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b


## ゲームパッドでメニューを押せるようにする: ui_accept に A、ui_cancel に B を足す(Godot 4.7 の既定には無い)。何度呼んでも 1 つずつ。
static func add_pad_menu_keys() -> void:
	for pair: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var has := InputMap.action_get_events(pair[0]).any(func(e: InputEvent) -> bool: return e is InputEventJoypadButton and e.button_index == pair[1])
		if not has:
			var e := InputEventJoypadButton.new()
			e.button_index = pair[1]
			InputMap.action_add_event(pair[0], e)


## 動作の今のキーボードのキーの名前(無ければ "-")。
static func key_name(action: String) -> String:
	for e: InputEvent in InputMap.action_get_events(action):
		if e is InputEventKey:
			return OS.get_keycode_string((e as InputEventKey).physical_keycode)
	return "-"


## 横幅 1280 の中で揃える字。
static func label(parent: Node, text: String, pos: Vector2, font_size: int, col: Color = C_TEXT,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER, width: float = 1280.0) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = Vector2(width, font_size * 1.5)
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	parent.add_child(l)
	return l
