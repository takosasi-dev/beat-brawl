# core のテスト: 種つきの乱数(共通 §3)・拍の位置と一番近い拍(§9.6・§10)・曲の位置 → tick(§9.5)・タイミング合わせの試作(FR-14)・
# 試しの曲と面の json の検査(§9.4・AC-9)。写し元: knock-chain の tests/test_core.gd(コミット 242bcba)の乱数のテスト。
extends "res://tests/suite.gd"

const Rng := preload("res://core/rng.gd")
const B := preload("res://core/balance.gd")
const Beat := preload("res://core/beat.gd")
const Calib := preload("res://core/calib.gd")
const STAGE := "res://data/stages/test/test.json"


func test_rng_same_seed_same_sequence() -> bool:
	var a := Rng.new(12345)
	var b := Rng.new(12345)
	var c := Rng.new(54321)
	var sa: Array = []
	var sb: Array = []
	var sc: Array = []
	for i in 1000:
		sa.append(a.next_u32())
		sb.append(b.next_u32())
		sc.append(c.next_u32())
	eq(sa, sb, "同じ種の列")
	ok(sa != sc, "違う種で同じ列になった")
	return true


func test_rng_known_values() -> bool:
	var r := Rng.new(1)
	eq([r.next_u32(), r.next_u32(), r.next_u32()], [270369, 67634689, 2647435461], "種 1 の最初の 3 つ")
	return true


func test_balance_tick() -> bool:
	eq(B.TICK_HZ, 120, "1 tick = 1/120 秒(共通 §3)")
	eq(B.MAX_STEPS_PER_FRAME, 16, "1 フレームの上限(§9.11)")
	return true


func test_input_map_has_keys_and_pad() -> bool:
	# §9.1: light は J とパッドの X、jump は Space とパッドの A(Phase 0 の画面では「次の測定を始める」)
	var want := {"light": [KEY_J, JOY_BUTTON_X], "jump": [KEY_SPACE, JOY_BUTTON_A]}
	for action: String in want:
		ok(InputMap.has_action(action), "動作 %s が無い" % action)
		var got: Array = []
		for ev: InputEvent in InputMap.action_get_events(action):
			if ev is InputEventKey:
				got.append(ev.physical_keycode)
			elif ev is InputEventJoypadButton:
				got.append(ev.button_index)
		eq(got, want[action], "%s の割り当て" % action)
	return true


func test_beat_positions() -> bool:
	eq(Beat.beat_ms(0, 120, 0), 0.0, "0 拍目")
	eq(Beat.beat_ms(3, 120, 250), 1750.0, "offset_ms のある 3 拍目")
	eq(Beat.period_ms(120), 500.0, "120 BPM の 1 拍")
	return true


func test_nearest_beat() -> bool:
	eq(Beat.nearest(540, 120, 0), {"index": 1, "diff_ms": 40.0}, "遅れて押した")
	eq(Beat.nearest(460, 120, 0), {"index": 1, "diff_ms": -40.0}, "早く押した")
	eq(Beat.nearest(-10, 120, 0), {"index": 0, "diff_ms": -10.0}, "最初の拍の少し前")
	eq(Beat.nearest(750, 120, 0), {"index": 2, "diff_ms": -250.0}, "ちょうど真ん中は後ろの拍(§10)")
	eq(Beat.nearest(1350, 120, 100), {"index": 3, "diff_ms": -250.0}, "offset_ms があっても真ん中は後ろ")
	return true


func test_tick_from_song_ms_never_goes_back() -> bool:
	eq(Beat.tick_at(1000, 0, 0), 120, "1 秒 = 120 tick")
	eq(Beat.tick_at(1004, 0, 0), 120, "切り捨て")
	eq(Beat.tick_at(1009, 0, 0), 121, "8.33 ms で 1 tick")
	eq(Beat.tick_at(1500, 500, 0), 120, "offset_ms を引く")
	eq(Beat.tick_at(990, 0, 120), 120, "曲の位置が戻っても tick は戻らない(§9.5)")
	eq(Beat.tick_at(-30, 0, 0), 0, "曲の頭より前は 0 のまま")
	return true


func test_calib_counts_first_press_per_beat() -> bool:
	var c := Calib.new(120, 0)
	eq(c.press(530), 30.0, "1 拍目に 30 ms 遅れ")
	eq(c.press(560), null, "同じ拍の 2 回目は数えない")
	eq(c.press(-300), null, "最初の拍より前は数えない")
	eq(c.diffs.size(), 1, "数えた押し")
	return true


