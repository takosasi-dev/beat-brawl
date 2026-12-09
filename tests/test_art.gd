# 絵の通り道のテスト: シートの表が共通 §5.3 の形(+ 拍の長さ beats、§9.9)で読め、動き(待機・弱い殴り・歩く・強い殴り・避ける)とコマの数・印・足元の点が合う。色の表が palette.py と同じ。
# 写し元: knock-chain の tests/test_art.gd(コミット 242bcba)。物と動きをこのゲームの物にした。
extends "res://tests/suite.gd"

const Sprites := preload("res://ui/sprites.gd")
const Actor := preload("res://ui/actor.gd")
const Kit := preload("res://ui/kit.gd")
const B := preload("res://core/balance.gd")


func test_brawler_sheet_loads() -> bool:
	var s := Sprites.load_sheet("brawler")
	ok(not s.is_empty(), "brawler のシートを読めない")
	if s.is_empty():
		return true
	var f: SpriteFrames = s["frames"]
	for anim: String in ["idle", "light", "walk", "heavy", "dodge"]:
		ok(f.has_animation(anim), "動き %s が無い" % anim)
	for anim: String in ["light", "heavy", "dodge"]:
		eq(f.get_animation_loop(anim), false, "%s は繰り返さない" % anim)
	for anim: String in ["idle", "walk"]:
		eq(f.get_animation_loop(anim), true, "%s は繰り返す" % anim)
	eq(float(s["scale"]), 0.5, "2 倍で描いて半分で出す(共通 §5.2)")
	return true


func test_frames_follow_beats() -> bool:
	# §9.9: 1 拍あたり FRAMES_PER_BEAT コマ。待機 2 拍・弱い殴り 1 拍・歩く 2 拍・強い殴り 2 拍(溜め 1 拍 + 当たって戻る 1 拍)・避ける 1 拍
	var s := Sprites.load_sheet("brawler")
	eq(s["beats"], {"idle": 2.0, "light": 1.0, "walk": 2.0, "heavy": 2.0, "dodge": 1.0, "jump": 1.0}, "動きの拍の長さ")
	for anim: String in s["beats"]:
		eq(s["frames"].get_frame_count(anim), int(s["beats"][anim]) * B.FRAMES_PER_BEAT, "%s のコマの数" % anim)
	return true


func test_sheet_counts_match_json() -> bool:
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites/brawler.json"))
	var s := Sprites.load_sheet("brawler")
	for anim: String in doc["animations"]:
		eq(s["frames"].get_frame_count(anim), doc["animations"][anim]["frames"].size(), "%s のコマの数" % anim)
	return true


func test_light_hits_on_first_frame() -> bool:
	# §9.9: 殴る動きの当たる瞬間は拍の頭。弱い殴りは押した拍で当たるので、最初のコマに hit
	var s := Sprites.load_sheet("brawler")
	var at: Array = []
	for i in s["marks"]["light"].size():
		if "hit" in s["marks"]["light"][i]:
			at.append(i)
	eq(at, [0], "hit の印のコマ")
	return true


func test_heavy_hits_after_one_beat() -> bool:
	# FR-3: 強い殴りは押した拍の次の拍で当たる。絵は 1 拍目が溜め、2 拍目の頭(コマ FRAMES_PER_BEAT)に hit
	var s := Sprites.load_sheet("brawler")
	var at: Array = []
	for i in s["marks"]["heavy"].size():
		if "hit" in s["marks"]["heavy"][i]:
			at.append(i)
	eq(at, [B.FRAMES_PER_BEAT], "強い殴りの hit の印のコマ")
	return true


func test_actor_beat_speed() -> bool:
	# D-8: 拍の長さの動きは beats × 60 / bpm 秒。120 BPM の弱い殴り(1 拍 8 コマ)は 0.5 秒 = 16 コマ/秒
	var s := Sprites.load_sheet("brawler")
	var a: AnimatedSprite2D = Actor.new()
	a.setup(s, "idle", 1)
	a.play_beats("light", 120)
	eq(snappedf(a.speed_scale * s["frames"].get_animation_speed("light"), 0.001), 16.0, "120 BPM の弱い殴りのコマ/秒")
	a.play_beats("light", 60)
	eq(snappedf(a.speed_scale * s["frames"].get_animation_speed("light"), 0.001), 8.0, "60 BPM なら半分")
	a.show_beat("idle", 1.0)
	eq([a.animation, a.frame, a.is_playing()], [&"idle", 8, false], "待機は 2 拍 16 コマなので 1 拍目は 8 コマ目")
	a.show_beat("idle", 2.25)
	eq(a.frame, 2, "2 拍で 1 周")
	a.free()
	return true


func test_actor_stands_on_pivot() -> bool:
	var s := Sprites.load_sheet("brawler")
	var right: AnimatedSprite2D = Actor.new()
	var left: AnimatedSprite2D = Actor.new()
	right.setup(s, "idle", 1)
	left.setup(s, "idle", -1)
	var p: Vector2 = s["pivots"]["idle"][0]
	var w: float = s["size"]["idle"][0].x
	eq(right.offset, -p, "右向きの足元")
	eq(left.offset, Vector2(-(w - p.x), -p.y), "左向きは足元の点も左右を返す")
	right.free()
	left.free()
	return true


func test_palette_matches_art_src() -> bool:
	var text := FileAccess.get_file_as_string("res://art_src/palette.py")
	ok(not text.is_empty(), "art_src/palette.py を読めない")
	var re := RegEx.create_from_string("\"(\\w+)\":\\s*\"(#[0-9A-Fa-f]{6})\"")
	var py := {}
	for m in re.search_all(text):
		py[m.get_string(1)] = m.get_string(2).to_upper()
	eq(py, Kit.PALETTE, "palette.py と ui/kit.gd の色")
	return true
