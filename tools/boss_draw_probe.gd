# ボスの形だけの絵(ui/stage_view.gd の _draw_boss・_draw_boss_hud)を窓なしで通す: ボス面 1-b〜4-b を bot で進め、ボスの状態・構え・殴りの形の
# 組み合わせが初めて出た snapshot を面の画面に入れて描かせる(拳・構え・崩れ・突進・太鼓・地鳴らし・速い拳・拍王の冠)。曲の頭の数秒しか流さない smoke では届かない所。
# 実行: python tools/gd.py run res://tools/boss_draw_probe.gd   描いた回数と組み合わせを印字し、SCRIPT ERROR が無く全部の型を描けば BOSS_DRAW_OK。
extends SceneTree

const B := preload("res://core/balance.gd")
const Main := preload("res://ui/main.gd")
const StageView := preload("res://ui/stage_view.gd")
const Sprites := preload("res://ui/sprites.gd")
const World := preload("res://core/world.gd")
const Bot := preload("res://core/bot.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")


func _initialize() -> void:
	_run.call_deferred()


## 面 st を bot で通し、ボスの {状態・構え・殴りの形・型} の組み合わせが初めて出た snapshot の列。
static func boss_snaps(st: Dictionary) -> Array:
	var w := World.new(st, 1)
	var bot := Bot.new(st)
	var seen := {}
	var out: Array = []
	var ms := Bot.START_MS
	var snap := w.snapshot()
	while w.state() == "playing":
		w.push_input(bot.decide(snap, ms))
		w.advance_to(ms)
		w.events()
		snap = w.snapshot()
		for e: Dictionary in snap["enemies"]:
			if EnemyKinds.is_boss(e["kind"]):
				var key := "%s/%s/%s/%s/%s" % [snap["boss_phase"], e["state"], e["guard"], e["attack"], e["count"] != null]
				if not seen.has(key):
					seen[key] = true
					out.append(snap)
		ms += 17
	return out


func _run() -> void:
	Main.register_inputs()
	Main.ensure_buses()
	var ok := true
	var phases_drawn := {}
	for a in range(1, B.AREAS + 1):
		var id := "%d-b" % a
		var v: Node2D = StageView.new()
		v.stage_id = id
		v.stage = StageView.load_checked(id)["stage"]
		v.sheet = Sprites.load_sheet("brawler")
		root.add_child(v)
		await process_frame
		v.music.player.stop()
		v.process_mode = Node.PROCESS_MODE_DISABLED  # 曲の位置で snapshot を上書きさせない(描くのは止まらない)
		var snaps := boss_snaps(v.stage)
		var before: int = v.draws
		for s: Dictionary in snaps:
			v.snap = s
			v.view.queue_redraw()
			v.top.queue_redraw()
			await process_frame
			phases_drawn[s["boss_phase"]] = true
		var drawn: int = v.draws - before
		print("BOSS_DRAW %s combos=%d drawn=%d" % [id, snaps.size(), drawn])
		ok = ok and drawn >= snaps.size() and snaps.size() >= B.BOSS_PHASES["boss_%d" % a].size()
		v.queue_free()
		await process_frame
	print("BOSS_DRAW phases=%s" % [phases_drawn.keys()])
	ok = ok and B.BOSS_FORMS.all(func(p: String) -> bool: return phases_drawn.has(p))
	if ok:
		print("BOSS_DRAW_OK")
	quit(0 if ok else 1)
