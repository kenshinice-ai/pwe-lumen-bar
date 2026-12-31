#!/usr/bin/env python3
"""Generate the English twins of the Chinese documentation figures.

    ./scripts/docs-en-figures.py

These are the hand-drawn SVG diagrams; pictures of the interface itself are rendered from the
app by docs-figures.py. The diagrams were only ever
drawn in Chinese. A page that serves both languages cannot show a Chinese
diagram to an English reader, so each one gets an `-en.svg` twin built from the
same file with the strings swapped.

Why a script rather than two hand-kept files: the drawing is the part that takes
work, and keeping two copies of it in sync by hand is how one of them ends up a
version behind. Here the Chinese file stays the single source of the geometry,
and this script is the only thing that has to know about English.

It fails loudly when a string it expects is no longer in the source — that is
the point. A silently skipped translation would ship a half-Chinese English
diagram.

Where a label also exists in the app, the English here is the app's own string
(`L10n.t(chinese, english)`), so the diagram and the interface never disagree.

One rule when editing the maps: an English line has to fit the box the Chinese
line was laid out in. A CJK glyph is about twice the width of a Latin one at the
same size, so roughly two Latin characters per Chinese character is the budget.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
IMAGES = ROOT / "docs" / "images"

# Labels the interface itself uses, so the mockups cannot drift from the app.
UI = {
    "全部": "All",
    "系统": "System",
    "主屏": "Main",
    "外接": "External",
    "截图": "Capture",
    "熄屏": "Turn off",
    "统一亮度": "Match all",
    "对比度": "Contrast",
    "色温": "Warmth",
    "分辨率": "Resolution",
    "方向": "Orientation",
    "标准": "Standard",
    "软件": "Software",
    "设为主屏": "Make main",
    "全部睡眠": "Sleep all",
    "联动": "Link",
    "2 块屏幕": "2 displays",
    "解锁": "Unlock",
    "取消": "Cancel",
    "继续": "Continue",
    "工作": "Work",
    "夜间": "Evening",
    "客厅电视": "Living room TV",
    "退出 PWE Lumen Bar": "Quit PWE Lumen Bar",
}

# `hidpi-explained.svg` is deliberately absent: it was drawn bilingual from the
# start, with the English under each Chinese line, and both pages use it as-is.
FIGURES = {
    "guide-menubar.svg": {
        "菜单栏图标：三种操作": "The menu bar icon: three gestures",
        "PWE Lumen Bar 不进 Dock，只有菜单栏这一个入口":
            "No Dock icon — the menu bar is the whole entrance",
        "Finder　文件　编辑　显示　窗口　帮助": "Finder　File　Edit　View　Window　Help",
        "左键": "Click",
        "滚轮": "Scroll",
        "右键": "Right-click",
        "2 块屏": "2 displays",
        "设置…": "Settings…",
    },
    "guide-hidpi.svg": {
        "强制开启 HiDPI": "Forcing HiDPI on",
        "卡片 ⋯ 菜单 › 强制开启 HiDPI…（需重启）": "A card's ⋯ menu › Force HiDPI on… (needs a restart)",
        "点「强制开启 HiDPI…」之后": "After choosing “Force HiDPI on…”",
        "为 Philips 27B1U3900 强制开启 HiDPI？": "Force HiDPI on for the Philips 27B1U3900?",
        "将写入系统显示器覆盖文件，加入这些 HiDPI 档位：":
            "This writes a system display override adding these HiDPI modes:",
        "• 需要管理员密码（由 macOS 自己弹窗，PWE Lumen Bar 不接触密码）":
            "• Needs an administrator password — macOS asks for it, the app never sees it",
        "• 重启后才会生效": "• Takes effect after a restart",
        "• 写入位置：": "• Written to:",
        "• 之后可以在同一个菜单里移除": "• Removable from the same menu afterwards",
        "重启之后，分辨率菜单里多出来的档位":
            "After the restart, the modes the resolution menu gains",
    },
}


def translate(name: str, mapping: dict) -> pathlib.Path:
    source = IMAGES / name
    text = source.read_text()

    # Longest first: a short label is often a substring of a longer sentence.
    for chinese in sorted({**UI, **mapping}, key=len, reverse=True):
        english = {**UI, **mapping}[chinese]
        if chinese in text:
            text = text.replace(chinese, english)

    missing = re.findall(r">([^<>]*[一-鿿][^<>]*)<", text)
    if missing:
        sys.exit(f"{name}: {len(missing)} string(s) have no English:\n  "
                 + "\n  ".join(repr(m) for m in missing))

    out = IMAGES / name.replace(".svg", "-en.svg")
    out.write_text(text)
    return out


for name, mapping in FIGURES.items():
    print(f"  {translate(name, mapping).name}")
