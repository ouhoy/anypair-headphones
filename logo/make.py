"""Draws the logo for both systems from one set of measurements. Run: python3 logo/make.py (needs Xcode 26 or later, librsvg and ImageMagick)."""
import json, os, shutil, subprocess, tempfile
os.chdir(os.path.dirname(os.path.abspath(__file__)))

# The shape on a 1024 canvas: two ear cups that are also two switches, one up and one down.
CX, CW, CH, TOP, KNOB, BAND, OUT = 238, 264, 444, 450, 100, 98, 52
L, R, GAP = 512 - CX, 512 + CX, CW / 2 - KNOB

def pill(x, y, w, h): return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{w / 2}"/>'
def circle(x, y, r): return f'<circle cx="{x}" cy="{y}" r="{r}"/>'
def arch(x, y, r, w, leg):
    o, i = r + w / 2, r - w / 2
    return f'<path d="M{x-o} {y+leg}V{y}A{o} {o} 0 0 1 {x+o} {y}V{y+leg}H{x+i}V{y}A{i} {i} 0 0 0 {x-i} {y}V{y+leg}Z"/>'

band = arch(512, TOP + 10, CX + OUT, BAND, 60)
cups = pill(L - CW / 2, TOP, CW, CH) + pill(R - CW / 2, TOP, CW, CH)
knobs = circle(L, TOP + CH - KNOB - GAP, KNOB) + circle(R, TOP + KNOB + GAP, KNOB)
svg = lambda body, box='0 0 1024 1024': f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{box}">{body}</svg>\n'
def save(name, text): open(name, 'w').write(text)

# Mac: flat layers only. macOS adds the glass, light, shadow and rounded square itself.
def rgb(h): return 'srgb:' + ','.join(f'{int(h[i:i+2], 16) / 255:.5f}' for i in (1, 3, 5)) + ',1.00000'
def down(a, b): return {'linear-gradient': [rgb(a), rgb(b)], 'orientation': {'start': {'x': .5, 'y': 0}, 'stop': {'x': .5, 'y': 1}}}
def modes(light, dark): return [{'value': light}, {'appearance': 'dark', 'value': dark}]
shutil.rmtree('Logo.icon', ignore_errors=True); os.makedirs('Logo.icon/Assets')
groups = []
for name, shape, fill, shadow in (
        ('knobs', knobs, modes({'solid': rgb('#FFFFFF')}, {'solid': rgb('#FFFFFF')}), .5),
        ('cups', cups, modes(down('#FF7043', '#E2431C'), down('#FF7A50', '#E84A22')), .45),
        ('band', band, modes({'solid': rgb('#8F2A12')}, {'solid': rgb('#C2411C')}), .25)):
    save(f'Logo.icon/Assets/{name}.svg', svg(shape))
    groups.append({'layers': [{'image-name': name + '.svg', 'name': name, 'glass': True, 'fill-specializations': fill}],
                   'shadow': {'kind': 'neutral', 'opacity': shadow}, 'specular': True, 'translucency': {'enabled': False, 'value': .5}})
save('Logo.icon/icon.json', json.dumps({'fill-specializations': modes(down('#FFFFFF', '#ECEDEF'), down('#2F3237', '#17181A')),
     'groups': groups, 'supported-platforms': {'squares': ['macOS']}}, indent=2) + '\n')

# Windows: no tile, light from the top left at 120 degrees, and each shadow kept inside the shape below it.
def slope(id, a, b): return f'<linearGradient id="{id}" x1=".25" y1="0" x2=".75" y2="1"><stop stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient>'
def shade(shape, clip): return ''.join(f'<g clip-path="url(#{clip})"><g filter="url(#{f})" opacity="{o}">{shape}</g></g>' for f, o in (('near', .22), ('far', .30)))
defs = ('<defs>' + slope('b', '#CB4620', '#B83A17') + slope('c', '#FC6C3C', '#DB3E18') + slope('k', '#FFFFFF', '#FBEFEA')
        + f'<clipPath id="inBand">{band}</clipPath><clipPath id="inCups">{cups}</clipPath>'
        + '<filter id="near" x="-50%" y="-50%" width="200%" height="200%"><feOffset dy="6"/><feGaussianBlur stdDeviation="5"/></filter>'
        + '<filter id="far" x="-50%" y="-50%" width="200%" height="200%"><feOffset dy="24"/><feGaussianBlur stdDeviation="20"/></filter></defs>')
save('windows.svg', svg(defs + f'<g fill="url(#b)">{band}</g>' + shade(cups, 'inBand') + f'<g fill="url(#c)">{cups}</g>'
     + shade(knobs, 'inCups') + f'<g fill="url(#k)">{knobs}</g>', '110 109 804 804'))

