# 調整値。数値はここだけに置く(INV-6)。初期値は仕様書 §9.11 の目安で根拠は無い。Phase 1 で依頼者が遊んで決め、§8.2 に書く。
# 「§9.11 に無い」と書いた値は、Phase 1 の担当が置いた仮の値(依頼者に見てもらう)。距離は px(画面 1 m = 80 px)、時間は tick か ms。
extends RefCounted

const TICK_HZ := 120
const MAX_STEPS_PER_FRAME := 16
const FRAMES_PER_BEAT := 8  # 絵の 1 拍のコマ数(§9.9)。tools/art/render.py の描き出しの刻みと同じ(test_art が見る)

# --- 拍の判定(§9.6・§9.11)
const PERFECT_MS := 40
const GOOD_MS := 100
const TIMING_MUL := {"miss": 0.5, "good": 1.0, "perfect": 1.5}  # OFFBEAT_MUL・ON_BEAT_MUL
const COUNTER_MUL := 2.0  # 見切り避けの次の技(押した時に使い切る。空振りでも)
const FEVER_STREAK := 16  # 入っていない間に拍に乗った数
const FEVER_BARS := 8
const FEVER_MUL := 2.0
const HITSTOP_TICKS := {"miss": 0, "good": 2, "perfect": 4}  # 外れの 0 は §9.11 に無い(外れは手応えも弱く。D-3)
const HITSTOP_HEAVY_ADD := 2
const PLAYER_HP := 5
const HURT_INVULN_TICKS := 36  # 被弾の後の短い無敵(300 ms。§9.11 に無い)。1 拍(120 BPM で 60 tick)より短くし、twin の 2 体目の殴りを消さない
const S_PERFECT_RATE := 0.6  # 評価(§9.10)
const A_GOOD_RATE := 0.7

# --- 面(§9.11 に無い)。1 画面の横 1 列。core の x は画面の px、床は ui が描く
const STAGE_MIN_X := 80.0
const STAGE_MAX_X := 1200.0
const PLAYER_START_X := 400.0
# 面の検査(Phase 3。§9.11 に無い)。MAX_BPM: これより速いと、被弾の無敵(HURT_INVULN_TICKS)が twin の 2 体目の殴り(1 拍後の窓)を消す
# (窓の始まり ≥ 1 回目の窓の終わり + 無敵 ⇔ 7200 / bpm ≥ 13 + 36)。LAST_WAVE_MARGIN_BARS: 最後の波から曲の終わりまでの小節の最小(倒し残しの C を面の作りで避ける)
const MAX_BPM := 146.0
const LAST_WAVE_MARGIN_BARS := 4

# --- 殴る人(§9.11 に無い)
const WALK_SPEED := 300.0  # px/秒
const LIGHT_REACH := 120.0  # 前へ届く距離(足元の x の差)
const LIGHT_BACK := 20.0  # 少し後ろ(重なっている敵)にも当たる
const LIGHT_DAMAGE := [1.0, 1.0, 2.0]  # 弱い殴りの 1・2・3 回目(3 回目は吹き飛ばす。FR-2)
const LIGHT_LOCK_TICKS := 18  # 弱い殴りの後、次の技・歩くを受けない(150 ms)
const LIGHT_CHAIN_BEATS := 1.5  # 前の弱い殴りからこの拍の数の内なら 2・3 回目に数える
const HEAVY_DAMAGE := 3.0
const HEAVY_REACH := 140.0  # 拍を外した強い殴りは前の 1 体だけ
const HEAVY_WIDE := 220.0  # 拍に乗った強い殴りは前後のこの距離の敵を全部巻き込む(FR-3)
const HEAVY_RECOVER_TICKS := 24  # 当たった後に動けない(200 ms)
const DODGE_TICKS := 24  # 後ろへ下がる長さ(200 ms)。この間は無敵(FR-4)
const DODGE_DIST := 130.0
const DODGE_RECOVER_TICKS := 6  # 下がり終えてから次の技まで
const JUMP_BEATS := 1.0  # 跳んでから降りるまでの拍の数(FR-1。Phase 3 で足した。拍の長さで作る D-8 と同じ考え)
const JUMP_HEIGHT := 110.0  # 一番高い所(px)
const JUMP_CLEAR := 40.0  # この高さ以上に居れば、床を払う殴り(突進)は届かない。ほかの殴りは宙でも当たる

