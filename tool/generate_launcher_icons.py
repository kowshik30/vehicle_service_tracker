"""Generate MyGarage Android launcher resources. Requires Pillow; no app build."""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / 'android/app/src/main/res'
BRAND = ROOT / 'assets/branding'
NAVY, BLUE, WHITE, ICE = '#111D32', '#3268EF', '#F4F7FF', '#57C8FF'
# Artwork uses the Android adaptive icon's 108dp canvas and stays inside
# the central safe region so circle, squircle and rounded-square masks fit.
shapes = [
    ('line', [(28, 45), (54, 28), (80, 45)], BLUE, 5),
    ('line', [(33, 44), (33, 76), (75, 76), (75, 44)], BLUE, 4.5),
    ('polygon', [(41, 58), (44, 49), (64, 49), (67, 58)], WHITE),
    ('polygon', [(47, 52), (61, 52), (63, 57), (45, 57)], NAVY),
    ('rect', (41, 66, 46, 73), WHITE, 1.5),
    ('rect', (62, 66, 67, 73), WHITE, 1.5),
    ('rect', (39, 57, 69, 69), WHITE, 3.5),
    ('rect', (42, 61, 48, 63.5), ICE, 1),
    ('rect', (60, 61, 66, 63.5), ICE, 1),
    ('rect', (51, 62, 57, 64), NAVY, 1),
]

def rect_path(box, r):
    x, y, right, bottom = box
    return (f'M{x+r},{y} H{right-r} Q{right},{y} {right},{y+r} '
            f'V{bottom-r} Q{right},{bottom} {right-r},{bottom} '
            f'H{x+r} Q{x},{bottom} {x},{bottom-r} V{y+r} Q{x},{y} {x+r},{y} Z')

def path(points):
    return 'M' + ' L'.join(f'{x},{y}' for x, y in points)

vector, svg = [], []
for kind, coords, color, *detail in shapes:
    if kind == 'rect':
        data = rect_path(coords, detail[0])
    else:
        data = path(coords) + (' Z' if kind == 'polygon' else '')
    if kind == 'line':
        width = detail[0]
        vector.append(f'<path android:pathData="{data}" android:fillColor="#00000000" android:strokeColor="{color}" android:strokeWidth="{width}" android:strokeLineCap="round" android:strokeLineJoin="round"/>')
        svg.append(f'<path d="{data}" fill="none" stroke="{color}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"/>')
    else:
        vector.append(f'<path android:pathData="{data}" android:fillColor="{color}"/>')
        svg.append(f'<path d="{data}" fill="{color}"/>')

(RES / 'drawable/ic_launcher_foreground.xml').write_text(
    '<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">\n'
    + '\n'.join(vector) + '\n</vector>\n')
BRAND.mkdir(parents=True, exist_ok=True)
(BRAND / 'mygarage_icon.svg').write_text(
    '<svg xmlns="http://www.w3.org/2000/svg" width="108" height="108" viewBox="0 0 108 108">\n'
    f'<rect width="108" height="108" rx="24" fill="{NAVY}"/>\n' + '\n'.join(svg) + '\n</svg>\n')

# Render primitives at 4x preview resolution, then downsample each density.
size = 4096
scale = size / 108
art = Image.new('RGBA', (size, size))
draw = ImageDraw.Draw(art)
draw.rounded_rectangle((0, 0, size-1, size-1), radius=size*.22, fill=NAVY)
def xy(x, y):
    # Legacy icons have no adaptive inset; enlarge the mark within its tile.
    return ((54 + (x-54)*1.35)*scale, (54 + (y-54)*1.35)*scale)
for kind, coords, color, *detail in shapes:
    if kind == 'rect':
        x, y, right, bottom = coords
        draw.rounded_rectangle((*xy(x, y), *xy(right, bottom)), radius=detail[0]*scale*1.35, fill=color)
    elif kind == 'polygon':
        draw.polygon([xy(x, y) for x, y in coords], fill=color)
    else:
        points = [xy(x, y) for x, y in coords]
        width = detail[0]*scale*1.35
        draw.line(points, fill=color, width=round(width), joint='curve')
        for x, y in points:
            r = width/2
            draw.ellipse((x-r, y-r, x+r, y+r), fill=color)
for density, pixels in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    directory = RES / f'mipmap-{density}'
    directory.mkdir(parents=True, exist_ok=True)
    art.resize((pixels, pixels), getattr(Image, 'Resampling', Image).LANCZOS).save(directory / 'ic_launcher.png')
art.resize((1024, 1024), getattr(Image, 'Resampling', Image).LANCZOS).save(BRAND / 'mygarage_icon.png')
