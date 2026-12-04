"""試しの曲(拍がはっきりした太鼓)を base と fever の 2 層の WAV で書く(仕様書 FR-20)。標準ライブラリだけ・乱数は種を固定(何度回しても同じバイト列)。
16bit PCM・モノラル・22050 Hz。最初の拍はファイルの頭(面の json の offset_ms = 0)。2 本は同じ長さ = 小節の数 × 4 拍。
写し元: parry-duel の tools/gen_sfx.py(コミット df8197f)の tone・hiss・norm・drive・thump。

    python tools/gen_beat.py --bpm 120 --bars 32 --out data/stages/test/

base: 毎拍のキック(小節の頭は高い木の音を重ねる)+ 2・4 拍のスネア。fever: 8 分の裏のハイハット + 2・4 拍のクラップ。
2・4 拍は両方の層に音があるので、層がずれると打音が二重に聞こえる(耳で確かめる時の目印)。
"""

import argparse
import math
import random
import struct
import sys
import wave
from pathlib import Path

RATE = 22050  # 32 小節で 1 本 2.8 MB。44100 だと 2 倍
TAU = 2 * math.pi
RELEASE = int(0.003 * RATE)  # 部品の尻を切る時の短い下り


def silence(dur):
    return [0.0] * int(dur * RATE)


def tone(buf, at, dur, f0, f1=None, gain=1.0, decay=0.0, bend=1.0):
    """正弦波 1 本を buf に足す。f0→f1 へ指数で滑り、exp(-decay*t) で消える。位相 0 から始めるので立ち上がりは 1 サンプル目から。"""
    f1 = f1 or f0
    start = int(at * RATE)
    n = min(int(dur * RATE), len(buf) - start)
    phase = 0.0
    for i in range(n):
        t = i / RATE
        e = gain * math.exp(-decay * t) * min(1.0, (n - i) / RELEASE)
        buf[start + i] += e * math.sin(phase)
        phase += TAU * f0 * (f1 / f0) ** ((i / n) ** bend) / RATE


def hiss(rng, buf, at, dur, f0, f1, q, gain=1.0, decay=0.0, mode=1):
    """帯域を f0→f1 へ動かしたノイズを buf に足す(状態変数フィルター)。mode: 0 低域・1 帯域・2 高域。"""
    start = int(at * RATE)
    n = min(int(dur * RATE), len(buf) - start)
    low = band = 0.0
    for i in range(n):
        f = 2 * math.sin(math.pi * min(f0 * (f1 / f0) ** (i / n), 0.3 * RATE) / RATE)
        damp = min(1.0 / q, 2.0 / f - 0.5 * f - 0.05)  # これを超えるとフィルターが発散する
        high = rng.random() * 2 - 1 - low - damp * band
        band += f * high
        low += f * band
        e = math.exp(-decay * i / RATE) * min(1.0, (n - i) / RELEASE)
        buf[start + i] += gain * e * (low, band, high)[mode]


def norm(buf):
    peak = max(abs(s) for s in buf)
    return [s / peak for s in buf]


def drive(buf, amount):
    return [math.tanh(s * amount) for s in buf]


def kick():
    body = silence(0.28)
    tone(body, 0, 0.28, 150, 48, decay=11, bend=0.45)
    tone(body, 0, 0.17, 300, 96, gain=0.5, decay=16, bend=0.45)
    return drive(norm(body), 2.2)


def accent():
    """小節の頭に重ねる木の音(小節が分かるように)。"""
    buf = silence(0.09)
    tone(buf, 0, 0.09, 1250, gain=1.0, decay=45)
    tone(buf, 0, 0.09, 1870, gain=0.5, decay=60)
    return norm(buf)


def snare(rng):
    buf = silence(0.22)
    tone(buf, 0, 0.12, 210, 170, gain=0.6, decay=28)
    hiss(rng, buf, 0, 0.22, 4200, 2600, 1.2, gain=1.0, decay=18, mode=1)
    return norm(buf)


def hat(rng):
    buf = silence(0.06)
    hiss(rng, buf, 0, 0.06, 7000, 7000, 0.8, decay=70, mode=2)
    return norm(buf)


def clap(rng):
    """3 回の細かい打ち + 尾(手を叩く音)。最初の打ちは頭から。"""
    buf = silence(0.2)
    for k, at in enumerate((0.0, 0.011, 0.022)):
        hiss(rng, buf, at, 0.2 - at if k == 2 else 0.012, 1600, 1300, 2.0, gain=1.0, decay=25 if k == 2 else 0, mode=1)
    return norm(buf)


def put(dst, src, at, gain):
    end = min(len(dst), at + len(src))
    dst[at:end] = [d + s * gain for d, s in zip(dst[at:end], src)]


def beat_sample(k, bpm):
    return round(k * 60 * RATE / bpm)


def build(bpm, bars):
    """(base, fever, 長さのサンプル数)。拍 k の音は beat_sample(k) のサンプルから始まる。"""
    rng = random.Random(20261204)
    total = beat_sample(bars * 4, bpm)
    base, fever = [0.0] * total, [0.0] * total
    k_, a_, s_, h_, c_ = kick(), accent(), snare(rng), hat(rng), clap(rng)
    for k in range(bars * 4):
        at = beat_sample(k, bpm)
        put(base, k_, at, 0.9 if k % 4 == 0 else 0.75)
        if k % 4 == 0:
            put(base, a_, at, 0.45)
        if k % 2 == 1:
            put(base, s_, at, 0.6)
            put(fever, c_, at, 0.8)
        put(fever, h_, round(at + 30 * RATE / bpm), 0.5)  # 8 分の裏
    return base, fever, total


def write(path, buf, peak_db):
    scale = 10 ** (peak_db / 20) * 32767 / max(abs(s) for s in buf)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(struct.pack("<%dh" % len(buf), *(round(s * scale) for s in buf)))


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap =argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--bpm", type=float, required=True)
    ap.add_argument("--bars", type=int, required=True)
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args()
    if a.bpm <= 0 or a.bars <= 0:
        ap.error("bpm と bars は正の数")
    base, fever, total = build(a.bpm, a.bars)
    a.out.mkdir(parents=True, exist_ok=True)
    write(a.out / "base.wav", base, -4.0)
    write(a.out / "fever.wav", fever, -8.0)
    want_ms = a.bars * 4 * 60000 / a.bpm
    print(f"base.wav・fever.wav: {total} サンプル = {total * 1000 / RATE:.3f} ms(求めた長さ {want_ms:.3f} ms)、{RATE} Hz")


if __name__ == "__main__":
    main()
