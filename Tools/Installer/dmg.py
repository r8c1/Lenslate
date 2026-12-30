# Settings for dmgbuild. Finder opens the read-only volume in icon view.
import os
import plistlib

app = defines["app"]
name = os.path.basename(app)
format = "UDZO"
compression_level = 9
size = "32M"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
with open(os.path.join(app, "Contents", "Info.plist"), "rb") as info:
    icon = os.path.join(app, "Contents", "Resources", plistlib.load(info)["CFBundleIconFile"] + ".icns")
background = defines["backdrop"]
window_rect = ((160, 140), (660, 388))
icon_locations = {name: (160, 199), "Applications": (500, 199)}
icon_size = 116
text_size = 14
show_sidebar = False
show_toolbar = False
show_status_bar = False
show_pathbar = False
