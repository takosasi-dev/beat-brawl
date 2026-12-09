"""同梱する字体 Noto Sans JP を、画面に出す文字だけに絞る。

文字: ASCII と、SOURCES のファイル(core/strings.gd と、画面に理由を出す面の検査 core/chart.gd)の文字列リテラルの全文字。
原本は google/fonts の固定コミットから取り、sha256 を照らす。tools/font_src/ に置き、git には入れない。文言を足したら回し直す
(tests/test_font.gd が「strings.gd の全部の字が字体にある」を確かめる)。
写し元: parry-storm の tools/subset_font.py(コミット 1c0a1b5。その元は dash-cut の b600066)。文字の元のファイルをこのゲームの物にした。

    pip install fonttools
    python tools/subset_font.py
"""

import hashlib
import re
import sys
import urllib.request
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[1]
URL = "https://raw.githubusercontent.com/google/fonts/295d98a7a0c17c68f1341eaeea354e7960ea70d3/ofl/notosansjp/NotoSansJP%5Bwght%5D.ttf"
SHA = "c2f3b4d463500a2ddcd3849cded1fceeb9fd6d1c32e6cbecd568453ba50fc68f"
SRC = ROOT / "tools" / "font_src" / "NotoSansJP.ttf"
OUT = ROOT / "assets" / "fonts" / "NotoSansJP-Subset.ttf"
SOURCES = ["core/strings.gd", "core/chart.gd"]  # tests/test_font.gd と同じ
ASCII = "".join(chr(c) for c in range(0x20, 0x7F))


def chars() -> set[str]:
    out = set(ASCII)
    for rel in SOURCES:
        text = (ROOT / rel).read_text(encoding="utf-8")
        out |= set("".join(re.findall(r'"((?:[^"\\\n]|\\.)*)"', text)))
    return out


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    if not SRC.exists():
        SRC.parent.mkdir(parents=True, exist_ok=True)
        (SRC.parent / ".gdignore").touch()
        print(f"取得: {URL}")
        urllib.request.urlretrieve(URL, SRC)
    digest = hashlib.sha256(SRC.read_bytes()).hexdigest()
    if digest != SHA:
        sys.exit(f"{SRC} の sha256 が違う: {digest}(消して取り直す)")
    want = chars()
    font = TTFont(SRC)
    options = subset.Options()
    options.layout_features = ["*"]
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=[ord(c) for c in want])
    subsetter.subset(font)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    font.save(OUT)
    missing = sorted(c for c in want if ord(c) not in font.getBestCmap())
    print(f"{OUT.name}: {SRC.stat().st_size:,} -> {OUT.stat().st_size:,} バイト、{len(want)} 文字")
    if missing:
        print(f"  原本に無い文字: {''.join(missing)}")


if __name__ == "__main__":
    main()
