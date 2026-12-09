# --smoke(§9.12): 窓なしで、画面を本物の入力(ゲームパッドの A・B・十字キーと動作)で通す。曲は Dummy の出力で実時間に進む(約 4 分)。
# タイトル → 区域選択 → 1-1 を bot の記録で遊ぶ(記録と同じ最後の snapshot)→ 結果 → 保存・1-2 が開く → 次の面 → 一時停止(曲が止まる)→ 続ける(4・3・2・1)
# → 窓から離れて自動で止まる → 区域選択 → タイトル → 設定(音量・揺れが保存される)→ タイミング合わせ(押しを数える)→ もどる → 区域の解放の鎖(区域 4 まで)。
# その後に core の試験(面 check を bot で S・押さなければ倒れる、区域 1〜4 の全部の面を C でなく・ボスの型が全部出て倒れる)。全部通れば SMOKE_OK。
# 写し元: parry-storm の ui/smoke.gd(コミット 1c0a1b5)。
extends Node

const B := preload("res://core/balance.gd")
const S := preload("res://core/strings.gd")
const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")
const Save := preload("res://save/save_store.gd")
const Kit := preload("res://ui/kit.gd")
const Title := preload("res://ui/title.gd")
const AreaSelect := preload("res://ui/area_select.gd")
const Result := preload("res://ui/result.gd")
const Pause := preload("res://ui/pause.gd")
const Settings := preload("res://ui/settings.gd")
const CalibView := preload("res://ui/calib_view.gd")
const StageView := preload("res://ui/stage_view.gd")

var main: Node2D
var _records := {}  # 面の id → bot の記録(区域の鎖で作り、core の試験でも使う)


func _ready() -> void:
	get_tree().create_timer(B.SMOKE_TIMEOUT_SECONDS).timeout.connect(func() -> void:
		print("SMOKE timeout %d 秒" % B.SMOKE_TIMEOUT_SECONDS)
		get_tree().quit(1))
	run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## ゲームパッドのボタンを押して離す。
