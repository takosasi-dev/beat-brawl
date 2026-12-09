# 面の検査(AC-2・AC-7): 同梱の全部の面を、曲の長さと合わせて検査し、bot で通して評価・被弾・倒し残し・数え 3・2・1・ボスを倒した小節を印字する。
# 区域の面(<区域>-1〜3・<区域>-b)は bot で C でない(全部倒せる)ことも見る。全部通れば STAGES_OK、無ければ終了コード 1。
# 実行: python tools/gd.py run res://tools/check_stages.gd
extends SceneTree

const Chart := preload("res://core/chart.gd")
const Bot := preload("res://core/bot.gd")
const EnemyKinds := preload("res://core/enemy_kinds.gd")
const TW := preload("res://tests/test_world.gd")
const TS := preload("res://tests/test_stage.gd")


func _initialize() -> void:
	var bad := 0
	for id: String in Chart.list_ids():
		var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chart.path_of(id)))
		var r := Chart.load_stage(id, TS.song_ms_of(id, raw))
		if not r["errors"].is_empty():
			print("NG %s %s" % [id, r["errors"]])
			bad += 1
			continue
		var st: Dictionary = r["stage"]
		var t0 := Time.get_ticks_usec()
		var rec := Bot.record(st)
		var us := Time.get_ticks_usec() - t0
		var evs: Array = rec["events"]
		var end: Dictionary = rec["snapshot"]["result"]
		var left: Array = rec["snapshot"]["enemies"].filter(func(e: Dictionary) -> bool: return e["state"] != "down").map(
			func(e: Dictionary) -> String: return "%s@%d" % [e["kind"], roundi(e["pos"][0])])
		var boss_down := "-"  # ボスを倒した小節
		var bar := 0
		for e: Dictionary in evs:
			if e["type"] == "beat":
				bar = int(e["bar"])
			elif e["type"] == "down" and EnemyKinds.is_boss(rec["snapshot"]["enemies"][int(e["id"])]["kind"]):
				boss_down = str(bar)
		var counts: Array = TW.check_counts(evs, TW.strict_counts(st))
		var area_stage: bool = RegEx.create_from_string("^\\d-[1-9b]$").search(id) != null
		var ok: bool = counts.is_empty() and (not area_stage or end.get("grade", "C") != "C")
		print("%s %s bpm=%s bars=%d grade=%s hurts=%d judged=%d perfect=%.2f good=%.2f enemies=%d left=%s jumps=%d dodges=%d staggers=%d boss_down_bar=%s bot_ms=%d counts=%s" % [
			"OK" if ok else "NG", id, st["bpm"], int(st["bars"]), end.get("grade", "-"), int(end.get("hurts", -1)), int(end.get("judged", 0)),
			float(end.get("perfect_rate", 0)), float(end.get("good_rate", 0)), rec["snapshot"]["enemies"].size(), left,
			TW.of_type(evs, "jump").size(), TW.of_type(evs, "dodge").size(), TW.of_type(evs, "stagger").size(), boss_down, us / 1000, counts])
		bad += 0 if ok else 1
	if bad == 0:
		print("STAGES_OK")
	quit(1 if bad else 0)
