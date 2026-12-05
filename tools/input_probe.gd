# 面の画面(ui/main.tscn)を窓なしで開き、生の入力の道(Input → _read_input → push_input)を通す: 右へ歩く → 拍の頭で弱い殴り → 強い殴り → 避ける。
# 実行: python tools/gd.py run res://tools/input_probe.gd   約 6 秒。曲の位置は Dummy の出力。押した位置はその時の曲の位置なので、判定はその回ごとに違う。
# 見る物: 歩いて x が増えた・judge が 3 回(弱い殴り・強い殴り・避ける)出た。揃えば INPUT_OK。
extends SceneTree

const Beat := preload("res://core/beat.gd")
const LIMIT_SEC := 15.0


func _initialize() -> void:
	_run.call_deferred()


## 1 フレームだけ押す(押した・離したを Input に入れる。main の _process が is_action_just_pressed で拾う)。
func _tap(action: String) -> void:
	Input.action_press(action)
	await process_frame
	await process_frame
	Input.action_release(action)


func _run() -> void:
	var main: Node = load("res://ui/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var x0: float = main.world.brawler.x
	Input.action_press("move_right")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 400:
		await process_frame
	Input.action_release("move_right")
	var x1: float = main.world.brawler.x
	print("歩く: x %.1f → %.1f" % [x0, x1])
	for action: String in ["light", "heavy", "dodge"]:
		# 次の拍の頭まで待って押す
		var k: int = Beat.nearest(main.music.song_ms(), main.world.bpm, 0)["index"] + 1
		while main.music.song_ms() < Beat.beat_ms(k, main.world.bpm, 0) and Time.get_ticks_msec() - t0 < LIMIT_SEC * 1000:
			await process_frame
		await _tap(action)
		for i in 70:  # 強い殴りが当たるまで(1 拍)待つ
			await process_frame
	var judges := 0
	for key: String in main._smoke_seen:
		if key.begins_with("judge_"):
			judges += main._smoke_seen[key]
	print("judge %d 回、events %s" % [judges, main._smoke_seen])
	var ok: bool = x1 > x0 + 50.0 and judges == 3 and int(main._smoke_seen.get("dodge", 0)) == 1 and int(main._smoke_seen.get("heavy_land", 0)) == 1
	if ok:
		print("INPUT_OK")
	main.music.player.stop()
	quit(0 if ok else 1)
