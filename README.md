# BeatBrawl(仮称)

> **開発の状況: Phase 1(遊びの芯)。** 最初の面 1-1(16 小節・試しの曲)を遊べます。敵は動かない木の人形と、近づいて殴ってくる敵の 2 種だけ(形だけの絵)です。
> 被弾で体力は減りません。フィーバー・評価・タイトルや設定の画面・保存はまだありません。名前は仮称です。

![Blender の台本で描いた殴る人の 5 つの動き(上から 避ける・強い殴り・待機・弱い殴り・歩く)](docs/phase1-brawler.png)

曲の拍に合わせて殴る・避けると強くなり、拍に乗り続けるとフィーバーになる、横から見た殴り合いのアクションゲーム。Windows 用。ゲームの時計は曲の再生位置です。絵は Blender の台本で作ります。

## 遊び方

足元の輪が拍で光ります。拍の上で技を出すと強く(ぴったり・良)、外すと弱く(外れ)なります。外しても技は出ます。拍に乗った技を続けると、上の「乗り続け」の数が増えます(外れか、殴られると 0 に戻ります)。

殴ってくる敵は、頭の上に 3・2・1 と拍ごとに数えを出し、その次の拍で殴ります。その拍で避けると当たりません。曲が終わると面の終わりで、少し待つと最初からもう一度始まります。

| 動作 | キーボード | ゲームパッド |
|---|---|---|
| 歩く | A / D | 左スティック・十字キー |
| 弱い殴り(すぐ出る。3 回まで続き、3 回目は吹き飛ばす) | J | X |
| 強い殴り(押した拍の次の拍で当たる。拍に乗っていれば周りの敵も巻き込む) | K | Y |
| 避ける(短く後ろへ下がり、その間は当たらない) | L | B |

起動の引数(exe の後ろに `--` を付けて渡す。例: `BeatBrawl.exe -- --offset=-35 --shake=0`):

| 引数 | 意味 |
|---|---|
| `--offset=<ms>` | 判定のずれ(−100〜+100、5 ms 刻み。既定 0)。押した位置にだけ足します |
| `--calib` | タイミング合わせの画面(J を拍に合わせて 64 回押すと、提案するずれが出ます) |
| `--shake=0\|half\|full` | 画面の揺れ(既定 full) |
| `--no-flash` | 当たった敵の白い光を切る |

## 動かすのに要る物

| 物 | 版 |
|---|---|
| Godot | 4.7.2(Windows の書き出しテンプレートも) |
| Blender | 4.2 LTS(絵を作り直す時だけ) |
| Python | 3.11 以上と Pillow(絵をシートにまとめる時だけ。試しの曲と効果音は標準ライブラリだけで作る) |

Godot と Blender の場所は環境変数 `GODOT`・`BLENDER` で渡します(無ければ PATH の `godot`・`blender`)。どのコマンドも窓を出しません。

```
python tools/gd.py import     # 最初に 1 回(取り込み)
python tools/gd.py test       # テスト
python tools/gd.py export     # build/BeatBrawl.exe を作る
python tools/gd.py smoke      # 書き出した exe を窓なしで起動し、面 1-1 を bot の記録で通して SMOKE_OK を見る(曲の長さぶん、約 35 秒)
python tools/gd.py smoke --calib   # タイミング合わせの画面を exe で 1 秒動かす
python tools/gd.py devsmoke   # 書き出さずに、開発版の Godot で同じ smoke(実行時エラーを拾う)
python tools/gd.py art        # Blender で描き出し(art_out/)、シートにまとめる(assets/sprites/)
python tools/gd.py run res://tools/api_probe.gd        # 使う API 名がこの版の Godot にあるか
python tools/gd.py run res://tools/bench_step.gd       # 面 1-1 を bot で通した時の world.step() と snapshot() の時間
python tools/gd.py run res://tools/clock_probe.gd 10   # 曲の位置と壁の時計の差を 10 秒見る(窓なしでは音の出力が Dummy)
python tools/gd.py run res://tools/flow_probe.gd      # タイミング合わせの画面を窓なしで通す(約 100 秒)
python tools/gd.py run res://tools/input_probe.gd     # 面の画面に生の入力(歩く・弱い殴り・強い殴り・避ける)を入れて通す(約 6 秒)
python tools/gen_beat.py --bpm 120 --bars 16 --out data/stages/1-1/   # 試しの曲(base.wav・fever.wav)
python tools/gen_sfx.py       # 仮の効果音を合成(assets/sfx/)
```

## 作り

```
core/        画面に依存しないロジック(RefCounted)。world(1 面と advance_to)・beat(拍の判定と乗り続けた数)・brawler(殴る人)
             enemy_kinds(敵の拍ごとの動き)・chart(面の json の読み込みと検査)・bot(自動で遊ぶ・記録)・calib(タイミング合わせ)
             balance(数値)・strings(文言)
data/stages/ 面の json と曲の 2 層(面ごとのフォルダ。1-1 と、タイミング合わせの test)
audio/       曲の 2 層を同じ位置から鳴らし曲の位置を出す(music)・効果音(sfx)
ui/          面の画面(main)・演出(fx: 揺れ・白い光・当たりの印・判定の字)・タイミング合わせの画面(calib_view)
             シートの読み込み(sprites)・足元で立たせる絵(actor)
art_src/     Blender の台本(物ごと)と色の表(palette.py)
tools/       gd.py(入口)・art/(描き出しとシート)・gen_beat.py・gen_sfx.py・api_probe・bench_step・clock_probe・flow_probe・input_probe
tests/       自前のテストランナー(python tools/gd.py test)
```

時計は曲の再生位置です。画面は毎フレーム、聞こえている曲の位置(再生位置 + 最後に混ぜてからの時間 − 出力の遅れ)を求め、入力を渡してから、その位置の tick(1/120 秒)まで core を進めます。押した時刻は、届いたフレームの曲の位置です。

絵は「台本で形と骨と動きを組む → 背景透過の連番を描き出す → 1 枚のシートとコマの表(足元の点・印・拍の長さ)にまとめる → Godot が起動時に読む」の流れです。動きは 1 拍 = 24 コマで作り、1 拍 8 コマで描き出し、画面では曲の速さに合わせて流します。2 倍の大きさで描き、画面では半分に縮めて出します。

## ライセンス

MIT(LICENSE)。
