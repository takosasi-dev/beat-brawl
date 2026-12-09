"""面の曲を base と fever の 2 層の WAV で書く: 試しの曲(拍がはっきりした太鼓。仕様書 FR-20)と、面の json の "song" の台本から作る本番の曲(Q-4)。
標準ライブラリだけ・乱数は種を固定(何度回しても同じバイト列)。16bit PCM・モノラル・22050 Hz。最初の拍はファイルの頭(offset_ms = 0)。2 本は同じ長さ = 小節の数 × 4 拍。
写し元: parry-duel の tools/gen_sfx.py(コミット df8197f)の tone・hiss・norm・drive・thump。

    python tools/gen_beat.py --bpm 120 --bars 32 --out data/stages/test/      試しの曲
    python tools/gen_beat.py --stage data/stages/2-1/2-1.json [...]           本番の曲(json の bpm・bars・song・music を読み、同じフォルダに書く)

試しの曲 base: 毎拍のキック(小節の頭は高い木の音を重ねる)+ 2・4 拍のスネア。fever: 8 分の裏のハイハット + 2・4 拍のクラップ。
2・4 拍は両方の層に音があるので、層がずれると打音が二重に聞こえる(耳で確かめる時の目印)。
本番の曲: 試しの曲の太鼓(毎拍のキックは必ず残す)に、base へベース・和音・旋律、fever へ分散和音(フィーバーで楽器が 1 つ増える。§1)を足す。
8 小節ずつの区切り(前奏・A・B・A・間奏 …・後奏)で、ボス面の型の切り替え(8 小節ごと)と揃う。曲の尻は短く下げて 0 で終わる。
"""

import argparse
import json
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


# ---------- 本番の曲(Phase 4。面の json の "song" が台本)----------
# song: {seed, root(MIDI の主音), mode(SCALES), melody_degrees(旋律に使う音階の段。無ければ全部), prog_a・prog_b(1 小節ごとの和音の段、1 始まり),
#        bass(BASS の型), chords(stab・pad), lead・arp(VOICES の名前), drums(four・taiko・drive)}

SCALES = {"minor": [0, 2, 3, 5, 7, 8, 10], "dorian": [0, 2, 3, 5, 7, 9, 10], "phrygian": [0, 1, 3, 5, 7, 8, 10],
          "major": [0, 2, 4, 5, 7, 9, 11], "mixolydian": [0, 2, 4, 5, 7, 9, 10]}
BLOCK = 8  # 区切りの小節の数(ボスの型の切り替えと同じ)
CYCLE = ["A", "B", "A", "C"]  # 前奏の後に繰り返す区切り(C は間奏: 旋律を休み、和音を伸ばす)。最後の区切りは後奏
# 2 小節(8 分 16 個)の旋律の刻み: (始まり, 長さ)。8 分の単位
RHYTHMS = [
    [(0, 2), (2, 1), (3, 1), (4, 2), (6, 2), (8, 3), (11, 1), (12, 4)],
    [(0, 1), (1, 1), (2, 2), (4, 1), (5, 1), (6, 2), (8, 2), (10, 2), (12, 2), (14, 2)],
    [(0, 3), (3, 1), (4, 2), (6, 1), (7, 1), (8, 4), (12, 2), (14, 2)],
    [(1, 1), (2, 1), (3, 1), (4, 2), (6, 2), (9, 1), (10, 2), (12, 4)],
    [(0, 2), (2, 2), (4, 1), (5, 1), (6, 2), (8, 2), (10, 1), (11, 1), (12, 2), (14, 2)],
]
CADENCE = [(0, 2), (2, 2), (4, 2), (6, 2), (8, 8)]
# ベースの型: 1 小節の中の (8 分の始まり, 長さ, 主音からの段の足し(7 = 1 オクターブ上))
BASS = {
    "offbeat": [(1, 1, 0), (3, 1, 0), (5, 1, 0), (7, 1, 7)],
    "eighths": [(i, 1, 0) for i in range(8)],
    "octave": [(i, 1, 7 * (i % 2)) for i in range(8)],
    "pulse": [(0, 2, 0), (2, 1, 0), (3, 1, 4), (4, 2, 0), (6, 2, 4)],
}
# 楽器の音量(1 音の一番大きい所を 1 に揃えてから掛ける)。キック(0.75〜0.9)が一番大きく、拍がはっきり聞こえるように
MIX = {"bass": 0.3, "pad": 0.08, "stab": 0.08, "lead": 0.24, "arp": 0.3}


