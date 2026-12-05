"""仮の効果音 8 つを合成して assets/sfx/<名前>.wav に書く。標準ライブラリだけ・乱数は種を固定(何度回しても同じバイト列)。
16bit PCM・モノラル・44100 Hz。Phase 5 で作り込む(仕様書 §12)。
写し元: knock-chain の tools/gen_sfx.py(コミット acc40f8。その元は parry-duel の df8197f)。合成の部品を写し、音はこのゲームの物にした。
    python tools/gen_sfx.py
"""

import math
import random
import struct
import wave
from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / "assets" / "sfx"
RATE = 44100
TAU = 2 * math.pi
RELEASE = int(0.003 * RATE)
HEAD_FADE = int(0.0005 * RATE)
TAIL_FADE = int(0.006 * RATE)


def silence(dur):
    return [0.0] * int(dur * RATE)


def tone(buf, at, dur, f0, f1=None, gain=1.0, decay=0.0, attack=0.0, bend=1.0):
    """正弦波 1 本を buf に足す。f0→f1 へ指数で滑り、exp(-decay*t) で消える。"""
    f1 = f1 or f0
    start = int(at * RATE)
    n = min(int(dur * RATE), len(buf) - start)
    phase = 0.0
    for i in range(n):
        t = i / RATE
        e = gain * math.exp(-decay * t) * min(1.0, (n - i) / RELEASE)
        if t < attack:
            e *= t / attack
        buf[start + i] += e * math.sin(phase)
        phase += TAU * f0 * (f1 / f0) ** ((i / n) ** bend) / RATE


def hiss(rng, buf, at, dur, f0, f1, q, gain=1.0, decay=0.0, mode=1):
    """帯域を f0→f1 へ動かしたノイズを buf に足す(状態変数フィルター)。mode: 0 低域・1 帯域・2 高域。"""
    start = int(at * RATE)
    n = min(int(dur * RATE), len(buf) - start)
    low = band = 0.0
    for i in range(n):
        x = i / n
        t = i / RATE
        f = 2 * math.sin(math.pi * min(f0 * (f1 / f0) ** x, 7000.0) / RATE)
        damp = min(1.0 / q, 2.0 / f - 0.5 * f - 0.05)
        high = rng.random() * 2 - 1 - low - damp * band
        band += f * high
        low += f * band
        e = math.exp(-decay * t) * min(1.0, (n - i) / RELEASE)
        buf[start + i] += gain * e * (low, band, high)[mode]


def norm(buf):
    peak = max(abs(s) for s in buf) or 1.0
    for i in range(len(buf)):
        buf[i] /= peak
    return buf


def drive(buf, amount):
    for i in range(len(buf)):
        buf[i] = math.tanh(buf[i] * amount)
    return buf


def mix(dst, src, at=0.0, gain=1.0):
    start = int(at * RATE)
    for i in range(min(len(src), len(dst) - start)):
        dst[start + i] += src[i] * gain


def burst(seed, dur, f0, f1, q, decay, mode=1):
    buf = silence(dur)
    hiss(random.Random(seed), buf, 0, dur, f0, f1, q, decay=decay, mode=mode)
    return norm(buf)


def lowpass(buf, fc, passes=2):
    a = 1 - math.exp(-TAU * fc / RATE)
    for _ in range(passes):
        y = 0.0
        for i in range(len(buf)):
            y += a * (buf[i] - y)
            buf[i] = y
    return buf


def reverb(buf, tail, size=0.7, damp=0.4, wet=0.2):
    """小さな部屋の響き(櫛形 4 本 + 全域通過 2 本)。尻に tail 秒を足し、そこで静かに消す。"""
    n = len(buf) + int(tail * RATE)
    dry = buf + [0.0] * (n - len(buf))
    out = [0.0] * n
    for d in (1116, 1188, 1277, 1356):
        line = [0.0] * d
        idx = 0
        store = 0.0
        for i in range(n):
            y = line[idx]
            store = y * (1 - damp) + store * damp
            line[idx] = dry[i] + store * size
            idx = (idx + 1) % d
            out[i] += y
    for d in (556, 441):
        line = [0.0] * d
        idx = 0
        for i in range(n):
            b = line[idx]
            x = out[i]
            line[idx] = x + b * 0.5
            out[i] = b - x
            idx = (idx + 1) % d
    k = wet * max(abs(s) for s in dry) / max(abs(s) for s in out)
    m = len(buf)
    for i in range(n):
        fade = 1.0 if i < m else 0.5 + 0.5 * math.cos(math.pi * (i - m) / (n - m))
        out[i] = (dry[i] + out[i] * k) * fade
    return out