func _pad(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(2)


func _action(action: String) -> void:
	for down: bool in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(2)


func _wait(cond: Callable, seconds: float) -> bool:
	var start := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - start > seconds * 1000.0:
			return false
		await get_tree().process_frame
	return true


func _focus_text() -> String:
	var f := get_viewport().gui_get_focus_owner()
	return f.text if f is Button else str(f)


func _saved() -> Variant:
	return Save.parse(FileAccess.get_file_as_string(main.SMOKE_SAVE)) if FileAccess.file_exists(main.SMOKE_SAVE) else null


func run() -> void:
	await _frames(2)
	var screens_ok := await _screens()
	var chain_ok := await _unlock_chain()
	var core_ok := _core()
	if screens_ok and chain_ok and core_ok:
		print("SMOKE_OK")
	get_tree().quit(0 if screens_ok and chain_ok and core_ok else 1)


## 区域の解放と保存を区域 4 まで(Phase 4): 区域 1〜4 の全部の面を本物の main.start_stage で始め(書き出した exe の中の曲を読み、面の検査を通る)、
## 各区域の最初の面とボス面は曲の位置が SMOKE_SONG_MS 進むのを見て、bot の記録の評価で面を終える(結果の画面・保存は本物の道)。
## 最後に保存の区域が 4、区域選択で区域 1〜4 の札と全部の面が押せること。曲を実時間で全部流すと 40 分を超えるので、評価は core の bot で出す。
func _unlock_chain() -> bool:
	var bad: Array = []
	var played := 0
	for a in range(1, B.AREAS + 1):
		for id: String in Chart.area_ids(a):
			main.start_stage(id)
			var view: Node2D = main.stage_view
			if view == null or view.stage_id != id:
				bad.append("%s を始められない" % id)
				continue
			if id.ends_with("-1") or id.ends_with("-b"):
				var moved := await _wait(func() -> bool: return view.max_ms > B.SMOKE_SONG_MS, 6.0)
				if not moved:
					bad.append("%s の曲の位置が進まない" % id)
			_records[id] = Bot.record(view.stage)
			main._on_stage_finished(_records[id]["snapshot"]["result"])
			await _frames(2)
			var r: Variant = main.screen
			if not (r is Result) or r.info["id"] != id:
				bad.append("%s の結果の画面" % id)
				continue
			played += 1
			if id.ends_with("-b") and a < B.AREAS and not (int(r.info["rec"]["opened_area"]) in [0, a + 1] and r.info["next_id"] == "%d-1" % (a + 1)
					and r.info["next_open"]):
				bad.append("%s の後に区域 %d が開かない: %s" % [id, a + 1, r.info])
	var saved: Variant = _saved()
	var open_areas: int = saved["areas_open"] if saved is Dictionary else 0
	var recorded: int = saved["stages"].size() if saved is Dictionary else 0
	main.show_area(B.AREAS)
	await _frames(2)
	var tabs_ok: bool = main.screen is AreaSelect and main.screen.area_buttons.all(func(b: Button) -> bool: return not b.disabled)
	var stages_ok: bool = main.screen is AreaSelect and main.screen.stage_buttons.size() == B.STAGES_PER_AREA + 1 \
		and main.screen.stage_buttons.all(func(b: Button) -> bool: return not b.disabled)
	print("SMOKE unlock played=%d areas_open=%d recorded=%d area4_tabs=%s area4_stages=%s bad=%s" % [played, open_areas, recorded, tabs_ok, stages_ok, bad])
	main.show_title()
	return bad.is_empty() and played == B.AREAS * (B.STAGES_PER_AREA + 1) and open_areas == B.AREAS and tabs_ok and stages_ok


## 画面を通す。通らなかった所の名前を印字して偽。
func _screens() -> bool:
	var bad: Array = []
	# 字体: メニューの Label(Theme を付けた画面)・Theme の無い Label(project の既定の字体)・_draw の字体が同梱の物で、漢字がある
	var plain := Label.new()
	main.add_child(plain)
	var fonts := [Kit.font(), (main.screen.get_child(1) as Label).get_theme_font("font"), plain.get_theme_font("font")]
	plain.free()
	var paths := fonts.map(func(f: Font) -> String: return f.resource_path if f != null else "null")
	var kanji: bool = fonts.all(func(f: Font) -> bool: return f != null and f.has_char("殴".unicode_at(0)))
	print("SMOKE font kit=%s title_label=%s plain_label=%s kanji=%s" % [paths[0], paths[1], paths[2], kanji])
	if not (paths.all(func(p: String) -> bool: return p == Kit.FONT) and kanji):
		bad.append("font")
	# タイトル → 区域選択(1-1 が選ばれている)
	var title_focus := _focus_text()
	await _pad(JOY_BUTTON_A)
	var area_ok := await _wait(func() -> bool: return main.screen is AreaSelect, 5.0)
	var area_focus := _focus_text()
	print("SMOKE title focus=%s area=%s area_focus=%s" % [title_focus, area_ok, area_focus])
	if not (title_focus == S.START and area_ok and area_focus.begins_with("1-1")):
		bad.append("title_area")
	# 1-1 を bot の記録で遊ぶ → 結果 → 保存
	main.bot_play = true
	await _pad(JOY_BUTTON_A)
	main.bot_play = false
	var started := await _wait(func() -> bool: return main.stage_view != null, 5.0)
	var view: Node2D = main.stage_view
	var world: RefCounted = null
	var seen: Dictionary = {}
	var stats := [0, 0, 0, 0, 0]  # attempt・曲の位置・1 フレームの step の最大・上限まで回したフレーム・描いた回数(面は結果の画面で消えるので、遊んでいる間に控える)
	var t0 := Time.get_ticks_msec()
	while started and main.screen == view and Time.get_ticks_msec() - t0 < (B.SMOKE_STAGE_SECONDS * 1000.0):
		world = view.world
		seen = view.seen
		stats = [view.attempt, view.max_ms, view.steps_max, view.capped, view.draws]
		await get_tree().process_frame
	var played: bool = main.screen is Result
	var expect: Dictionary = Bot.record(Chart.load_stage("1-1")["stage"])["snapshot"]
	var same: bool = world != null and world.snapshot() == expect
	var saved: Variant = _saved()
	var rec: Variant = saved["stages"].get("1-1") if saved is Dictionary else null
	print("SMOKE play 1-1 result=%s grade=%s same_as_record=%s attempts=%d song_ms=%d steps_max=%d capped=%d draws=%d seen=%s" % [played,
		world.result.get("grade", "-") if world != null else "-", same, stats[0], stats[1], stats[2], stats[3], stats[4], seen])
	print("SMOKE saved_1_1=%s latency_ms=%.1f driver=%s" % [rec, AudioServer.get_output_latency() * 1000.0, AudioServer.get_driver_name()])
	if not (played and same and rec is Dictionary and rec["grade"] != "C" and int(seen.get("hit_perfect", 0)) >= 15 and int(seen.get("dodge", 0)) >= 1
			and int(seen.get("fever_layer_switch", 0)) >= 1 and stats[4] > 0):
		bad.append("play_1_1")
	# 結果 → 次の面(1-2 が開いた)→ 一時停止 → 続ける(4・3・2・1)→ 窓から離れて自動で止まる → 区域選択へ
	await _wait(func() -> bool: return main.screen is Result and not main.screen.first.disabled, 3.0)
	var next_focus := _focus_text()
	await _pad(JOY_BUTTON_A)
	var next_ok := await _wait(func() -> bool: return main.stage_view != null and main.stage_view.stage_id == "1-2", 5.0)
	view = main.stage_view
	await _wait(func() -> bool: return view.max_ms > 1500, 6.0)
	await _action("pause")
	var paused: bool = main.top() is Pause and view.mode == "paused" and not view.music.is_playing()
	var tick_paused: int = view.world.tick
	await _pad(JOY_BUTTON_B)
	var counting: bool = main.stack.is_empty() and view.mode == "count_in"
	var counts := {}
	var t1 := Time.get_ticks_msec()
	while (view.mode == "count_in" or view.count_n > 0) and Time.get_ticks_msec() - t1 < 5000:
		counts[view.count_n] = true
		if view.mode == "count_in" and view.world.tick > tick_paused:  # 数えの間(曲が止めた所に戻るまで)は core が進まない
			counts["moved_in_count"] = true
		await get_tree().process_frame
	await _frames(10)
	var resumed: bool = view.mode == "play" and view.world.tick > tick_paused
	main._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _frames(2)
	var auto: bool = main.top() is Pause and main.top().reason == S.PAUSE_FOCUS
	for i in 3:
		await _pad(JOY_BUTTON_DPAD_DOWN)
	var to_area_focus := _focus_text()
	await _pad(JOY_BUTTON_A)
	var back_area := await _wait(func() -> bool: return main.screen is AreaSelect, 5.0)
	print("SMOKE pause next_focus=%s next=%s paused=%s counting=%s counts=%s resumed=%s auto=%s to_area_focus=%s back_area=%s" % [
		next_focus, next_ok, paused, counting, counts.keys(), resumed, auto, to_area_focus, back_area])
	if not (next_focus == S.NEXT and next_ok and paused and counting and counts.has(4) and counts.has(1) and not counts.has("moved_in_count") and resumed and auto and back_area):
		bad.append("pause")
	# タイトル → 設定: 曲の音量を 1 段下げ、揺れを 1 つ替える → 保存される
	await _pad(JOY_BUTTON_B)
	await _wait(func() -> bool: return main.screen is Title, 5.0)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	var in_settings := await _wait(func() -> bool: return main.top() is Settings, 5.0)
	await _pad(JOY_BUTTON_DPAD_LEFT)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	var shake_focus := _focus_text()
	await _pad(JOY_BUTTON_A)
	saved = _saved()
	var st: Variant = saved["settings"] if saved is Dictionary else {}
	print("SMOKE settings open=%s shake_focus=%s saved=%s music_bus_db=%.1f" % [in_settings, shake_focus, st,
		AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))])
	if not (in_settings and st is Dictionary and is_equal_approx(float(st.get("music", 0)), B.DEFAULT_MUSIC - B.VOLUME_STEP)
			and st.get("shake") == B.SHAKE_ORDER[1]):
		bad.append("settings")
	# 設定 → タイミング合わせ(十字キーで下へ)→ 弱い殴りを押す → B でもどる → B でタイトル
	for i in 8:
		if _focus_text() == S.SET_CALIB:
			break
		await _pad(JOY_BUTTON_DPAD_DOWN)
	var calib_focus := _focus_text()
	await _pad(JOY_BUTTON_A)
	var calib_open := await _wait(func() -> bool: return main.top() is CalibView, 5.0)
	var cv: Node = main.top()
	var t2 := Time.get_ticks_msec()
	while calib_open and Time.get_ticks_msec() - t2 < B.SMOKE_CALIB_SECONDS * 1000.0:
		await _action("light")
		await _frames(20)
	var presses: int = cv.calib.diffs.size() if calib_open else 0
	await _pad(JOY_BUTTON_B)
	var calib_back: bool = main.top() is Settings
	await _pad(JOY_BUTTON_B)
	var title_back := await _wait(func() -> bool: return main.top() is Title, 5.0)
	print("SMOKE calib focus=%s open=%s presses=%d back=%s title=%s" % [calib_focus, calib_open, presses, calib_back, title_back])
	if not (calib_open and presses > 0 and calib_back and title_back):
		bad.append("calib")
	print("SMOKE screens %s" % ("ok" if bad.is_empty() else "NG " + ",".join(bad)))
	return bad.is_empty()