def midi_hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def additive(f, n, partials, attack, decay, sustain, release, vib=0.0):
    """倍音を足した音 n サンプル。包絡 = 立ち上がり × (sustain + (1 − sustain)·exp(−decay·t)) × 尻の下り。vib はゆっくり掛かるビブラートの深さ。"""
    parts = [(k, a) for k, a in partials if k * f < 0.45 * RATE]
    a_n, r_n = max(1, int(attack * RATE)), max(1, int(release * RATE))
    out = [0.0] * n
    ph = 0.0
    for i in range(n):
        t = i / RATE
        env = min(1.0, i / a_n) * (sustain + (1 - sustain) * math.exp(-decay * t)) * min(1.0, (n - i) / r_n)
        fi = f * (1 + vib * math.sin(TAU * 5.5 * t) * min(1.0, t / 0.25)) if vib else f
        s = 0.0
        for k, a in parts:
            s += a * math.sin(k * ph)
        out[i] = env * s
        ph += TAU * fi / RATE
    return out


def fm(f, n, ratio, index, decay, release):
    """2 つの正弦の FM(鐘・木琴の類)。変調の深さは exp(−3t) で減る。"""
    r_n = max(1, int(release * RATE))
    out = [0.0] * n
    for i in range(n):
        t = i / RATE
        env = math.exp(-decay * t) * min(1.0, (n - i) / r_n) * min(1.0, i / 40)
        out[i] = env * math.sin(TAU * f * t + index * math.exp(-3 * t) * math.sin(TAU * f * ratio * t))
    return out


def pluck(f, n, seed):
    """弦をはじいた音(Karplus-Strong)。雑音の種は音ごとに固定。"""
    rng = random.Random(seed)
    period = max(2, round(RATE / f))
    buf = [rng.random() * 2 - 1 for _ in range(period)]
    r_n = int(0.02 * RATE)
    out = [0.0] * n
    for i in range(n):
        j = i % period
        v = buf[j]
        out[i] = v * min(1.0, (n - i) / r_n) * min(1.0, i / 20)
        buf[j] = 0.497 * (v + buf[(j + 1) % period])
    return out


SAW = [(k, 1.0 / k) for k in range(1, 9)]
SQUARE = [(k, 1.0 / k) for k in (1, 3, 5, 7, 9)]
VOICES = {
    "bass": lambda f, n, m: additive(f, n, [(1, 1.0), (2, 0.5), (3, 0.3), (4, 0.18), (5, 0.1)], 0.004, 7, 0.45, 0.012),
    "stab": lambda f, n, m: additive(f, n, SAW[:6], 0.004, 11, 0.12, 0.02),
    "pad": lambda f, n, m: [a + b for a, b in zip(additive(f, n, [(1, 1.0), (2, 0.35), (3, 0.15)], 0.08, 1.2, 0.6, 0.1),
                                                   additive(f * 1.004, n, [(1, 1.0), (2, 0.3)], 0.08, 1.2, 0.6, 0.1))],
    "square": lambda f, n, m: additive(f, n, SQUARE, 0.006, 3, 0.7, 0.03, vib=0.004),
    "saw": lambda f, n, m: additive(f, n, SAW, 0.006, 3, 0.7, 0.03, vib=0.004),
    "bell": lambda f, n, m: fm(f, n, 3.5, 2.2, 3.5, 0.03),
    "koto": lambda f, n, m: pluck(f, n, 7000 + m),
    "blip": lambda f, n, m: additive(f, n, SQUARE[:3], 0.002, 22, 0.0, 0.01),
    "chime": lambda f, n, m: fm(f, n, 2.0, 1.2, 14, 0.01),
}
_cache = {}


def voice(name, midi, n):
    """楽器 name の音 midi を n サンプル(一番大きい所を 1 に揃える。同じ物は 1 回だけ作る)。"""
    key = (name, midi, n)
    if key not in _cache:
        buf = VOICES[name](midi_hz(midi), n, midi)
        peak = max(abs(s) for s in buf) or 1.0
        _cache[key] = [s / peak for s in buf]
    return _cache[key]


def tom(f, dur=0.25):
    buf = silence(dur)
    tone(buf, 0, dur, f, f * 0.62, decay=10, bend=0.5)
    return norm(buf)


