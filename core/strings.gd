# 文言。画面に出す文字はここだけに置く(INV-6)。
extends RefCounted

const TITLE := "BeatBrawl"
const SUBTITLE := "ビート殴りアクション(仮称)"
const PHASE0_NOTE := "Phase 0 の試作: 曲の位置・2 層の再生・タイミング合わせを確かめる画面です。まだ遊べません"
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
