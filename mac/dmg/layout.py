# How the Mac installer's window looks: where each icon goes, and the picture behind them. Finder keeps this in a hidden
# file, which build.sh copies from here (DS_Store). Only needed again after changing this file or the app's name.
# From this folder: uvx dmgbuild==2.0.0 -s layout.py "Anypair Headphones" /tmp/layout.dmg, then copy .DS_Store out of that disk.
files = ['../Anypair Headphones.app']
symlinks = {'Applications': '/Applications'}
background = 'background.tiff'
window_rect = ((240, 200), (640, 448))  # 28 of the height is the title bar
icon_locations = {'Anypair Headphones.app': (170, 266), 'Applications': (470, 266)}
icon_size, text_size = 128, 13
default_view = 'icon-view'
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
