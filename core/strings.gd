# 文言。画面に出す文字はここだけに置く(INV-6)。
# 文言を足したら tools/subset_font.py を回し直す(同梱の字体はここの文字に絞ってある。tests/test_font.gd が見る)。
extends RefCounted

const TITLE := "BeatBrawl"
const SUBTITLE := "ビート殴りアクション(仮称)"
const ON := "入"
const OFF := "切"
const BACK := "もどる"

# --- タイトル(Phase 3)
const START := "はじめる"
const SETTINGS := "設定"
const QUIT := "終わる"
const SAVE_BROKEN := "保存を読めなかったので、新しく始めました(古い物は save.broken.json に残しました)"
const NO_AUDIO := "音の出力が見つからない。曲の位置が進まないので遊べません(出力の機器をつないで、もう一度はじめる)"
const VERSION := "版 %s"
const HOW_TO := "決定 Enter・Space(パッド A)  もどる Esc(パッド B)  選ぶ 矢印(十字キー)"

# --- 区域選択
const AREA_TITLE := "区域を選ぶ"
const AREA_TAB := "区域 %d"
const AREA_LOCKED := "区域 %d(前の区域のボスを %s 以上で開く)"
const AREA_NONE := "区域 %d(まだ無い)"
const STAGE_NAMES := {"1-1": "はじまりの路地", "1-2": "高架下", "1-3": "市場の太鼓", "1-b": "石拳の門",
	"2-1": "夕暮れの埠頭", "2-2": "倉庫街", "2-3": "クレーンの下", "2-b": "鉄盾の桟橋",
	"3-1": "提灯通り", "3-2": "屋台の列", "3-3": "櫓の下", "3-b": "大太鼓の境内",
	"4-1": "非常階段", "4-2": "給水塔", "4-3": "嵐の屋上", "4-b": "拍王の塔"}
const BOSS_TAG := "ボス"
const STAGE_ROW := "%s  %s%s   %s"
const NOT_PLAYED := "まだ遊んでいない"
const STAGE_LOCKED := "前の面を評価 %s 以上で開く"
const BEST := "最高 %s(ぴったり %d%%・良以上 %d%%)"
const STAGE_ERROR := "面を読めない"

# --- 面の画面(Phase 1〜)
const HUD_STAGE := "%s %s  小節 %d / %d"
const HUD_STREAK := "%d"
const HUD_STREAK_LABEL := "乗り続け"
const HUD_OFFSET := "判定のずれ %+d ms"
const JUDGE := {"perfect": "ぴったり", "good": "良", "miss": "外れ"}
const STAGE_END := "面の終わり"
const CONTROLS := "%s / %s 歩く   %s 跳ぶ   %s 弱い殴り   %s 強い殴り(次の拍で当たる)   %s 避ける   %s 一時停止"
const HUD_HP := "体力"
const FEVER := "フィーバー"
const FEVER_LEFT := "あと %d 小節"
const COUNTER := "見切り!"
const COUNTER_READY := "次の技 ×%d"
const GUARDED := "ガード"
const GUARD_BREAK := "崩れた!"
const STAGGER := "崩した!"
const FAILED := "倒れた"
const FAILED_RESTART := "曲の最初からやり直し"
const GRADE := "評価 %s"
const RESULT_LINE := "ぴったり %d%%   良以上 %d%%   被弾 %d   倒し残し %s"
const YES := "なし"
const NO := "あり"
const BOSS_NAMES := {"boss_1": "石拳", "boss_2": "鉄盾", "boss_3": "大太鼓", "boss_4": "拍王"}
const BOSS_PHASE_NAMES := {"fist": "拳", "slam": "地鳴らし", "fast": "速い拳", "guard": "構え", "charge": "突進", "drum": "太鼓"}
const BOSS_HUD := "%s  型 %s"
const COUNT_IN := "%d"

# --- 結果
const RESULT_TITLE := "%s %s の結果"
const NEW_BEST := "最高を更新"
const PREV_BEST := "これまでの %s"
const STAGE_OPENED := "次の面 %s %s が開いた"
const AREA_OPENED := "区域 %d が開いた"
const NEXT := "次の面へ"
const RETRY := "もう一度"
const TO_AREA := "区域選択へ"

# --- 一時停止
const PAUSE_TITLE := "一時停止"
const RESUME := "続ける(1 小節数えてから)"
const RESTART := "最初からやり直す"
const PAUSE_FOCUS := "窓から離れたので止めました"
const PAUSE_PAD := "ゲームパッドが抜けたので止めました"

# --- 設定
const SET_MUSIC := "曲の音量"
const SET_SFX := "効果音の音量"
const SET_SHAKE := "画面の揺れ"
const SET_FLASH := "白い光"
const SET_OFFSET := "判定のずれ"
const SET_OFFSET_NOTE := "判定のずれは押した位置にだけ足します。遅めに押す癖があれば − に(タイミング合わせで提案が出ます)"
const SET_CALIB := "タイミング合わせ"
const SET_KEYS := "キーの割り当て"
const SHAKE_NAMES := {"full": "普通", "half": "半分", "0": "なし"}
const VOLUME := "%d%%"
const OFFSET_VALUE := "%+d ms"

# --- キーの割り当て
const KEYS_TITLE := "キーの割り当て"
const KEYS_GUIDE := "変えたい動作を選び、次に押したキーにします(Esc・パッド B でやめる)。ゲームパッドの割り当ては変わりません"
const KEYS_RESET := "初期に戻す"
const KEYS_WAIT := "キーを押す"
const KEY_ROW := "%s   %s"
const ACTION_NAMES := {"move_left": "左へ歩く", "move_right": "右へ歩く", "jump": "跳ぶ", "light": "弱い殴り", "heavy": "強い殴り",
	"dodge": "避ける", "pause": "一時停止"}

# --- タイミング合わせ(FR-14)
const CALIB_TITLE := "タイミング合わせ"
const CALIB_HOW := "曲の拍(足元の輪が一番大きい時)に合わせて %s(パッド X)を %d 回押す。終わると判定のずれの提案が出ます"
const CALIB_STATUS := "%d / %d 回   直前の差 %s"
const CALIB_DIFF := "%+.0f ms"
const CALIB_NO_DIFF := "まだ"
const CALIB_DONE := "%d 回   中央値 %+.1f ms   標準偏差 %.1f ms"
const CALIB_SUGGEST := "提案する判定のずれ %+d ms(今は %+d ms)"
const CALIB_NO_SUGGEST := "押した数が少なく、提案できない"
const CALIB_APPROVE := "このずれにする"
const CALIB_AGAIN := "やり直す"
const CLOCK := "曲の位置 %d ms  拍 %d  小節 %d  出力の遅れ %.1f ms"
const DRIFT := "曲の位置 − 壁の時計(2 秒後から、1 秒ごとの平均の動き) %+.1f 〜 %+.1f ms"
const NO_STAGE := "data/stages/test/test.json か曲を読めない"