## core の試験(作り物の曲の位置): 面 check(Phase 2 の smoke の中身)と区域 1 の全部の面。
func _core() -> bool:
	var ok := true
	var check: Dictionary = Chart.load_stage("check")["stage"]
	var rec := Bot.record(check)
	var idle: Array = rec["inputs"].map(func(i: Dictionary) -> Dictionary: return Bot.idle_input(i["song_ms"]))
	var failed: String = Bot.replay(check, idle)["snapshot"]["state"]
	var kinds := {}
	for e: Dictionary in rec["snapshot"]["enemies"]:
		if e["state"] == "down":
			kinds[e["kind"]] = true
	print("SMOKE core check grade=%s kinds_down=%s idle=%s" % [rec["snapshot"]["result"]["grade"], kinds.keys(), failed])
	ok = ok and rec["snapshot"]["result"]["grade"] == "S" and kinds.size() == 5 and failed == "failed"
	for a in range(1, B.AREAS + 1):
		for id: String in Chart.area_ids(a):
			var r: Dictionary = _records[id] if _records.has(id) else Bot.record(Chart.load_stage(id)["stage"])
			var evs: Array = r["events"]
			var phases := {}
			var boss_down := false
			for e: Dictionary in evs:
				if e["type"] == "boss_phase":
					phases[e["phase"]] = true
				elif e["type"] == "down" and EnemyKinds.is_boss(r["snapshot"]["enemies"][int(e["id"])]["kind"]):
					boss_down = true
			var res: Dictionary = r["snapshot"]["result"]
			var jumps := evs.filter(func(e: Dictionary) -> bool: return e["type"] == "jump").size()
			print("SMOKE core %s grade=%s hurts=%d all_down=%s jumps=%d boss_phases=%s boss_down=%s" % [id, res["grade"], int(res["hurts"]),
				res["all_down"], jumps, phases.keys(), boss_down])
			ok = ok and res["grade"] != "C"
			if id.ends_with("-b"):
				ok = ok and boss_down and phases.size() == B.BOSS_PHASES["boss_%d" % a].size()
	return ok