# --- 敵(§9.8。§9.11 に無い)。ENEMY_HIT_MS は §9.11
const ENEMY_HIT_MS := 120
const ENEMY_HP := {"dummy": 16.0, "puncher": 6.0, "rusher": 6.0, "guard": 8.0, "drummer": 6.0, "twin": 4.0, "boss_1": 300.0,
	"boss_2": 320.0, "boss_3": 340.0, "boss_4": 400.0}  # 木の人形は最初の 4 小節を殴り続けられる固さ
# 数えの刻み(半拍の数)。普段は 1 拍ずつ 3・2・1(殴るまで 3 拍)。drummer が叩いている間に始めた数えは半拍ずつ(殴るまで 1.5 拍。§9.8「2 拍に縮む」の読み方。
# INV-4 の 3・2・1 を保って刻みを半拍にする形で決定 2026-12-05)
const COUNT_HALVES := 2
const COUNT_HALVES_DRUM := 1
const TELEGRAPH_MIN_HALVES := 3  # 数えの 3 から殴るまでの最短(半拍)。全部の攻撃でこれ以上(テストが見る)
const RUSH_EVERY_BEATS := 8  # rusher は 2 小節に 1 回(§9.8)
const RUSH_COUNT_AT := 4  # 出てから何拍目(周期の中)に数えを始めるか
const RUSH_TICKS := 30  # 面の端から端まで横切る長さ(250 ms)
const GUARD_BREAK_BEATS := 4  # 強い殴りで崩れた構えが戻るまで
const PUNCHER_STEP := 110.0  # 1 拍で歩く距離
const PUNCHER_STEP_TICKS := 24  # その距離を何 tick で歩くか(拍の頭から)
const PUNCHER_RANGE := 100.0  # ここまで近づいたら数えを始める
const PUNCHER_REACH := 140.0  # 殴りの届く距離(前へ)
# ボス(§9.8 の boss_1〜4、形と攻撃は担当のおすすめの案。型の切り替えの小節は面の json の boss_phases)。ボスごとに使う型
const BOSSES := ["boss_1", "boss_2", "boss_3", "boss_4"]
# 型の全部: 拳(近づいて殴る)・地鳴らし(床ぜんぶ。跳ぶか避ける)・速い拳(半拍の数えで殴る)・
# 構え(前からの弱い殴りを受けず拳で殴る。強い殴りで崩れる)・突進(面の端まで横切る。跳ぶか避ける)・太鼓(殴らず、ほかの敵の数えを縮める)
const BOSS_FORMS := ["fist", "slam", "fast", "guard", "charge", "drum"]
const BOSS_PHASES := {  # ボスごとに使う型(Phase 4 の案。区域 1 石拳・2 鉄盾・3 大太鼓・4 拍王)
	"boss_1": ["fist", "slam", "fast"],
	"boss_2": ["guard", "charge", "fast"],
	"boss_3": ["drum", "slam", "charge"],
	"boss_4": ["fist", "guard", "charge", "drum", "slam", "fast"],
}
const BOSS_FIST_REACH := 170.0  # 拳の届く距離(前へ)
const BOSS_SLAM_EVERY_BEATS := 4  # 地鳴らしの型: 型に入った拍から、この拍ごとに数えを始める(3 拍の数え + 床を払う)
const BOSS_CHARGE_EVERY_BEATS := 8  # 突進の型: 型に入った拍から、この拍ごとに数えを始める(3 拍の数え + 端まで横切る)
const KNOCK_SPEED := 900.0  # 吹き飛ばしの初めの速さ(px/秒)
const KNOCK_DECEL := 3600.0  # 吹き飛ばしの減り(px/秒²)

