"""Writes Support/InstallWindow/DS_Store: the install window's size, icon places and picture.

Only needed when the layout changes. On a Mac:

    python3 -m venv /tmp/halo-dmg && /tmp/halo-dmg/bin/pip install ds_store mac_alias
    Tools/InstallWindow/make-dmg.sh "build/Halo Prayer.app" /tmp/halo.dmg
    hdiutil attach -nobrowse -noautoopen /tmp/halo.dmg
    /tmp/halo-dmg/bin/python Tools/InstallWindow/layout.py "/Volumes/Halo Prayer"
    hdiutil detach "/Volumes/Halo Prayer"

then make the image again. The picture is stored as an alias to the file on that disk, which is
why one has to be mounted.
"""
import os
import sys

from ds_store import DSStore
from mac_alias import Alias

# 32 is the title bar on macOS 27. Older ones are a few points shorter and show a little more water.
WIDTH, HEIGHT, TITLE_BAR = 660, 400, 32
volume = sys.argv[1]
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Support/InstallWindow/DS_Store")
picture = Alias.for_file(os.path.join(volume, ".background/background.tiff"))

if os.path.exists(out):
    os.remove(out)
with DSStore.open(out, "w+") as d:
    d["."]["vSrn"] = ("long", 1)
    d["."]["icvl"] = ("type", b"icnv")
    d["."]["bwsp"] = {
        "WindowBounds": f"{{{{400, 300}}, {{{WIDTH}, {HEIGHT + TITLE_BAR}}}}}",
        "ShowSidebar": False,
        "ContainerShowSidebar": False,
        "ShowToolbar": False,
        "ShowStatusBar": False,
        "ShowPathbar": False,
        "ShowTabView": False,
        "PreviewPaneVisibility": False,
        "SidebarWidth": 0,
    }
    d["."]["icvp"] = {
        "viewOptionsVersion": 1,
        "arrangeBy": "none",
        "iconSize": 128.0,
        "textSize": 13.0,
        "labelOnBottom": True,
        "showIconPreview": True,
        "showItemInfo": False,
        "gridSpacing": 100.0,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "scrollPositionX": 0.0,
        "scrollPositionY": 0.0,
        "backgroundType": 2,
        "backgroundColorRed": 1.0,
        "backgroundColorGreen": 1.0,
        "backgroundColorBlue": 1.0,
        "backgroundImageAlias": picture.to_bytes(),
    }
    # The same centres as in background.html.
    d["Halo Prayer.app"]["Iloc"] = (170, 184)
    d["Applications"]["Iloc"] = (490, 184)
    # Out of sight below the window, for people whose Finder shows hidden files.
    for i, name in enumerate((".background", ".VolumeIcon.icns", ".DS_Store", ".fseventsd", ".Trashes")):
        d[name]["Iloc"] = (100 + 120 * i, 900)
print("Wrote", os.path.normpath(out))
