#!/usr/bin/env python3
"""Stops a release that needs a library left out of it.

usage: app/tool/dex_missing.py <apk>

android/app/build.gradle.kts leaves out libraries that the plugins ask for and the app never reaches. A plugin that
begins to use one would crash where it does, and the build says nothing: Flutter tells R8 not to warn of anything in
androidx. So the code in the APK is asked which classes of those libraries it still names.
"""
import re
import struct
import sys
import zipfile

LEFT_OUT = re.compile(
    r"Landroidx/(appcompat|biometric|preference|recyclerview|slidingpanelayout|media3/exoplayer/(rtsp|smoothstreaming))/"
)
# shared_preferences, for a kind of preferences the app does not use (`SharedPreferencesAsync`); video_player, for rtsp:// addresses
KNOWN = {"Landroidx/preference/PreferenceManager;", "Landroidx/media3/exoplayer/rtsp/RtspMediaSource$Factory;"}


def types(dex):
    """The names of all classes that the code of a dex file mentions."""
    strings, type_count, types_at = struct.unpack_from("<I", dex, 60)[0], *struct.unpack_from("<II", dex, 64)
    for (string,) in struct.iter_unpack("<I", dex[types_at : types_at + 4 * type_count]):
        start = struct.unpack_from("<I", dex, strings + 4 * string)[0]
        while dex[start] & 0x80:  # the length, which is not needed: the name ends with a zero
            start += 1
        yield dex[start + 1 : dex.index(0, start + 1)].decode("utf-8", "replace")


with zipfile.ZipFile(sys.argv[1]) as apk:
    named = {t for name in apk.namelist() if re.fullmatch(r"classes\d*\.dex", name) for t in types(apk.read(name))}
needed = sorted(t.lstrip("[") for t in named if LEFT_OUT.match(t.lstrip("[")) and t.lstrip("[") not in KNOWN)
if needed:
    sys.exit(f"{sys.argv[1]} needs classes that android/app/build.gradle.kts leaves out:\n  " + "\n  ".join(needed))
