# 文言。画面に出す文字はここだけに置く(INV-6)。
extends RefCounted

const TITLE := "BeatBrawl"
const SUBTITLE := "ビート殴りアクション(仮称)"
const PHASE0_NOTE := "タイミング合わせの画面(Phase 0 の試作)。出た「提案するずれ」は、起動引数 --offset=<ms> で面に渡せます"
const HOW := "J(パッドは X)を拍に合わせて押す。%d 回で 1 回の測定が終わる"
const RUN_LABELS := ["測定 1(合わせの前、ずれ 0 ms)", "測定 2(合わせの後、ずれ %+d ms)"]
const RUN_STATUS := "%s  %d / %d 回  直前の差 %s"
const RUN_DONE := "%s: %d 回  中央値 %+.1f ms  標準偏差 %.1f ms"
const SUGGEST := "提案するずれ: %+d ms(Space(パッドは A)で測定 2 を始める。曲は頭から)"
const NO_SUGGEST := "押した数が少なく、ずれを提案できない(Space(パッドは A)でやり直す)"
const ALL_DONE := "測定 1 と 2 が終わりました。結果は次のファイルにも書きました"
const CLOCK := "曲の位置 %d ms  拍 %d  小節 %d  出力の遅れ %.1f ms  fever の層 %s"
const DRIFT := "曲の位置 − 壁の時計(2 秒後から、1 秒ごとの平均の動き) %+.1f 〜 %+.1f ms"
const SONG_END := "曲の終わり: 曲の位置 − 壁の時計 の動き %+.1f 〜 %+.1f ms"
const ON := "入"
const OFF := "切"
const NO_STAGE := "data/stages/test/test.json か曲を読めない"
const NO_SHEET := "assets/sprites/brawler.json を読めない"
const ANIM_LABELS := {"idle": "待機(2 拍)", "light": "弱い殴り(1 拍)"}

# --- 面の画面(Phase 1)
const HUD_STAGE := "面 %s  小節 %d / %d"
const HUD_STREAK := "%d"
const HUD_STREAK_LABEL := "乗り続け"
const HUD_OFFSET := "判定のずれ %+d ms"
const JUDGE := {"perfect": "ぴったり", "good": "良", "miss": "外れ"}
const STAGE_END := "面の終わり"
const STAGE_RESTART := "最初からもう一度"
const STAGE_ERROR := "面を読めない"
const CONTROLS := "A / D 歩く   J 弱い殴り   K 強い殴り(次の拍で当たる)   L 避ける   (パッド: スティック・X・Y・B)"

# --- Phase 2(フィーバー・被弾・見切り避け・評価)
const HUD_HP := "体力"
const FEVER := "フィーバー"
const FEVER_LEFT := "あと %d 小節"
const COUNTER := "見切り!"
const COUNTER_READY := "次の技 ×%d"
const GUARDED := "ガード"
const GUARD_BREAK := "崩れた!"
const FAILED := "倒れた"
const FAILED_RESTART := "曲の最初からやり直し"
const GRADE := "評価 %s"
const RESULT_LINE := "ぴったり %d%%   良以上 %d%%   被弾 %d   倒し残し %s"
const YES := "なし"
const NO := "あり"
