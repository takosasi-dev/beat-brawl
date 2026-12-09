# §8.2 の材料: 面を bot の記録で通した時の world.step() 1 回・snapshot() 1 回の時間(中央値・99%・最大)を測って印字する(窓なし)。
# python tools/gd.py run res://tools/bench_step.gd [回す回数(既定 5)] [面の id(既定 1-1)。all なら全部の面で 1 回ずつ測り、step の平均が一番重い面を出す]
extends SceneTree

const B := preload("res://core/balance.gd")
const World := preload("res://core/world.gd")
const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")


static func _stats(a: Array) -> String:
	a.sort()
	var total := 0
	for x: int in a:
		total += x
	return "n=%d median=%dus p99=%dus max=%dus mean=%dus" % [a.size(), a[a.size() / 2], a[int(a.size() * 0.99)], a[-1], total / a.size()]


## 面 st を runs 回通し、[step の時間, snapshot の時間](µs の列)。
static func measure(st: Dictionary, runs: int) -> Array:
	var rec := Bot.record(st)
	var steps: Array = []
	var snaps: Array = []
	for r in runs:
		var w := World.new(st, 1)
		for inp: Dictionary in rec["inputs"]:
			w.push_input(inp)
		var target := w.tick_of(int(rec["inputs"][-1]["song_ms"])) + 10
		w._target = target  # 測るために、曲の位置の tick を先に置いて step を 1 回ずつ呼ぶ
		while w.tick < target and w.state() == "playing":
			var t0 := Time.get_ticks_usec()
			w.step()
			steps.append(Time.get_ticks_usec() - t0)
			w.events()
			t0 = Time.get_ticks_usec()
			w.snapshot()
			snaps.append(Time.get_ticks_usec() - t0)
	return [steps, snaps]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var runs := args[0].to_int() if args.size() > 0 else 5
	var id: String = args[1] if args.size() > 1 else "1-1"
	if id == "all":  # 全部の面で 1 回ずつ: step の平均で一番重い面を探す
		var worst := ""
		var worst_mean := -1.0
		for sid: String in Chart.list_ids():
			var m := measure(Chart.load_stage(sid)["stage"], 1)
			var total := 0
			for x: int in m[0]:
				total += x
			var mean := float(total) / maxi(1, m[0].size())
			print("BENCH %s step mean=%.1fus" % [sid, mean])
			if mean > worst_mean:
				worst_mean = mean
				worst = sid
		print("BENCH heaviest %s" % worst)
		id = worst
	var r := measure(Chart.load_stage(id)["stage"], runs)
	print("BENCH %s step     %s (1 tick = %dus)" % [id, _stats(r[0]), 1000000 / B.TICK_HZ])
	print("BENCH %s snapshot %s" % [id, _stats(r[1])])
	quit(0)
