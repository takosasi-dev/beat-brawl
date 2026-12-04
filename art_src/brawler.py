# 殴る人の形・骨・動き(待機 2 拍・弱い殴り 1 拍)。render.py が build(kit) を呼ぶ。右(+X)を向く。左向きは Godot の flip_h。
# 動きは 1 拍 = 24 コマで作る(仕様書 §9.9)。弱い殴りは拍の頭(最初のコマ)で当たる形にし、印 hit を付ける。
# 写し元: knock-chain の art_src/player.py(コミット 242bcba)の骨と部品の組み方。形・色・動きはこのゲームの物。
from palette import PALETTE as P

NEAR, FAR = -0.2, 0.2  # 手前と奥の手足の奥行き(m)

BONES = [
    ("hips", None, (0, 0.92), (0, 1.02), 0),
    ("spine", "hips", (0, 1.02), (0, 1.42), 0),
    ("head", "spine", (0, 1.46), (0, 1.72), 0),
    ("arm_n", "spine", (0, 1.38), (0, 1.12), NEAR),
    ("fore_n", "arm_n", (0, 1.12), (0, 0.88), NEAR),
    ("arm_f", "spine", (0, 1.38), (0, 1.12), FAR),
    ("fore_f", "arm_f", (0, 1.12), (0, 0.88), FAR),
    ("thigh_n", "hips", (0, 0.92), (0, 0.5), NEAR / 2),
    ("shin_n", "thigh_n", (0, 0.5), (0, 0.1), NEAR / 2),
    ("thigh_f", "hips", (0, 0.92), (0, 0.5), FAR / 2),
    ("shin_f", "thigh_f", (0, 0.5), (0, 0.1), FAR / 2),
]

# 構え: 拳をあごの前に上げ、膝を軽く曲げて前後に開く
GUARD = {"spine": 10, "head": -8, "arm_n": 30, "fore_n": 105, "arm_f": 45, "fore_f": 110,
         "thigh_n": 22, "shin_n": -28, "thigh_f": -16, "shin_f": -8}


def _dark(hexcol, k=0.78):
    h = hexcol.lstrip("#")
    return "#" + "".join(f"{round(int(h[i:i + 2], 16) * k):02X}" for i in (0, 2, 4))


def build(kit):
    rig = kit.Rig(BONES)
    s = kit.shape
    # 胴と頭(袖なしの上着・鉢巻き)
    rig.attach(s("box", "pelvis", (0.38, 0.34, 0.22), (0, 0, 0.95), P["pants"]), "hips")
    rig.attach(s("box", "torso", (0.44, 0.38, 0.48), (0.01, 0, 1.22), P["shirt"]), "spine")
    rig.attach(s("ball", "head", (0.18, 0.17, 0.19), (0.02, 0, 1.6), P["skin"]), "head")
    rig.attach(s("ball", "hair", (0.19, 0.18, 0.11), (-0.02, 0, 1.72), P["hair"]), "head")
    rig.attach(s("cyl", "band", (0.188, 0.06), (0.0, 0, 1.67), P["band"]), "head")
    rig.attach(s("box", "band_tail", (0.16, 0.04, 0.05), (-0.22, 0.02, 1.64), P["band"], rot=(0, -25, 0)), "head")
    rig.attach(s("ball", "eye", (0.03, 0.03, 0.05), (0.14, -0.12, 1.59), P["eye"], line=None), "head")
    # 手足(奥を先に。手前ほど明るい)。腕は素肌、拳は大きな手袋
    for side, y in (("f", FAR), ("n", NEAR)):
        dk = (lambda c: c) if side == "n" else _dark
        rig.attach(s("box", f"uarm_{side}", (0.14, 0.14, 0.28), (0, y, 1.25), dk(P["skin"])), f"arm_{side}")
        rig.attach(s("box", f"farm_{side}", (0.12, 0.12, 0.2), (0, y, 1.01), dk(P["skin"])), f"fore_{side}")
        rig.attach(s("ball", f"glove_{side}", (0.15, 0.14, 0.14), (0.03, y, 0.86), dk(P["glove"])), f"fore_{side}")
        rig.attach(s("box", f"thigh_{side}", (0.18, 0.17, 0.4), (0, y / 2, 0.72), dk(P["pants"])), f"thigh_{side}")
        rig.attach(s("box", f"shin_{side}", (0.15, 0.15, 0.36), (0, y / 2, 0.3), dk(P["pants"])), f"shin_{side}")
        rig.attach(s("box", f"shoe_{side}", (0.27, 0.17, 0.12), (0.06, y / 2, 0.06), dk(P["shoe"])), f"shin_{side}")

    # 待機(1〜48 = 2 拍): 拍の頭(1・25・49)で膝を深く曲げて沈み、拍の間に戻る。足の裏は地面から離さない
    # (根の骨の下げ幅は、膝の曲げで縮んだ脚の長さに合わせる)。2 拍目は奥の拳が少し跳ねる
    dip = {**GUARD, "spine": 13, "thigh_n": 30, "shin_n": -42, "thigh_f": -10, "shin_f": -22}
    for f, pose, down in ((1, dip, -0.065), (9, GUARD, -0.035), (25, {**dip, "arm_f": 36}, -0.065),
                          (33, {**GUARD, "arm_f": 52}, -0.035), (49, dip, -0.065)):
        rig.pose(f, pose, offset=(0, down))
    # 弱い殴り(61〜84 = 1 拍): 61 で腕が伸び切って当たる(印 hit)→ 少し残す → 構えへ戻る
    jab = {**GUARD, "spine": 20, "head": -12, "arm_n": 92, "fore_n": 4, "arm_f": 30, "fore_f": 115,
           "thigh_n": 36, "shin_n": -18}
    rig.pose(61, jab, offset=(0.1, -0.05))
    rig.pose(66, {**jab, "arm_n": 88, "fore_n": 10}, offset=(0.09, -0.05))
    rig.pose(75, {**GUARD, "spine": 14, "arm_n": 45, "fore_n": 85}, offset=(0.03, -0.035))
    rig.pose(85, GUARD, offset=(0, -0.035))

    return {
        "size_px": (320, 320),
        "center_m": (0.3, 0.86),  # 画の中心。足元(0, 0)は下から 22 px
        "pivot_m": (0.0, 0.0),
        "animations": {
            "idle": {"start": 1, "end": 48, "loop": True, "beats": 2},
            "light": {"start": 61, "end": 84, "loop": False, "beats": 1, "marks": {"hit": 61}},
        },
    }
