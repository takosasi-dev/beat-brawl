# 画面の色の表。art_src/palette.py の PALETTE と同じ値を持つ(共通 §5.2。tests/test_art.gd が食い違いを見る)。
# 写し元: knock-chain の ui/kit.gd(コミット 242bcba)。色はこのゲームの物。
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


static func color(key: String) -> Color:
	return Color(PALETTE[key])
