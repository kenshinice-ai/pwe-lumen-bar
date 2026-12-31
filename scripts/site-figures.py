#!/usr/bin/env python3
"""Stage the documentation figures the website uses.

    ./scripts/docs-figures.py && ./scripts/docs-en-figures.py && ./scripts/site-figures.py

`docs/images` is the source of truth for every figure; this copies the ones the product page and
the web guide show straight into the tools site, at `PWE Loan Bar/site/public/lumen/img/`. If a
figure's size changes, update the width and height on its <img> in /lumen or /lumen/guide.
"""
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
IMAGES = ROOT / "docs" / "images"
OUT = ROOT.parent / "PWE Loan Bar" / "site" / "public" / "lumen" / "img"

# Rendered from the app (panel.png is the hero), then the diagrams. Each has an English twin,
# except hidpi-explained, which was drawn bilingual.
PAIRS = ["panel.png", "guide-panel.png", "guide-settings.png", "guide-about.png", "guide-welcome.png",
         "guide-menubar.svg", "guide-hidpi.svg"]
COPY = ["hidpi-explained.svg"] + [n for name in PAIRS for n in (name, name.replace(".", "-en."))]

OUT.mkdir(parents=True, exist_ok=True)
for name in COPY:
    source = IMAGES / name
    if not source.exists():
        sys.exit(f"missing {source}: run docs-figures.py and docs-en-figures.py first")
    shutil.copyfile(source, OUT / name)
print(f"  copied {len(COPY)} figures")
