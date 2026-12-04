# BeatBrawl(仮称)

> **開発の状況: Phase 0、まだ遊べない、名前は仮称。**
> いまあるのは、Godot のプロジェクト・Windows の exe の書き出し・テスト・試しの曲(2 層)と曲の位置の取り方・タイミング合わせの試作・Blender の台本で描いた殴る人(待機・弱い殴り)だけです。

![Blender の台本で描いた殴る人の 2 つの動き(上: 待機 2 拍 16 コマ、下: 弱い殴り 1 拍 8 コマ)](docs/phase0-brawler.png)

曲の拍に合わせて殴る・避けると強くなり、拍に乗り続けるとフィーバーになる、横から見た殴り合いのアクションゲーム。Windows 用。ゲームの時計は曲の再生位置です。絵は Blender の台本で作ります。

## 動かすのに要る物

| 物 | 版 |
|---|---|
| Godot | 4.7.2(Windows の書き出しテンプレートも) |
| Blender | 4.2 LTS(絵を作り直す時だけ) |
| Python | 3.11 以上と Pillow(絵をシートにまとめる時だけ。試しの曲は標準ライブラリだけで作る) |

Godot と Blender の場所は環境変数 `GODOT`・`BLENDER` で渡します(無ければ PATH の `godot`・`blender`)。どのコマンドも窓を出しません。

```
python tools/gd.py import     # 最初に 1 回(取り込み)
python tools/gd.py test       # テスト
python tools/gd.py export     # build/BeatBrawl.exe を作る
python tools/gd.py smoke      # 書き出した exe を窓なしで 1 秒動かし、終了コード 0 を確かめる
python tools/gd.py art        # Blender で描き出し(art_out/)、シートにまとめる(assets/sprites/)
python tools/gd.py run res://tools/api_probe.gd        # 使う API 名がこの版の Godot にあるか
python tools/gd.py run res://tools/clock_probe.gd 10   # 曲の位置と壁の時計の差を 10 秒見る(窓なしでは音の出力が Dummy)
python tools/gd.py run res://tools/flow_probe.gd      # 下の画面を窓なしで通す(拍 + 30 ms で押し、測定 2 回と曲の終わりまで。約 100 秒)
python tools/gen_beat.py --bpm 120 --bars 32 --out data/stages/test/   # 試しの曲(base.wav・fever.wav)
```

## Phase 0 の画面(exe をそのまま開く)

試しの曲(120 BPM・32 小節)が鳴り、4 小節ごとに fever の層が入ったり切れたりします。足元の輪が拍で光ります。J(ゲームパッドは X)を拍に合わせて押すと殴り、押した時刻と一番近い拍との差を数えます。64 回で 1 回の測定が終わり、中央値・標準偏差・提案する判定のずれが出ます。Space(ゲームパッドは A)で、そのずれを足して 2 回目を測ります(曲は頭から)。結果は画面と `user://r1_results.txt`(測定ごとと曲の終わりに 1 件ずつ。押した差の全部も入る)に出ます。「曲の位置 − 壁の時計」は、始めて 2 秒後から 1 秒ごとに平均した値の動きです。

## 作り

```
core/        画面に依存しないロジック(乱数・調整値・文言・拍の位置・タイミング合わせ)
audio/       曲の 2 層を同じ位置から鳴らし、曲の位置を出す(music.gd)
ui/          画面。シートの読み込み(sprites.gd)と、足元で立たせ拍の長さで動かす絵(actor.gd)
data/stages/ 面の json と曲(いまは試しの曲だけ)
art_src/     Blender の台本(物ごと)と色の表(palette.py)
tools/art/   render.py(Blender で描き出す)・pack.py(シートと表にまとめる)
assets/sprites/  シートの PNG とコマの表の JSON
tests/       自前のテストランナー(python tools/gd.py test)
```

絵は「台本で形と骨と動きを組む → 背景透過の連番を描き出す → 1 枚のシートとコマの表(足元の点・印・拍の長さ)にまとめる → Godot が起動時に読む」の流れです。動きは 1 拍 = 24 コマで作り、1 拍 8 コマで描き出し、画面では曲の速さに合わせて流します。2 倍の大きさで描き、画面では半分に縮めて出します。

## ライセンス

MIT(LICENSE)。