# Below 32 pixels, shapes are redrawn on whole pixels: (cup width, cup height, side margin, band width, knob radius).
small = {16: (5, 9, 1, 2, 1.5), 20: (6, 11, 1, 2, 2), 24: (7, 13, 1, 3, 2.5)}
def tiny(n):
    w, h, m, b, k = small[n]; top, g, r = n - 1 - h, w / 2 - k, n / 2 - m - 1 - b / 2
    c = pill(m, top, w, h) + pill(n - m - w, top, w, h)
    s = circle(m + w / 2, top + h - g - k, k) + circle(n - m - w / 2, top + g + k, k)
    return svg(f'<g fill="#C2411C">{arch(n / 2, 1 + b / 2 + r, r, b, max(1, top - r - b / 2))}</g><g fill="#E5481C">{c}</g><g fill="#fff">{s}</g>', f'0 0 {n} {n}')

# The Mac installer's window, 640 by 420 points: the app and the Applications folder are the ear cups, and the
# headband is the arrow between them. Kept light, because Finder writes the names in black even in dark mode.
def installer():
    left, right, top, tip, head = 170, 470, 150, 184, 21
    return svg('<defs><linearGradient id="p" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#FFFAF7"/><stop offset="1" stop-color="#FAE6DD"/></linearGradient>'
        f'<linearGradient id="o" gradientUnits="userSpaceOnUse" x1="{left}" y1="0" x2="{right}" y2="0"><stop stop-color="#FFD2C2"/><stop offset=".9" stop-color="#E8481F"/></linearGradient></defs>'
        '<rect width="640" height="420" fill="url(#p)"/><g fill="none" stroke-width="20" stroke-linecap="round" stroke-linejoin="round">'
        f'<path stroke="url(#o)" d="M{left} {tip}V{top}A150 122 0 0 1 {right} {top}V{tip}"/>'
        f'<path stroke="#E8481F" d="M{right - head} {tip - head}L{right} {tip}L{right + head} {tip - head}"/></g>', '0 0 640 420')

# The side of the Windows installer: the logo, large, running off the edge.
def welcome(top, bottom):
    logo = open('windows.svg').read()
    inner = logo[logo.index('>') + 1:logo.rindex('</svg>')]
    return svg(f'<linearGradient id="p" x1="0" y1="0" x2="0" y2="1"><stop stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>'
               f'<rect width="202" height="386" fill="url(#p)"/><svg x="18" y="86" width="300" height="300" viewBox="110 109 804 804">{inner}</svg>', '0 0 202 386')

with tempfile.TemporaryDirectory() as tmp:
    files = []
    for n in (16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 80, 96, 256):
        files.append(f'{tmp}/{n}.png')
        source = tiny(n) if n in small else open('windows.svg').read()
        subprocess.run(['rsvg-convert', '-w', str(n), '-h', str(n), '-o', files[-1]], input=source, text=True, check=True)
    subprocess.run(['magick', *files, 'Logo.ico'], check=True)
    for scale in (1, 2):
        subprocess.run(['rsvg-convert', '-z', str(scale), '-o', f'{tmp}/{scale}x.png'], input=installer(), text=True, check=True)
        subprocess.run(['magick', f'{tmp}/{scale}x.png', '-units', 'PixelsPerInch', '-density', str(72 * scale), '-compress', 'lzw', f'{tmp}/{scale}x.tiff'], check=True)
    subprocess.run(['tiffutil', '-cat', f'{tmp}/1x.tiff', f'{tmp}/2x.tiff', '-out', '../mac/dmg/background.tiff'], check=True, stderr=subprocess.DEVNULL)
    # with some room around it, because the installer puts it right in the window's corner
    subprocess.run(['magick', files[-1], '-background', 'none', '-gravity', 'center', '-extent', '134%x134%', '../windows/setup/logo.png'], check=True)
    for look, colors in (('light', ('#FFFAF7', '#FAD9CB')), ('dark', ('#3A221B', '#1F1512'))):
        subprocess.run(['rsvg-convert', '-w', '534', '-o', f'../windows/setup/{look}.png'], input=welcome(*colors), text=True, check=True)
# The picture at the top of the README, drawn by Apple's own tool.
subprocess.run(['/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool', 'Logo.icon', '--export-image',
                '--output-file', 'logo.png', '--platform', 'macOS', '--rendition', 'Default', '--width', '256', '--height', '256', '--scale', '1'],
               check=True, stdout=subprocess.DEVNULL)
