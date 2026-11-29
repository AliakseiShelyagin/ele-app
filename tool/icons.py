"""Regenerate every app icon from assets/icon/*.svg.

    python tool/icons.py [--chrome PATH] [--dart PATH] [--small-max 64]

1. renders app_icon.svg, app_icon_foreground.svg, app_icon_background.svg and app_icon_small.svg to
   1024 px PNGs next to them (headless Chrome) and makes app_icon_256.png (Linux window icon);
2. runs `dart run flutter_launcher_icons` (all platforms, from app_icon.png, see pubspec.yaml);
3. replaces every generated icon of at most --small-max px with app_icon_small (the inverted design
   that stays readable when small) and rebuilds the Windows .ico with real small sizes.
The Android adaptive layers (drawable-*/ic_launcher_foreground.png) keep the full design.
Needs Pillow and Chrome/Chromium (--chrome or $CHROME when it is not found).
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

APP = Path(__file__).resolve().parent.parent
ICON = APP / "assets" / "icon"
SVGS = ("app_icon", "app_icon_foreground", "app_icon_background", "app_icon_small")
IOS_BACKGROUND = (0x10, 0x12, 0x1F)  # = background_color_ios in pubspec.yaml
ICO_SIZES = (16, 20, 24, 32, 40, 48, 64, 128, 256)
CHROME_CANDIDATES = (
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "google-chrome", "google-chrome-stable", "chromium", "chromium-browser",
)


def find_chrome(given: str | None) -> str:
    for c in ([given] if given else []) + [os.environ.get("CHROME", "")] + list(CHROME_CANDIDATES):
        if c and (Path(c).is_file() or shutil.which(c)):
            return c
    sys.exit("Chrome/Chromium not found: pass --chrome PATH or set CHROME")


def render(chrome: str, svg: Path, png: Path, profile: str) -> None:
    subprocess.run([chrome, "--headless=new", "--disable-gpu", "--no-first-run", f"--user-data-dir={profile}",
                    "--hide-scrollbars", "--default-background-color=00000000", "--window-size=1024,1024",
                    f"--screenshot={png}", svg.as_uri()], check=True, capture_output=True)
    with Image.open(png) as im:
        if im.size != (1024, 1024):
            sys.exit(f"{png.name}: rendered {im.size}, expected 1024x1024")


def small_icons() -> list[Path]:
    """Launcher icons that flutter_launcher_icons writes as plain images (not the adaptive layers)."""
    files = list((APP / "android/app/src/main/res").glob("mipmap-*/ic_launcher.png"))
    files += list((APP / "ios/Runner/Assets.xcassets/AppIcon.appiconset").glob("*.png"))
    files += list((APP / "macos/Runner/Assets.xcassets/AppIcon.appiconset").glob("*.png"))
    files += [APP / "web/favicon.png", *(APP / "web/icons").glob("*.png")]
    return [f for f in files if f.is_file()]


def resized(src: Image.Image, size: int) -> Image.Image:
    return src.resize((size, size), Image.LANCZOS)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--chrome")
    ap.add_argument("--dart", default=os.environ.get("DART", "dart"))
    ap.add_argument("--small-max", type=int, default=64, help="icons up to this many px use app_icon_small.svg")
    args = ap.parse_args()

    chrome = find_chrome(args.chrome)
    with tempfile.TemporaryDirectory() as profile:
        for name in SVGS:
            render(chrome, ICON / f"{name}.svg", ICON / f"{name}.png", profile)
    big = Image.open(ICON / "app_icon.png").convert("RGBA")
    small = Image.open(ICON / "app_icon_small.png").convert("RGBA")
    resized(big, 256).save(ICON / "app_icon_256.png")
    print("rendered", ", ".join(SVGS), "+ app_icon_256.png")

    subprocess.run([args.dart, "run", "flutter_launcher_icons"], cwd=APP, check=True, shell=os.name == "nt")

    replaced = []
    for f in small_icons():
        with Image.open(f) as im:
            size, mode = im.size, im.mode
        if size[0] != size[1] or size[0] > args.small_max:
            continue
        out = resized(small, size[0])
        if mode == "RGB":  # iOS: no alpha allowed
            flat = Image.new("RGB", out.size, IOS_BACKGROUND)
            flat.paste(out, mask=out.split()[3])
            out = flat
        out.save(f)
        replaced.append(f"{f.relative_to(APP).as_posix()} ({size[0]})")

    ico = APP / "windows/runner/resources/app_icon.ico"
    frames = [resized(small if s <= args.small_max else big, s) for s in ICO_SIZES]
    frames[-1].save(ico, format="ICO", sizes=[(s, s) for s in ICO_SIZES], append_images=frames[:-1])
    print(f"small design (<= {args.small_max} px):", *replaced, sep="\n  ")
    print(f"  {ico.relative_to(APP).as_posix()}: {', '.join(map(str, ICO_SIZES))} px")


if __name__ == "__main__":
    main()
