#!/usr/bin/env python3
# dmgbuild settings for Lithe
# Usage: python3 -m dmgbuild -s dmg_settings.py -D app=.build/Lithe.app "Lithe" .build/Lithe-X.Y.Z.dmg

app_path = defines.get("app", ".build/Lithe.app")
bg_path = defines.get("background", "dmg_background.png")

# ── Disk Image ──
volume_name = "Lithe"
format = "UDZO"
filesystem = "HFS+"
size = None

# ── Files ──
files = [app_path]
symlinks = {"Applications": "/Applications"}

# ── Background Image ──
# dmgbuild automatically pairs dmg_background.png (440x240) and dmg_background@2x.png (880x480)
# into a multi-resolution HiDPI TIFF via tiffutil.
background = bg_path

# ── Window ──
# 背景图: 440×240
# 窗口 bounds 包含标题栏（32px）和 Finder 底部栏（27px）
# window_height = 240 + 32 + 27 = 299
window_rect = ((200, 200), (440, 299))

default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

# ── Icon View ──
icon_size = 80
text_size = 12
arrange_by = None  # manual placement
grid_spacing = 54
grid_offset = (0, 0)
scroll_position = (0, 0)
label_pos = "bottom"
show_icon_preview = True
show_item_info = False

# ── Icon Positions ──
# y=120 与 240px 背景的垂直中心对齐
icon_locations = {
    "Lithe.app": (110, 120),
    "Applications": (330, 120),
}
