# Changelog

この形は [Keep a Changelog](https://keepachangelog.com/ja/1.1.0/) に従います。版は [Semantic Versioning](https://semver.org/lang/ja/) です。

## [0.0.1] - 2026-12-04

### 追加

- Phase 0 の土台: Godot 4.7.2 のプロジェクト(1280×720、Compatibility)、Windows の exe の書き出しと `--smoke`、自前のテストランナー
- 試しの曲を作る `tools/gen_beat.py`(標準ライブラリだけ。base と fever の 2 層の WAV)
- 曲の位置の取り方(再生位置 + 最後に混ぜてからの時間 − 出力の遅れ)と、2 層を 1 つの AudioStreamSynchronized で同じ位置から鳴らす再生
- タイミング合わせの試作(押した差の中央値・標準偏差・提案する判定のずれ)と、それを試す画面
- Blender の台本で作った殴る人(待機 2 拍・弱い殴り 1 拍)と、拍の長さで動かす読み込み