class Key:
    """主音と音階。段 d(0 始まり、7 で 1 オクターブ上)の MIDI の音と、段 d の上の 3 和音。"""

    def __init__(self, root, mode):
        self.root, self.steps = root, SCALES[mode]

    def note(self, d):
        o, i = divmod(d, 7)
        return self.root + 12 * o + self.steps[i]

    def triad(self, d):
        return [d, d + 2, d + 4]


def sections(bars):
    """8 小節ごとの区切りの名前: 前奏・(A・B・A・C の繰り返し)・後奏。"""
    n = bars // BLOCK
    return ["intro"] + [CYCLE[i % len(CYCLE)] for i in range(n - 2)] + ["outro"]


def melody(rng, key, allowed, chords, rhythm, start, cadence=False):
    """2 小節ぶんの旋律 [(8 分の始まり, 長さ, 段)]。強い所(拍 1・3)は和音の音、ほかは音階を 1〜2 段動く。cadence なら最後は和音の根。"""
    out, d = [], start
    for s, ln in rhythm:
        ch = chords[s // 8]
        tones = [t for t in range(start - 7, start + 10) if (t - ch) % 7 in (0, 2, 4)]
        tones = [t for t in tones if t % 7 in allowed] or tones  # 音階を絞った曲(5 音)は、和音の音のうち音階にある物
        if cadence and (s, ln) == rhythm[-1]:
            d = min([t for t in tones if (t - ch) % 7 == 0] or tones, key=lambda t: abs(t - d))
        elif s % 4 == 0:
            near = sorted(tones, key=lambda t: abs(t - d))[:2]
            d = near[rng.randrange(len(near))]
        else:
            cand = [t for t in range(d - 2, d + 3) if t != d and t % 7 in allowed and abs(t - start) <= 7]
            d = cand[rng.randrange(len(cand))] if cand else d
        out.append((s, ln, d))
    return out


def build_song(bpm, bars, spec):
    """(base, fever, 長さのサンプル数)。拍 k の音は beat_sample(k) のサンプルから始まる(太鼓は試しの曲と同じ部品)。"""
    if bars % BLOCK:
        raise ValueError(f"bars {bars} は {BLOCK} の倍数にする(区切りを揃える)")
    rng = random.Random(int(spec["seed"]))
    key = Key(int(spec["root"]), spec["mode"])
    allowed = set(spec.get("melody_degrees", range(7)))
    progs = {"A": [d - 1 for d in spec["prog_a"]], "B": [d - 1 for d in spec["prog_b"]]}
    progs["C"] = progs["B"]
    total = beat_sample(bars * 4, bpm)
    base, fever = [0.0] * total, [0.0] * total
    k_, a_, s_, h_, c_ = kick(), accent(), snare(rng), hat(rng), clap(rng)
    lo_tom, hi_tom = tom(110), tom(165)
    taiko = tom(80, 0.4)
    drums = spec.get("drums", "four")

    def at(k):  # 拍 k(小数可)の頭のサンプル
        return beat_sample(k, bpm)

    def span(k0, k1):
        return at(k1) - at(k0)

    def note(buf, name, midi, k0, beats, gain, legato=0.9):
        put(buf, voice(name, midi, max(1, int(span(k0, k0 + beats) * legato))), at(k0), gain)

    # 旋律: A と B の 8 小節ずつを先に決める(2 小節の型 → 和音を替えて同じ刻み → 型 → 終止)
    lines = {}
    for name in ("A", "B"):
        pr = progs[name]
        r = rng.randrange(len(RHYTHMS))
        start = 14 + pr[0] % 7
        cells = []
        for c in range(4):
            ch = [pr[(2 * c) % len(pr)], pr[(2 * c + 1) % len(pr)]]
            sub = random.Random(int(spec["seed"]) * 7 + {"A": 1, "B": 2}[name])  # 3 つの型は同じ選び方(和音が替われば音も替わる)
            if c == 3:
                cells.append(melody(rng, key, allowed, ch, CADENCE, start, cadence=True))
            else:
                cells.append(melody(sub, key, allowed, ch, RHYTHMS[r], start))
        lines[name] = cells
    sec = sections(bars)
    for m in range(bars):
        part, mb = sec[m // BLOCK], m % BLOCK
        last_bar = m == bars - 1
        prog = progs.get(part, progs["A"])
        ch = prog[mb % len(prog)]
        k = 4 * m
        # 太鼓: 毎拍のキック(必ず)。スネアは 2・4 拍(間奏の前半は休む)。区切りの最後の小節の 4 拍目にフィル
        for b in range(4):
            put(base, k_, at(k + b), 0.9 if b == 0 else 0.75)
            if b == 0:
                put(base, a_, at(k), 0.45)
            if b % 2 == 1 and not (part == "C" and mb < 4):
                if drums == "taiko":
                    put(base, taiko, at(k + b), 0.55)
                else:
                    put(base, s_, at(k + b), 0.6)
            put(fever, h_, at(k + b + 0.5), 0.5)
            if b % 2 == 1:
                put(fever, c_, at(k + b), 0.8)
        if drums == "taiko":
            put(base, lo_tom, at(k + 1.5), 0.3)
            put(base, lo_tom, at(k + 3.5), 0.3)
        if mb == BLOCK - 1 and not last_bar:
            roll = [3.25, 3.5, 3.75] if drums == "drive" else [3.5]
            for i, x in enumerate(roll):
                put(base, hi_tom if i % 2 == 0 else lo_tom, at(k + x), 0.4)
        # ベース(前奏の前半は無し。間奏は全音で伸ばす)
        if not (part == "intro" and mb < 4):
            if part == "C" or last_bar:
                note(base, "bass", key.note(ch - 7), k, 4, MIX["bass"], legato=0.98)
            else:
                for s, ln, add in BASS[spec["bass"]]:
                    note(base, "bass", key.note(ch - 7 + add), k + s / 2, ln / 2, MIX["bass"], legato=0.8)
        # 和音
        tri = [key.note(d + 7) for d in key.triad(ch)]
        if part == "C" or last_bar or (part == "intro" and mb >= 4):
            for x in tri:
                note(base, "pad", x, k, 4, MIX["pad"], legato=1.0)
        elif part != "intro":
            if spec["chords"] == "pad":
                for x in tri:
                    note(base, "pad", x, k, 4, MIX["pad"], legato=1.0)
            for b in (1.5, 3.5):
                for x in tri:
                    note(base, "stab", x, k + b, 0.5, MIX["stab"], legato=0.7)
        # 旋律(A・B・後奏)
        if part in ("A", "B", "outro") and not last_bar:
            cells = lines["A" if part == "outro" else part]
            for s, ln, d in cells[mb // 2]:
                if s // 8 == mb % 2:
                    note(base, spec["lead"], key.note(d), k + (s % 8) / 2, ln / 2, MIX["lead"], legato=0.85)
        if last_bar:
            note(base, spec["lead"], key.note(14 + ch % 7), k, 4, MIX["lead"], legato=0.98)
        # fever の層: 16 分の分散和音(前奏の前半と最後の小節は休む)
        if not (part == "intro" and mb < 4) and not last_bar:
            arp = [key.note(d + 14) for d in key.triad(ch)] + [key.note(ch + 21)]
            order = [0, 1, 2, 3, 2, 1, 0, 1]
            for j in range(16):
                note(fever, spec["arp"], arp[order[j % 8]], k + j / 4, 0.25, MIX["arp"], legato=0.9)
    # 曲の尻は 30 ms で 0 へ(切りっぱなしにしない)
    fade = int(0.03 * RATE)
    for buf in (base, fever):
        for i in range(fade):
            buf[total - fade + i] *= 1.0 - (i + 1) / fade
    return base, fever, total


def write_stage(path):
    doc = json.loads(path.read_text(encoding="utf-8"))
    bpm, bars = float(doc["bpm"]), int(doc["bars"])
    base, fever, total = build_song(bpm, bars, doc["song"])
    write(path.parent / doc["music"]["base"], base, -4.0)
    write(path.parent / doc["music"]["fever"], fever, -8.0)
    print(f"{doc['id']}: {total} サンプル = {total * 1000 / RATE:.3f} ms(求めた長さ {bars * 4 * 60000 / bpm:.3f} ms)、{bpm} BPM {bars} 小節")


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--bpm", type=float)
    ap.add_argument("--bars", type=int)
    ap.add_argument("--out", type=Path)
    ap.add_argument("--stage", type=Path, nargs="+", help="面の json(song の台本から本番の曲を作る)")
    a = ap.parse_args()
    if a.stage:
        for p in a.stage:
            write_stage(p)
        return
    if a.bpm is None or a.bars is None or a.out is None:
        ap.error("--stage か、--bpm・--bars・--out")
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
