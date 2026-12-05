# 曲の位置の取り方(§9.5)を窓なしで確かめる: 試しの曲を 2 層で鳴らし、song_ms と壁の時計の差の動き(生と 1 秒ごとの平均)・戻った回数・出力の遅れを印字する。
# 実行: python tools/gd.py run res://tools/clock_probe.gd [秒数(既定 10)]   --headless では出力が Dummy(音は出ない)なので、実機の値ではない。
# 終わりに CLOCK_OK(曲の位置が進み、2 層を読めた時)。
extends SceneTree

const B := preload("res://core/balance.gd")
const Music := preload("res://audio/music.gd")
const STAGE := "res://data/stages/test/test.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var seconds := float(args[0]) if args.size() > 0 else 10.0
	var stage: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STAGE))
	var m: Node = Music.new()
	root.add_child(m)
	var layers_ok: bool = m.setup(STAGE.get_base_dir(), stage["music"])
	m.play_from(0.0)
	var t0 := Time.get_ticks_usec()
	var d0: Variant = null
	var lo := INF
	var hi := -INF
	var back := 0
	var max_back := 0
	var same := 0
	var frames := 0
	var last := -1000000
	var next_print := 0.0
	var base: Variant = null  # 落ち着いた後(DRIFT_SETTLE_MS)の 1 秒ごとの平均の、最初の値
	var wlo := INF
	var whi := -INF
	var wsum := 0.0
	var wn := 0
	var wstart := 0.0
	print("driver %s、mix_rate %d、層 %d、出力の遅れ %.2f ms" % [AudioServer.get_driver_name(), AudioServer.get_mix_rate(), m.layers,
		AudioServer.get_output_latency() * 1000.0])
	while (Time.get_ticks_usec() - t0) / 1e6 < seconds and m.is_playing():
		await process_frame
		if not m.is_playing():
			break  # 曲が終わった(終わった後の位置は数えない)
		frames += 1
		var ms: int = m.song_ms()
		var wall := (Time.get_ticks_usec() - t0) / 1000.0
		if ms < last:
			back += 1
			max_back = maxi(max_back, last - ms)
		elif ms == last:
			same += 1
		last = ms
		var d := ms - wall
		if d0 == null:
			d0 = d
		lo = minf(lo, d - d0)
		hi = maxf(hi, d - d0)
		if wall >= B.DRIFT_SETTLE_MS:  # ui/calib_view.gd と同じ見方(1 秒ごとの平均)
			if wn == 0:
				wstart = wall
			wsum += d
			wn += 1
			if wall - wstart >= B.DRIFT_WINDOW_MS:
				if base == null:
					base = wsum / wn
				wlo = minf(wlo, wsum / wn - base)
				whi = maxf(whi, wsum / wn - base)
				wsum = 0.0
				wn = 0
		if wall / 1000.0 >= next_print:
			print("壁 %8.1f ms  song_ms %6d  差の動き %+6.1f ms  最後に混ぜてから %.2f ms" % [wall, ms, d - d0,
				AudioServer.get_time_since_last_mix() * 1000.0])
			next_print += maxf(1.0, seconds / 10.0)
	print("%.1f 秒、%d フレーム: 曲の位置 − 壁の時計 の動き %+.1f 〜 %+.1f ms、戻った %d 回(最大 %d ms)、同じ値 %d 回、最後 %d ms" % [seconds, frames, lo, hi,
		back, max_back, same, last])
	print("1 秒ごとの平均(%d ms 後から)の動き %+.1f 〜 %+.1f ms" % [B.DRIFT_SETTLE_MS, wlo, whi])
	if layers_ok and last > 0:
		print("CLOCK_OK")
	m.player.stop()
	quit(0 if layers_ok and last > 0 else 1)
