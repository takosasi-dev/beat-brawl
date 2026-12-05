# タイミング合わせの画面(ui/calib_view.tscn。Phase 0 の画面)を窓なしで通す: 拍 + 30 ms ごとに light を押し、測定 1 → 待ち → Space → 測定 2 → 終わり → 曲の終わり まで進むかを見る。
# 実行: python tools/gd.py run res://tools/flow_probe.gd   約 100 秒。出力は Dummy(音は出ない)。user:// は gd.py が build/appdata に分ける。
# 見る物: 提案が −60〜−20 ms、測定 2 の中央値が ±25 ms 以内、結果のファイルに 測定 2 件 + 曲の終わり 1 件。揃えば FLOW_OK。
extends SceneTree

const Beat := preload("res://core/beat.gd")
const LATE_MS := 30
const LIMIT_SEC := 120.0
const RESULTS := "user://r1_results.txt"


func _initialize() -> void:
	_run.call_deferred()


func _press(main: Node, action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	main._unhandled_input(ev)  # 窓なしで入力の道を通すため直接呼ぶ(押した時刻は main が曲から読む)


func _run() -> void:
	if FileAccess.file_exists(RESULTS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RESULTS))
	var main: Node = load("res://ui/calib_view.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var t0 := Time.get_ticks_msec()
	var next_beat := 1
	var pressed_space := false
	while (Time.get_ticks_msec() - t0) / 1000.0 < LIMIT_SEC:
		await process_frame
		if main.waiting and not pressed_space:
			print("測定 1 の後: %s / 提案 %s" % [main.done_lines[-1], main.suggestion])
			pressed_space = true
			_press(main, "light")  # 待ちの間の J は次を始めない
			if not main.waiting:
				print("NG 待ちの間の J で次が始まった")
				break
			_press(main, "jump")
			next_beat = 1
			continue
		if main.run == 2 and main._song_logged:
			break
		if not main.music.is_playing():
			continue
		var ms: int = main.music.song_ms()
		if ms >= Beat.beat_ms(next_beat, main.bpm, 0) + LATE_MS:
			if main.run < 2:
				_press(main, "light")
			next_beat = Beat.nearest(ms, main.bpm, 0)["index"] + 1
	var lines := FileAccess.get_file_as_string(RESULTS).split("\n", false)
	var rows := Array(lines).filter(func(l: String) -> bool: return l.begins_with("{")).map(func(l: String) -> Variant: return JSON.parse_string(l))
	for l: String in lines:
		if not l.begins_with("{"):
			print("結果: ", l)
	var ok: bool = rows.size() == 3 and main.run == 2
	if ok:
		var s: Variant = rows[0]["suggest_ms"]
		var m2: float = rows[1]["median_ms"]
		print("提案 %s ms、測定 2 の中央値 %.1f ms、測定 2 の押し %d 回、曲の終わり %s" % [s, m2, rows[1]["presses"], rows[2].get("song_end")])
		ok = s != null and s >= -60 and s <= -20 and absf(m2) <= 25.0 and rows[1]["presses"] == 64 and rows[2].get("song_end") == true
	else:
		print("NG 結果の行 %d、run %d" % [rows.size(), main.run])
	if ok:
		print("FLOW_OK")
	main.music.player.stop()
	quit(0 if ok else 1)