def thump(dur, f0, f1, decay, amount=2.2):
    """低い胴(f0→f1 へ落ちる正弦 + 2 倍音)をつぶして倍音を足す。"""
    body = silence(dur)
    tone(body, 0, dur, f0, f1, decay=decay, bend=0.45)
    tone(body, 0, dur * 0.6, f0 * 2, f1 * 2, gain=0.5, decay=decay * 1.5, bend=0.45)
    return drive(norm(body), amount)


def hit_good():
    # 拍に乗った弱い殴りの「パシッ」: 頭のノイズ + 軽い胴
    out = silence(0.14)
    mix(out, burst(11, 0.015, 2600, 1700, 1.0, 240), gain=0.75)
    mix(out, thump(0.1, 260, 150, 34, 1.8), gain=0.7)
    return lowpass(out, 6000)


def hit_perfect():
    # ぴったりの「バシッ」: 良より太く、上にきらめきを少し
    out = silence(0.24)
    mix(out, burst(13, 0.02, 3200, 1900, 1.0, 200), gain=0.8)
    mix(out, thump(0.18, 220, 110, 20, 2.4), gain=0.9)
    tone(out, 0, 0.16, 1760, 1700, gain=0.25, decay=24)
    tone(out, 0, 0.16, 2637, 2600, gain=0.15, decay=30)
    lowpass(out, 7500)
    return reverb(out, 0.12, size=0.6, damp=0.45, wet=0.14)


def hit_miss():
    # 拍を外した殴りの「ペチ」: 小さく軽い(D-3: 外れは弱い)
    out = silence(0.08)
    mix(out, burst(17, 0.012, 1600, 1200, 0.9, 300), gain=0.6)
    mix(out, thump(0.06, 300, 220, 50, 1.2), gain=0.4)
    return lowpass(out, 3500)


def heavy():
    # 強い殴りが当たる「ドゴッ」: 低い胴を長めに + 中域の割れ + 響き
    out = silence(0.34)
    mix(out, thump(0.3, 110, 45, 12, 2.6), gain=0.95)
    mix(out, burst(21, 0.04, 1800, 700, 0.9, 90), gain=0.8)
    lowpass(out, 6000)
    return reverb(out, 0.18, size=0.65, damp=0.45, wet=0.18)


def dodge():
    # 避けるの「シュッ」: 上から下へ動くノイズ
    out = silence(0.16)
    mix(out, burst(31, 0.16, 5200, 1400, 1.4, 14), gain=0.8)
    return lowpass(out, 7000)


def swing():
    # 敵が殴る「ブン」: 低めの風切り(拍の頭に鳴る)
    out = silence(0.18)
    mix(out, burst(41, 0.18, 900, 2200, 1.6, 12), gain=0.7)
    tone(out, 0, 0.12, 140, 90, gain=0.4, decay=20)
    return lowpass(out, 4000)


def hurt():
    # 当たった「ゴッ」と下がる音
    out = silence(0.28)
    mix(out, thump(0.16, 160, 70, 18, 2.0), gain=0.8)
    tone(out, 0.02, 0.24, 420, 210, gain=0.4, decay=10, bend=0.6)
    return lowpass(out, 4500)


def down():
    # 倒れた「ポワン」: 上がって下がる音
    out = silence(0.3)
    tone(out, 0, 0.3, 520, 260, gain=0.8, decay=9, bend=0.7)
    tone(out, 0, 0.3, 1040, 520, gain=0.25, decay=12, bend=0.7)
    return lowpass(out, 5000)


# (名前, 作り方, 最大振幅 dBFS)
SOUNDS = [
    ("hit_good", hit_good, -4), ("hit_perfect", hit_perfect, -2), ("hit_miss", hit_miss, -12), ("heavy", heavy, -2),
    ("dodge", dodge, -10), ("swing", swing, -8), ("hurt", hurt, -5), ("down", down, -10),
]


def finish(buf, peak_db):
    """頭と尻を短くフェードしてから、最大振幅を peak_db に合わせて 16bit にする。"""
    n = len(buf)
    faded = [s * min(1.0, i / HEAD_FADE, (n - 1 - i) / TAIL_FADE) for i, s in enumerate(buf)]
    scale = 10 ** (peak_db / 20) * 32767 / max(abs(s) for s in faded)
    return struct.pack("<%dh" % n, *(round(s * scale) for s in faded))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, make, peak_db in SOUNDS:
        data = finish(make(), peak_db)
        with wave.open(str(OUT / (name + ".wav")), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(data)
        print("%-10s %4d ms  %5.1f dBFS" % (name, len(data) * 500 // RATE, peak_db))


if __name__ == "__main__":
    main()
