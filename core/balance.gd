# 調整値。数値はここだけに置く(INV-6)。初期値は仕様書 §9.11 の目安で根拠は無い。Phase 0〜1 で測って決め、§8.2 に書く。
# Phase 0 で使うのは、刻み・1 フレームの上限・1 拍のコマ数・タイミング合わせの試作・smoke の値だけ。
extends RefCounted

const TICK_HZ := 120
const MAX_STEPS_PER_FRAME := 16
const FRAMES_PER_BEAT := 8  # 絵の 1 拍のコマ数(§9.9)。tools/art/render.py の描き出しの刻みと同じ(test_art が見る)

# タイミング合わせの試作(FR-14・R-1)。1 回の測定で数える押した数、ずれの提案の範囲と刻み(FR-15)
const CALIB_PRESSES := 64
const CALIB_MIN_VALID := 8  # これより少なければ提案しない
const OFFSET_MIN_MS := -100
const OFFSET_MAX_MS := 100
const OFFSET_STEP_MS := 5

const LAYER_OFF_DB := -80.0  # 鳴らさない層の音量
const DRIFT_SETTLE_MS := 2000.0  # 曲の位置 − 壁の時計 を見始めるまで(再生の出だしを除く)
const DRIFT_WINDOW_MS := 1000.0  # その差を平均する長さ
const DEMO_FEVER_BARS := 4  # Phase 0 の画面: 4 小節ごとに fever の層を入れ・切りする(小節の頭で)

const SMOKE_SECONDS := 1.0  # --smoke で始めてから終わるまで(§9.12)
const SMOKE_MIN_SONG_MS := 300  # --smoke の終わりに、曲の位置がここまで進んでいること
