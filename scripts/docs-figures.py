#!/usr/bin/env python3
"""Render the documentation's pictures of the interface from the app's own views.

    ./scripts/docs-figures.py [scratch folder]

`pwelumenshots` draws the panel, Settings and the welcome window from staged displays, with the
real controls; this rounds their corners and lays them out in docs/images. Run it whenever the
interface changes. Needs Pillow. Nothing here touches a display or a setting.

Diagrams that explain an idea rather than show the interface stay hand-drawn: see
docs-en-figures.py.
"""
import os
import pathlib
import subprocess
import sys
import tempfile

from PIL import Image, ImageChops, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
IMAGES = ROOT / "docs" / "images"
scratch = sys.argv[1] if len(sys.argv) > 1 else os.path.join(tempfile.gettempdir(), "pwelumenbar-shots")

SETTINGS = ["settings-general", "settings-displays", "settings-keyboard", "settings-about"]
SURFACES = ["panel", "panel-busy", "welcome", "osd", *SETTINGS]
GAP = 48

version = subprocess.run([ROOT / "scripts" / "version.sh"], capture_output=True, text=True, check=True).stdout.strip()
subprocess.run(["swift", "build", "--product", "pwelumenshots", "--scratch-path", scratch], cwd=ROOT, check=True)
tool = pathlib.Path(scratch) / "debug" / "pwelumenshots"

with tempfile.TemporaryDirectory() as folder:
    env = {**os.environ, "PWELUMEN_SHOTS_VERSION": version}
    jobs = [subprocess.Popen([tool, "--ui", folder, surface], env=env, stdout=subprocess.DEVNULL) for surface in SURFACES]
    if any([job.wait() for job in jobs]):
        sys.exit("pwelumenshots failed")

    def window(surface: str, language: str, radius: int = 26) -> Image.Image:
        """One surface, with the corners and the hairline a window has."""
        shot = Image.open(pathlib.Path(folder) / f"{surface}-{language}-light.png").convert("RGBA")
        big = Image.new("L", (shot.width * 4, shot.height * 4), 0)
        ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * 4, fill=255)
        mask = big.resize(shot.size, Image.LANCZOS)
        ImageDraw.Draw(shot).rounded_rectangle((0, 0, shot.width - 1, shot.height - 1), radius, outline=(0, 0, 0, 60), width=2)
        shot.putalpha(ImageChops.multiply(shot.getchannel("A"), mask))
        return shot

    def columns(*stacks: list) -> Image.Image:
        """Columns side by side, each a stack from the top, on nothing."""
        width = sum(max(i.width for i in s) for s in stacks) + GAP * (len(stacks) - 1)
        height = max(sum(i.height for i in s) + GAP * (len(s) - 1) for s in stacks)
        sheet = Image.new("RGBA", (width, height), (0, 0, 0, 0))
        x = 0
        for stack in stacks:
            y = 0
            for image in stack:
                sheet.paste(image, (x, y))
                y += image.height + GAP
            x += max(i.width for i in stack) + GAP
        return sheet

    for language, suffix in (("zh", ""), ("en", "-en")):
        shot = lambda surface: window(surface, language)
        general, displays, keyboard, about = (shot(s) for s in SETTINGS)
        for name, image in {
            "panel": shot("panel"),
            "guide-panel": columns([shot("panel-busy")], [shot("panel")]),
            "guide-settings": columns([general, displays], [keyboard]),
            "guide-about": about,
            "guide-welcome": shot("welcome"),
        }.items():
            out = IMAGES / f"{name}{suffix}.png"
            image.save(out, optimize=True)
            print(f"  {out.name}  {image.width}x{image.height}  {out.stat().st_size // 1024} KB")
