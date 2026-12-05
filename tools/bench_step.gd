# §8.2 の材料: 面 1-1 を bot の記録で通した時の world.step() 1 回・snapshot() 1 回の時間(中央値・99%・最大)を測って印字する(窓なし)。
# python tools/gd.py run res://tools/bench_step.gd [回す回数(既定 5)]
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


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var runs := args[0].to_int() if args.size() > 0 else 5
	var st: Dictionary = Chart.load_stage("1-1")["stage"]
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
	print("BENCH step     %s (1 tick = %dus)" % [_stats(steps), 1000000 / B.TICK_HZ])
	print("BENCH snapshot %s" % _stats(snaps))
	quit(0)
