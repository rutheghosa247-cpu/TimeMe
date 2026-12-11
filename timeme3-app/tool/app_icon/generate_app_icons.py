"""Generates every TimeMe app icon from one logo definition.

Run from timeme3-app/:   python tool/app_icon/generate_app_icons.py
Needs Pillow (pip install pillow).

The logo: a straight T whose bar spans the icon, a small "IME" tucked under
the bar, and a large "ME" below. Two colour variants from the brand palette
(lib/theme/app_palette.dart):
  light: Harbour Teal lettering on Mist with a soft Sand glow
  dark:  Sand lettering on Night Teal with a Teal glow

Writes:
  android/app/src/main/res/  adaptive icons (vector layers) for both variants,
                             a monochrome layer for themed icons, legacy PNGs
                             for Android 7.x, and the notification icon
  ios/Runner/Assets.xcassets/AppIcon.appiconset/   light variant
  web/icons/, web/favicon.png                       light variant
  tool/app_icon/preview.png                         both variants side by side
"""
import json
import os
from PIL import Image, ImageDraw

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
RES = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')

# Brand palette.
TEAL = '#24666B'
TEAL_DEEP = '#1B4F53'
TEAL_NIGHT = '#0E2426'
MIST = '#E5E1E1'
SAND = '#E0D4A9'

# ---------------------------------------------------------------- geometry
# Design box: 100 x 100 units. Paths use ('M'|'L', x, y) commands.
BIG, BAR, SMALL = 7.0, 6.4, 3.3  # stroke widths

STROKES = [
    ([('M', 8, 13), ('L', 92, 13)], BAR, 'main'),                      # T bar
    ([('M', 26, 13), ('L', 26, 93)], BIG, 'main'),                     # T stem
    ([('M', 39, 93), ('L', 39.5, 54), ('L', 48, 72), ('L', 56.5, 54),
      ('L', 57, 93)], BIG, 'main'),                                    # big M
    ([('M', 89, 53), ('L', 68.5, 53.5), ('L', 68.5, 93),
      ('L', 91, 92.5)], BIG, 'main'),                                  # big E
    ([('M', 68.5, 73), ('L', 86, 72.5)], BIG, 'main'),                 # E middle
    ([('M', 42.5, 27.5), ('L', 42, 44)], SMALL, 'small'),              # small I
    ([('M', 47.5, 44), ('L', 48.5, 28), ('L', 54, 37.5), ('L', 59.5, 28),
      ('L', 60.5, 44)], SMALL, 'small'),                               # small M
    ([('M', 78.5, 28), ('L', 66.5, 28.5), ('L', 66, 44),
      ('L', 79.5, 43.5)], SMALL, 'small'),                             # small E
    ([('M', 66.3, 36), ('L', 75.5, 36)], SMALL, 'small'),              # E middle
]

# Drawing bounds including stroke widths, for centring.
BOX = (8 - BAR / 2, 13 - BAR / 2, 92 + BAR / 2, 93 + BIG / 2)

# Glow: radial gradient in the top-right, in shares of the visible icon.
GLOW_CENTER = (0.92, 0.06)
GLOW_RADIUS = 0.7
GLOW_STOPS = [(0.0, 1.0), (0.4, 0.6), (1.0, 0.0)]  # (offset, share of alpha)

VARIANTS = {
    'light': dict(bg=MIST, glow=SAND, glow_alpha=0.9, main=TEAL, small=TEAL_DEEP),
    'dark': dict(bg=TEAL_NIGHT, glow=TEAL, glow_alpha=0.45, main=SAND, small=MIST),
}


def fit(content, size):
    """Scale and offset that centre the drawing at `content` x `size`."""
    bw, bh = BOX[2] - BOX[0], BOX[3] - BOX[1]
    k = size * content / max(bw, bh)
    return k, (size - bw * k) / 2 - BOX[0] * k, (size - bh * k) / 2 - BOX[1] * k


# ---------------------------------------------------------------- raster
def _glow_alpha(t):
    for (o0, a0), (o1, a1) in zip(GLOW_STOPS, GLOW_STOPS[1:]):
        if t <= o1:
            return a0 + (a1 - a0) * (t - o0) / (o1 - o0)
    return 0.0


