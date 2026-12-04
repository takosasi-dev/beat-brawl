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


static func color(key: String) -> Color:
	return Color(PALETTE[key])
