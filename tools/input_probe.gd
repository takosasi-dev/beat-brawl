# 面の画面(ui/stage_view.gd、面 1-1)を窓なしで開き、生の入力の道(Input → _read_input → push_input)を通す: 右へ歩く → 跳ぶ → 拍の頭で弱い殴り → 強い殴り → 避ける。
# 実行: python tools/gd.py run res://tools/input_probe.gd   約 7 秒。曲の位置は Dummy の出力。押した位置はその時の曲の位置なので、判定はその回ごとに違う。
# 見る物: 歩いて x が増えた・跳んだ・judge が 3 回(弱い殴り・強い殴り・避ける)出た。揃えば INPUT_OK。
extends SceneTree

const Beat := preload("res://core/beat.gd")
const Main := preload("res://ui/main.gd")
const StageView := preload("res://ui/stage_view.gd")
const Sprites := preload("res://ui/sprites.gd")
const LIMIT_SEC := 15.0


func _initialize() -> void:
	_run.call_deferred()


## 1 フレームだけ押す(押した・離したを Input に入れる。面の _process が is_action_just_pressed で拾う)。
func _tap(action: String) -> void:
	Input.action_press(action)
	await process_frame
	await process_frame
	Input.action_release(action)


func _run() -> void:
	Main.register_inputs()
	Main.ensure_buses()
	var v: Node2D = StageView.new()
	v.stage_id = "1-1"
	v.stage = StageView.load_checked("1-1")["stage"]
	v.sheet = Sprites.load_sheet("brawler")
	root.add_child(v)
	await process_frame
	var x0: float = v.world.brawler.x
	Input.action_press("move_right")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 400:
		await process_frame
	Input.action_release("move_right")
	var x1: float = v.world.brawler.x
	print("歩く: x %.1f → %.1f" % [x0, x1])
	for action: String in ["jump", "light", "heavy", "dodge"]:
		# 次の拍の頭まで待って押す
		var k: int = Beat.nearest(v.music.song_ms(), v.world.bpm, 0)["index"] + 1
		while v.music.song_ms() < Beat.beat_ms(k, v.world.bpm, 0) and Time.get_ticks_msec() - t0 < LIMIT_SEC * 1000:
			await process_frame
		await _tap(action)
		for i in 70:  # 強い殴りが当たる・降りるまで(1 拍)待つ
			await process_frame
	var judges := 0
	for key: String in v.seen:
		if key.begins_with("judge_"):
			judges += v.seen[key]
	print("judge %d 回、events %s" % [judges, v.seen])
	var ok: bool = x1 > x0 + 50.0 and judges == 3 and int(v.seen.get("jump", 0)) == 1 and int(v.seen.get("dodge", 0)) == 1 \
		and int(v.seen.get("heavy_land", 0)) == 1
	if ok:
		print("INPUT_OK")
	v.music.player.stop()
	quit(0 if ok else 1)