def background(variant, S):
    v = VARIANTS[variant]
    img = Image.new('RGBA', (S, S), v['bg'])
    # Same maths as Android's radial gradient: alpha falls linearly between
    # the stops with distance from the centre. Computed at 256 px, then scaled.
    n = 256
    alpha = Image.new('L', (n, n))
    cx, cy = GLOW_CENTER[0] * n, GLOW_CENTER[1] * n
    alpha.putdata([
        round(255 * v['glow_alpha'] * _glow_alpha(
            min(1.0, ((x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2) ** 0.5 / (GLOW_RADIUS * n))))
        for y in range(n) for x in range(n)])
    glow = Image.new('RGBA', (S, S), v['glow'])
    glow.putalpha(alpha.resize((S, S), Image.BILINEAR))
    return Image.alpha_composite(img, glow)


def strokes(S, colours, content):
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    k, dx, dy = fit(content, S)
    for path, width, role in STROKES:
        col, w = colours[role], width * k
        pts = [(c[1] * k + dx, c[2] * k + dy) for c in path]
        d.line(pts, fill=col, width=round(w), joint='curve')
        r = w / 2
        for x, y in pts:  # round caps and joins
            d.ellipse((x - r, y - r, x + r, y + r), fill=col)
    return layer


def icon(variant, size, content=0.74, shape=None, ss=4):
    """Full icon: background, glow and lettering. shape: None|'round'|'circle'."""
    v = VARIANTS[variant]
    S = size * ss
    img = Image.alpha_composite(background(variant, S),
                                strokes(S, {'main': v['main'], 'small': v['small']}, content))
    if shape:
        mask = Image.new('L', (S, S), 0)
        md = ImageDraw.Draw(mask)
        if shape == 'circle':
            md.ellipse((0, 0, S - 1, S - 1), fill=255)
        else:
            md.rounded_rectangle((0, 0, S - 1, S - 1), radius=S * 0.22, fill=255)
        img.putalpha(mask)
    return img.resize((size, size), Image.LANCZOS)


# ---------------------------------------------------------------- vectors
def vector(paths_xml, size_dp, viewport, extra_ns=''):
    return (f'<?xml version="1.0" encoding="utf-8"?>\n'
            f'<!-- Generated by tool/app_icon/generate_app_icons.py. Do not edit. -->\n'
            f'<vector xmlns:android="http://schemas.android.com/apk/res/android"{extra_ns}\n'
            f'    android:width="{size_dp}dp"\n    android:height="{size_dp}dp"\n'
            f'    android:viewportWidth="{viewport}"\n    android:viewportHeight="{viewport}">\n'
            f'{paths_xml}</vector>\n')


def stroke_paths(viewport, content, colours):
    k, dx, dy = fit(content, viewport)
    out = []
    for path, width, role in STROKES:
        data = ' '.join(f'{c[0]}{c[1] * k + dx:.2f},{c[2] * k + dy:.2f}' for c in path)
        out.append(f'    <path\n        android:pathData="{data}"\n'
                   f'        android:strokeColor="{colours[role]}"\n'
                   f'        android:strokeWidth="{width * k:.2f}"\n'
                   f'        android:strokeLineCap="round"\n'
                   f'        android:strokeLineJoin="round" />\n')
    return ''.join(out)


def background_vector(variant):
    v = VARIANTS[variant]
    # Adaptive icons are 108dp; launchers show the middle 72dp.
    cx, cy = 18 + GLOW_CENTER[0] * 72, 18 + GLOW_CENTER[1] * 72
    a = v['glow_alpha']
    rgb = v['glow'][1:]
    items = ''.join(
        f'                <item android:offset="{o}" android:color="#{round(255 * a * s):02X}{rgb}" />\n'
        for o, s in GLOW_STOPS)
    body = (f'    <path\n        android:fillColor="{v["bg"]}"\n'
            f'        android:pathData="M0,0h108v108h-108z" />\n'
            f'    <path android:pathData="M0,0h108v108h-108z">\n'
            f'        <aapt:attr name="android:fillColor">\n'
            f'            <gradient\n                android:type="radial"\n'
            f'                android:centerX="{cx:.1f}"\n                android:centerY="{cy:.1f}"\n'
            f'                android:gradientRadius="{GLOW_RADIUS * 72:.1f}">\n'
            f'{items}            </gradient>\n        </aapt:attr>\n    </path>\n')
    return vector(body, 108, 108, '\n    xmlns:aapt="http://schemas.android.com/aapt"')


ADAPTIVE_CONTENT = 46 / 108  # lettering stays inside the 66dp safe circle


def adaptive_xml(suffix):
    return ('<?xml version="1.0" encoding="utf-8"?>\n'
            '<!-- Generated by tool/app_icon/generate_app_icons.py. Do not edit. -->\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            f'    <background android:drawable="@drawable/ic_launcher_background{suffix}" />\n'
            f'    <foreground android:drawable="@drawable/ic_launcher_foreground{suffix}" />\n'
            '    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />\n'
            '</adaptive-icon>\n')


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)


