# 効果音の再生。assets/sfx/*.wav(tools/gen_sfx.py が作る仮の音)を読み、プレイヤーを順繰りに使って重ねて鳴らす。
# 同じ音を同じフレームに重ねない(共通 §4)。知らない名前・読めないファイルは音なしで続ける。
# 写し元: knock-chain の audio/sfx.gd(コミット acc40f8。その元は parry-duel の df8197f)。音の名前をこのゲームの物にした。
extends Node

const B := preload("res://core/balance.gd")
const NAMES: Array = ["hit_good", "hit_perfect", "hit_miss", "heavy", "dodge", "swing", "hurt", "down"]

var dir := "res://assets/sfx/"
var played := 0  # 再生を始めた回数(テストと smoke が読む)

var _streams := {}
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _frame := -1
var _this_frame := {}


func _ready() -> void:
	for sound_name: String in NAMES:
		var path := dir + sound_name + ".wav"
		if ResourceLoader.exists(path):
			var stream := load(path) as AudioStream
			if stream != null:
				_streams[sound_name] = stream
	for i in B.SFX_VOICES:
		var voice := AudioStreamPlayer.new()
		voice.volume_db = B.SFX_VOLUME_DB
		voice.bus = "SFX"  # 効果音の音量は母線で変える(ui/main.gd が作る。無ければ Master)
		add_child(voice)
		_voices.append(voice)


## 鳴らしたら真。同じフレームにもう鳴らした音は鳴らさない。
func play(sound_name: String) -> bool:
	var f := Engine.get_process_frames()
	if f != _frame:
		_frame = f
		_this_frame.clear()
	if _this_frame.has(sound_name) or not _streams.has(sound_name):
		return false
	_this_frame[sound_name] = true
	var voice := _voices[_next]
	_next = (_next + 1) % _voices.size()
	voice.stream = _streams[sound_name]
	voice.play()
	played += 1
	return true
