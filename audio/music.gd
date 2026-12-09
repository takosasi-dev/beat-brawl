# 面の曲の 2 層(base・fever)を 1 つの AudioStreamSynchronized で同じ位置から鳴らし、fever の層の音量を入れ・切りする(FR-9・§4 の 4)。
# 曲の位置 song_ms() は公式の手引き「Sync the gameplay with audio and music」の式: 再生位置 + 最後に混ぜてからの時間 − 出力の遅れ(§9.5)。
# 仕様書 §2 の ui/clock の役目もここで持つ(1 か所で足りる)。
extends Node

const B := preload("res://core/balance.gd")
const LAYERS := ["base", "fever"]
const BUS := "Music"  # ui/main.gd が作る母線(無ければ Master で鳴る)

var player: AudioStreamPlayer
var sync: AudioStreamSynchronized
var layers := 0  # 読めた層の数
var fever_on := false
var length_ms := 0.0  # base の層の長さ(面の json の検査に渡す)


## dir の中の music {base, fever} を読む。2 層とも読めれば true。
func setup(dir: String, music: Dictionary) -> bool:
	sync = AudioStreamSynchronized.new()
	sync.stream_count = LAYERS.size()
	layers = 0
	for i in LAYERS.size():
		var path := dir.path_join(str(music.get(LAYERS[i], "")))
		var s := load(path) as AudioStream if ResourceLoader.exists(path) else null
		if s != null:
			sync.set_sync_stream(i, s)
			if i == 0:
				length_ms = s.get_length() * 1000.0
			layers += 1
	player = AudioStreamPlayer.new()
	player.stream = sync
	player.bus = BUS  # 曲の音量は母線で変える(再生を止めないので、音量 0 でも曲の位置は進む。AC-8)
	add_child(player)
	set_fever(false)
	return layers == LAYERS.size()


func set_fever(on: bool) -> void:
	fever_on = on
	sync.set_sync_stream_volume(1, 0.0 if on else B.LAYER_OFF_DB)


func play_from(sec: float = 0.0) -> void:
	player.play(sec)


func is_playing() -> bool:
	return player != null and player.playing


## 聞こえている曲の位置(ms、整数)。戻ることがある(手引きのとおり揺れる)。戻さない処理は core の tick_at がする。
func song_ms() -> int:
	var sec := player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	return roundi(sec * 1000.0)