def save(img, path, rgb=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    (img.convert('RGB') if rgb else img).save(path, optimize=True)


# ---------------------------------------------------------------- outputs
def android():
    draw = os.path.join(RES, 'drawable')
    for variant, suffix in (('light', ''), ('dark', '_dark')):
        v = VARIANTS[variant]
        write(os.path.join(draw, f'ic_launcher_background{suffix}.xml'), background_vector(variant))
        write(os.path.join(draw, f'ic_launcher_foreground{suffix}.xml'),
              vector(stroke_paths(108, ADAPTIVE_CONTENT, {'main': v['main'], 'small': v['small']}), 108, 108))
        write(os.path.join(RES, 'mipmap-anydpi-v26', f'ic_launcher{suffix}.xml'), adaptive_xml(suffix))
        # Android 7.x has no adaptive icons: plain rounded-square PNGs.
        for folder, px in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
            save(icon(variant, px, content=0.68, shape='round'),
                 os.path.join(RES, f'mipmap-{folder}', f'ic_launcher{suffix}.png'))
    white = {'main': '#FFFFFF', 'small': '#FFFFFF'}
    write(os.path.join(draw, 'ic_launcher_monochrome.xml'),
          vector(stroke_paths(108, ADAPTIVE_CONTENT, white), 108, 108))
    # Status-bar icon: white on transparent, 24dp with 2dp padding.
    write(os.path.join(draw, 'ic_stat_timeme.xml'), vector(stroke_paths(24, 20 / 24, white), 24, 24))


def ios():
    folder = os.path.join(ROOT, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
    with open(os.path.join(folder, 'Contents.json'), encoding='utf-8') as f:
        images = json.load(f)['images']
    big = icon('light', 1024)  # iOS applies its own rounded mask; no alpha allowed
    for entry in images:
        name = entry.get('filename')
        if not name:
            continue
        pt = float(entry['size'].split('x')[0])
        px = round(pt * int(entry['scale'][0]))
        save(big.resize((px, px), Image.LANCZOS), os.path.join(folder, name), rgb=True)


def web():
    icons = os.path.join(ROOT, 'web', 'icons')
    for px in (192, 512):
        save(icon('light', px), os.path.join(icons, f'Icon-{px}.png'), rgb=True)
        # Maskable icons may be cropped to a circle of 80%: keep lettering small.
        save(icon('light', px, content=0.55), os.path.join(icons, f'Icon-maskable-{px}.png'))
    save(icon('light', 16, content=0.9, shape='round', ss=8), os.path.join(ROOT, 'web', 'favicon.png'))


def preview():
    sheet = Image.new('RGB', (960, 500), '#FFFFFF')
    for i, variant in enumerate(('light', 'dark')):
        x = 40 + i * 470
        sheet.paste(big := icon(variant, 400, shape='round'), (x, 50), big)
    save(sheet, os.path.join(ROOT, 'tool', 'app_icon', 'preview.png'))


if __name__ == '__main__':
    android()
    ios()
    web()
    preview()
    print('App icons written.')
