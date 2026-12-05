# シートの絵を足元の点で立たせる AnimatedSprite2D。ノードの位置 = 足元。左向きは flip_h(足元の点も左右を返す)。
# 印(marks)の付いたコマに入ると mark を出す(演出の時刻合わせ用)。拍の長さの動きは曲の速さで流す(D-8)。
# 写し元: knock-chain の ui/actor.gd(コミット 242bcba)。play_beats・show_beat・show_frame を足した。
extends AnimatedSprite2D

signal mark(name: String)

var sheet: Dictionary = {}
var frames_seen := 0  # コマが切り替わった回数(--smoke で「動いた」を確かめる)


func setup(data: Dictionary, anim: String, facing: int = 1) -> void:
	sheet = data
	sprite_frames = data["frames"]
	centered = false
	scale = Vector2.ONE * float(data["scale"])
	flip_h = facing < 0
	frame_changed.connect(_on_frame_changed)
	play(anim)
	_place()


## 拍の長さの動き(beats あり)を 1 回、beats × 60 / bpm 秒で流す(D-8)。
func play_beats(anim: String, bpm: float) -> void:
	var sec: float = float(sheet["beats"][anim]) * 60.0 / bpm
	play(anim)
	frame = 0
	speed_scale = sprite_frames.get_frame_count(anim) / sec / sprite_frames.get_animation_speed(anim)
	_place()


## 止めたまま、曲の拍の位置(0 拍目からの拍の数)に合うコマを出す(待機を曲に揃える)。
func show_beat(anim: String, beat: float) -> void:
	if animation != anim or is_playing():
		stop()
		animation = anim
	var count := sprite_frames.get_frame_count(anim)
	var beats: float = sheet["beats"][anim]
	var f := clampi(floori(fposmod(beat, beats) / beats * count), 0, count - 1)
	if f != frame:
		frame = f
	_place()


## 止めたまま、動きのコマ f を出す(面の画面: どのコマかは snapshot の進みから決める)。
func show_frame(anim: String, f: int, facing: int) -> void:
	if animation != anim or is_playing():
		stop()
		animation = anim
	var c := clampi(f, 0, sprite_frames.get_frame_count(anim) - 1)
	if c != frame:
		frame = c
	flip_h = facing < 0
	_place()


func _on_frame_changed() -> void:
	frames_seen += 1
	_place()
	for m: String in sheet["marks"][animation][frame]:
		mark.emit(m)


func _place() -> void:
	var pivot: Vector2 = sheet["pivots"][animation][frame]
	var size: Vector2 = sheet["size"][animation][frame]
	offset = Vector2(-(size.x - pivot.x) if flip_h else -pivot.x, -pivot.y)
