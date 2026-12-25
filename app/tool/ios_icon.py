#!/usr/bin/env python3
# Makes the pictures of the iPhone icon (Runner/Assets.xcassets/AppIcon.appiconset) from the originals in ios/AppIcon.
#
# Xcode puts a 1024 px icon into the app twice (iPhone and iPad) and packs its raw pixels badly: the three looks were
# 5 of the 19 MB of the 2.6.2 IPA. No phone draws the icon larger than about 200 px, so what is kept is 512 px of
# detail, every point drawn as a square of two by two, which packs to a third. The light look, full of soft gradients,
# also loses the odd steps of colour, 1 in 255; the other two keep theirs, as dark gradients would show bands.
#
#   app/tool/ios_icon.py      after changing an original; needs Pillow
from pathlib import Path

from PIL import Image

IOS = Path(__file__).resolve().parent.parent / "ios"
ICONS = IOS / "Runner/Assets.xcassets/AppIcon.appiconset"
EVEN = [min(255, round(v / 2) * 2) for v in range(256)]

for look, name in (("light", "@1x"), ("dark", "-dark"), ("tinted", "-tinted")):
    art = Image.open(IOS / f"AppIcon/{look}.png").convert("RGB").resize((512, 512), Image.LANCZOS)
    if look == "light":
        art = art.point(EVEN * 3)
    out = ICONS / f"Icon-App-1024x1024{name}.png"
    art.resize((1024, 1024), Image.NEAREST).save(out, optimize=True)
    print(f"{out.name}: {out.stat().st_size} bytes")