# --- タイミング合わせ(FR-14・R-1)。1 回の測定で数える押した数、ずれの提案の範囲と刻み(FR-15)
const CALIB_PRESSES := 32  # FR-14 の 32 回(Phase 0 の R-1 の測定は 64 回だった)
const CALIB_MIN_VALID := 8  # これより少なければ提案しない
const OFFSET_MIN_MS := -100
const OFFSET_MAX_MS := 100
const OFFSET_STEP_MS := 5

# --- 区域と保存(Phase 3。§9.12・FR-16。§9.11 に無い)
const AREAS := 4  # 区域の数(§1)。Phase 3 は区域 1 だけ面がある
const STAGES_PER_AREA := 3  # 区域ごとの普通の面の数。その後にボス面(id は <区域>-b)
const UNLOCK_GRADE := "B"  # 前の面の最高がこれ以上で次の面が開く。ボス面なら次の区域(§1「評価で次が開く」の閾値。仕様書に無い)
const DEFAULT_MUSIC := 0.8  # 曲の音量(0〜1)の初期
const DEFAULT_SFX := 0.8  # 効果音の音量の初期
const VOLUME_STEP := 0.1
const SHAKE_ORDER := ["full", "half", "0"]  # 設定の画面で押すたびに替わる順

const LAYER_OFF_DB := -80.0  # 鳴らさない層の音量
const DRIFT_SETTLE_MS := 2000.0  # 曲の位置 − 壁の時計 を見始めるまで(再生の出だしを除く)
const DRIFT_WINDOW_MS := 1000.0  # その差を平均する長さ

# --- 画面の演出(共通 §4。ui だけが使う。時間は ms)
const SHAKE_LEVELS := {"0": 0.0, "half": 0.5, "full": 1.0}  # 設定の画面で選ぶ(共通 §4)
const SHAKE_HIT := {"miss": 0.0, "good": 4.0, "perfect": 7.0}  # 当たりの揺れ(px)
const SHAKE_HEAVY_ADD := 5.0
const SHAKE_HURT := 8.0
const SHAKE_MS := 200
const FLASH_MS := 70  # 白く光る長さ(1 コマ強)
const SPARK_MS := 260  # 当たりの印(ぴったり・良・外れで色と形を変える。FR-5)
const JUDGE_TEXT_MS := 450  # 押した時の判定の字
const DOWN_FADE_MS := 600
const BUMP_MS := 200  # 乗り続けた数の字が跳ねる
const BUMP_SCALE := 0.45
const STAGE_END_WAIT_MS := 2500  # 面が終わってから結果の画面まで・倒れてから最初からやり直すまで
const NO_AUDIO_MS := 2000  # 曲が鳴っているのに曲の位置がこの長さ進まなければ「音の出力が見つからない」(§10)
const SONG_END_SLACK_MS := 1000  # 曲が止まった時、面の長さのこの手前まで来ていれば曲の終わりと見る(それより前なら出力が無い)
const BOSS_TEXT_MS := 1200  # ボスの型が替わった時の大きな字
const RESULT_INPUT_DELAY_MS := 700  # 結果の画面は、出てからこの間は決定を受けない(面の最後の押しが漏れない)
const SFX_VOLUME_DB := -6.0
const SFX_VOICES := 8
const BOT_EARLY_MS := 25  # bot が避けるを敵の殴る拍より早く押す長さ
const BOT_JUMP_EARLY_MS := 150  # bot が地鳴らしの拍より早く跳ぶ長さ

const SMOKE_TIMEOUT_SECONDS := 480.0  # --smoke の打ち切り(1-1 の 152 秒の曲を実時間で流し、ほかの画面と区域の解放の鎖も通す)
const SMOKE_STAGE_SECONDS := 220.0  # smoke で 1-1 が結果の画面になるまで待つ上限
const SMOKE_CALIB_SECONDS := 3.0  # smoke でタイミング合わせの画面で押し続ける長さ
const SMOKE_SONG_MS := 1500  # 区域の解放の鎖で、各区域の最初の面とボス面の曲の位置がここまで進むのを見る