func test_calib_stops_at_presses() -> bool:
	var c := Calib.new(120, 0)
	for k in B.CALIB_PRESSES + 5:
		c.press(k * 500)
	eq(c.diffs.size(), B.CALIB_PRESSES, "決めた数で止まる")
	ok(c.done(), "終わった")
	return true


func test_calib_stats() -> bool:
	eq(Calib.median([3.0, -1.0, 2.0]), 2.0, "奇数の中央値")
	eq(Calib.median([4.0, 1.0, 2.0, 3.0]), 2.5, "偶数の中央値は真ん中の 2 つの平均")
	eq(Calib.stddev([10.0, -10.0]), 10.0, "母標準偏差")
	eq(Calib.stddev([5.0, 5.0, 5.0]), 0.0, "同じ値の標準偏差")
	return true


func test_calib_suggestion_cancels_median() -> bool:
	# 毎回 32 ms 前後遅れる押し方。提案(−30)を判定のずれにして同じ押し方をすると、中央値が 0 の近くになる(符号の取り決め)
	var presses: Array = []
	for k in 40:
		presses.append(k * 500 + 32 + (k % 5) - 2)
	var before := Calib.new(120, 0)
	for p: int in presses:
		before.press(p)
	var s: Variant = Calib.suggest(before.diffs)
	eq(s, -30, "提案は −中央値を 5 ms に丸めた物")
	var after := Calib.new(120, 0, s)
	for p: int in presses:
		after.press(p)
	ok(absf(Calib.median(after.diffs)) <= B.OFFSET_STEP_MS / 2.0, "合わせた後の中央値が 0 の近く: %s" % Calib.median(after.diffs))
	return true


func test_calib_suggestion_limits() -> bool:
	eq(Calib.suggest([10.0, 10.0]), null, "押しが少なければ提案しない")
	var late: Array = []
	var early: Array = []
	for i in B.CALIB_MIN_VALID:
		late.append(180.0)
		early.append(-180.0)
	eq(Calib.suggest(late), B.OFFSET_MIN_MS, "−100 で止める")
	eq(Calib.suggest(early), B.OFFSET_MAX_MS, "+100 で止める")
	return true


## WAV の頭から {rate, channels, bits, samples} を読む(RIFF の塊を順にたどる)。
func _wav_info(path: String) -> Dictionary:
	var d := FileAccess.get_file_as_bytes(path)
	if d.size() < 12 or d.slice(0, 4).get_string_from_ascii() != "RIFF" or d.slice(8, 12).get_string_from_ascii() != "WAVE":
		return {}
	var info := {}
	var p := 12
	while p + 8 <= d.size():
		var id := d.slice(p, p + 4).get_string_from_ascii()
		var size := d.decode_u32(p + 4)
		if id == "fmt ":
			info["channels"] = d.decode_u16(p + 10)
			info["rate"] = d.decode_u32(p + 12)
			info["bits"] = d.decode_u16(p + 22)
		elif id == "data":
			info["bytes"] = size
		p += 8 + size + (size % 2)
	if info.size() == 4:
		info["samples"] = info["bytes"] / (info["channels"] * info["bits"] / 8)
	return info


func test_test_song_matches_stage() -> bool:
	# AC-9: gen_beat.py の wav の長さが bpm と小節の数から求めた長さと 1 ms 以内。§9.4: 曲の長さ ÷ 1 小節の長さとの差が 1 小節未満。2 層は同じ長さ
	var stage: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STAGE))
	ok(float(stage["bpm"]) > 0, "bpm が正")
	var want_ms: float = int(stage["bars"]) * 4 * Beat.period_ms(float(stage["bpm"]))
	var lens: Array = []
	for key: String in ["base", "fever"]:
		var path: String = STAGE.get_base_dir().path_join(stage["music"][key])
		var w := _wav_info(path)
		ok(w.has("samples"), "%s を WAV として読めない" % path)
		if not w.has("samples"):
			continue
		eq([w["channels"], w["bits"]], [1, 16], "%s はモノラル 16 bit" % key)
		var ms: float = w["samples"] * 1000.0 / w["rate"]
		ok(absf(ms - want_ms) <= 1.0, "%s の長さ %.3f ms(求めた長さ %.3f ms)" % [key, ms, want_ms])
		lens.append(w["samples"])
		var imported := load(path) as AudioStreamWAV
		ok(imported != null and absf(imported.get_length() * 1000.0 - want_ms) <= 1.0, "取り込んだ %s の長さ" % key)
	eq(lens.size(), 2, "2 層")
	if lens.size() == 2:
		eq(lens[0], lens[1], "base と fever のサンプル数")
	return true
