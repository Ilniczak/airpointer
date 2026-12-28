#!/usr/bin/env python3
"""Draw the laptop's screen and the captions onto the rendered desk, and save Assets/Readme/desk.webp.

Run it through Scripts/desk-demo/make.sh: MOTION.json FRAMES_DIR OUT.webp [--stills 0,40,... SHEET.png]
Where the pointer goes, how far the page scrolls and when the space changes all come from MOTION.json, which the app's
own desk mode worked out from the simulated case.
"""
import json
import sys
from functools import lru_cache
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

motion = json.loads(Path(sys.argv[1]).read_text())
folder = Path(sys.argv[2])
layout = json.loads((folder / 'layout.json').read_text())
FPS, TAP = motion['fps'], motion['tap']
SW, SH = map(int, motion['screen'])
W, H = layout['size']
STAGE = 28
INK, GRAY, PAPER = (29, 29, 31), (110, 110, 115), (246, 246, 248)
STEPS = [
    (0.0, 'Slide it like a mouse', 'A quick slide goes further than a slow one.'),
    (3.7, 'Tap its top to click', 'Let the case lie still just before.'),
    (5.4, 'Lift an edge to scroll', 'The near edge scrolls down, the far edge up.'),
    (9.6, 'Tip it to switch spaces', 'Onto its right side for the space on the right.'),
]
FADE = 0.45      # the end fades back into the start


def font(size, weight):
    face = ImageFont.truetype('/System/Library/Fonts/SFNS.ttf', size)
    # San Francisco's axes: width, optical size, grade, weight.
    face.set_variation_by_axes([100, min(96, max(17, size)), 400, weight])
    return face


def smooth(x):
    x = min(1.0, max(0.0, x))
    return x * x * (3 - 2 * x)


def rounded(size, radius, scale=2):
    mask = Image.new('L', (size[0] * scale, size[1] * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size[0] * scale - 1, size[1] * scale - 1), radius * scale, fill=255)
    return mask.resize(size, Image.LANCZOS)


# ------------------------------------------------------------------ what the laptop shows
def hills(seed, size, sky, land):
    """A made-up landscape: a sky and five ridges, each nearer one darker."""
    rng = np.random.default_rng(seed)
    w, h = size
    y = np.linspace(0, 1, h)[:, None, None]
    picture = np.array(sky[0]) * (1 - y) + np.array(sky[1]) * y
    picture = np.repeat(picture, w, axis=1)
    x = np.linspace(0, 1, w)
    rows = np.arange(h)[:, None]
    sun = (rng.uniform(0.2, 0.8) * w, rng.uniform(0.22, 0.4) * h)
    far = np.hypot(np.arange(w)[None, :] - sun[0], rows - sun[1])
    disc = np.clip((h * 0.075 - far) + 0.5, 0, 1)[..., None]
    halo = np.exp(-far / (h * 0.28))[..., None] * 0.45
    picture = picture * (1 - np.maximum(disc, halo)) + np.array((255, 246, 226)) * np.maximum(disc, halo)
    for k in range(5):
        ridge = 0.46 + 0.11 * k + sum(rng.uniform(0.02, 0.065) / (n + 1) * np.sin(2 * np.pi * (rng.uniform(0.5, 1.4) * (n + 1) * x + rng.uniform()))
                                      for n in range(4))
        cover = np.clip(rows - ridge[None, :] * h + 0.5, 0, 1)[..., None]
        t = k / 4
        picture = picture * (1 - cover) + (np.array(land[0]) * (1 - t) + np.array(land[1]) * t) * cover
    return Image.fromarray(picture.clip(0, 255).astype(np.uint8))


PALETTES = [(((250, 196, 150), (252, 226, 196)), ((206, 146, 128), (74, 52, 70))),
            (((126, 170, 210), (214, 230, 240)), ((142, 172, 180), (32, 62, 66))),
            (((236, 206, 160), (248, 234, 204)), ((184, 178, 128), (62, 80, 48))),
            (((88, 84, 134), (232, 168, 160)), ((132, 98, 138), (30, 28, 56))),
            (((176, 204, 214), (238, 240, 232)), ((160, 184, 164), (44, 78, 62))),
            (((244, 170, 128), (250, 214, 170)), ((190, 116, 98), (58, 40, 54)))]
PAGE = (110, 92, 1292, 850)      # the window: x, y, width, height
HEADER = 206


def pill(draw, box, label, on, face):
    draw.rounded_rectangle(box, (box[3] - box[1]) / 2, fill=INK if on else (226, 226, 231))
    draw.text(((box[0] + box[2]) / 2, (box[1] + box[3]) / 2), label, font=face, fill=PAPER if on else INK, anchor='mm')


@lru_cache(None)
def story():
    page = Image.new('RGB', (PAGE[2], 1100), PAPER)
    page.paste(hills(4, (PAGE[2] - 112, 420), *PALETTES[1]), (56, 0), rounded((PAGE[2] - 112, 420), 26))
    draw = ImageDraw.Draw(page)
    for n, line in enumerate(('We took the early train and walked until the', 'valley opened up. Nobody said much. There was',
                              'coffee in a flask, and the fog was still lying', 'between the trees when the sun came over.')):
        draw.text((56, 462 + n * 58), line, font=font(42, 400), fill=(58, 58, 62))
    return page


@lru_cache(None)
def photos():
    page = Image.new('RGB', (PAGE[2], 1700), PAPER)
    w, h, gap = 378, 300, 23
    for n in range(15):
        page.paste(hills(20 + n, (w, h), *PALETTES[(n * 5 + n // 3) % 6]), (56 + n % 3 * (w + gap), n // 3 * (h + gap)), rounded((w, h), 22))
    return page


def desktop(top, bottom):
    y = np.linspace(0, 1, SH)[:, None, None]
    ramp = np.repeat(np.array(top) * (1 - y) + np.array(bottom) * y, SW, axis=1)
    return Image.fromarray(ramp.astype(np.uint8))


def window(image, content, radius=26):
    x, y, w, h = PAGE
    shade = Image.new('L', image.size, 0)
    shade.paste(rounded((w, h), radius, 1).point(lambda v: v * 120 // 255), (x, y + 18))
    image.paste((0, 0, 0), (0, 0), shade.filter(ImageFilter.GaussianBlur(26)))
    image.paste(content, (x, y), rounded((w, h), radius))


@lru_cache(8)
def first_space(tab, scroll, pressed):
    """The trip: `tab` 0 shows the story, 1 the photos."""
    content = Image.new('RGB', PAGE[2:], PAPER)
    body = story() if tab == 0 else photos() if tab == 1 else Image.blend(story().crop((0, 0, PAGE[2], 1100)), photos().crop((0, 0, PAGE[2], 1100)), tab)
    content.paste(body.crop((0, scroll, PAGE[2], scroll + PAGE[3] - HEADER)), (0, HEADER))
    draw = ImageDraw.Draw(content)
    draw.rectangle((0, 0, PAGE[2], HEADER - 24), fill=PAPER)
    if scroll:
        draw.line((0, HEADER - 24, PAGE[2], HEADER - 24), fill=(214, 214, 219), width=3)
    draw.text((56, 98), 'A day in the hills', font=font(72, 700), fill=INK, anchor='lm')
    # The Photos tab sits where the simulated case took the pointer.
    bx, by = motion['button'][0] - PAGE[0], motion['button'][1] - PAGE[1] - 32
    grow = -5 if pressed else 0
    pill(draw, (bx - 330, by - 42, bx - 118, by + 42), 'Story', tab < 0.5, font(42, 600))
    pill(draw, (bx - 106 - grow, by - 42 - grow, bx + 126 + grow, by + 42 + grow), 'Photos', tab >= 0.5, font(42, 600))
    image = desktop((74, 92, 116), (36, 44, 62))
    window(image, content)
    return image


@lru_cache(None)
def second_space():
    """The space on the right: a week."""
    content = Image.new('RGB', PAGE[2:], (34, 34, 37))
    draw = ImageDraw.Draw(content)
    draw.text((56, 98), 'This week', font=font(72, 700), fill=PAPER, anchor='lm')
    column = (PAGE[2] - 112) / 5
    for d, day in enumerate(('Mon', 'Tue', 'Wed', 'Thu', 'Fri')):
        x = 56 + d * column
        draw.text((x + 14, 204), day, font=font(40, 600), fill=(168, 168, 174), anchor='lm')
        draw.line((x, 246, x, PAGE[3]), fill=(58, 58, 62), width=3)
    blocks = ((0, 280, 150, 0), (0, 520, 210, 3), (1, 350, 240, 1), (2, 270, 120, 2), (2, 470, 250, 0), (3, 400, 170, 4), (4, 290, 270, 1), (4, 620, 130, 2))
    colors = ((214, 142, 104), (112, 152, 184), (150, 160, 104), (142, 116, 166), (104, 158, 140))
    names = ('Run', 'Train', 'Plan', 'Call', 'Lunch', 'Build', 'Hike', 'Film')
    for (d, y, h, c), name in zip(blocks, names):
        x = 56 + d * column
        draw.rounded_rectangle((x + 12, y, x + column - 12, y + h), 18, fill=colors[c])
        draw.text((x + 34, y + 40), name, font=font(40, 600), fill=(24, 24, 26), anchor='lm')
    image = desktop((112, 78, 74), (48, 36, 52))
    window(image, content)
    return image


def pointer_shape(scale=3.1):
    points = [(0, 0), (0, 16.6), (3.9, 13.1), (6.5, 19.2), (9.3, 18.0), (6.7, 12.0), (11.9, 12.0)]
    k = 4
    big = Image.new('RGBA', (int(16 * scale * k), int(24 * scale * k)), (0, 0, 0, 0))
    draw = ImageDraw.Draw(big)
    shape = [((x + 1.6) * scale * k, (y + 1.8) * scale * k) for x, y in points]
    draw.polygon(shape, fill=(0, 0, 0, 255))
    draw.line([*shape, shape[0], shape[1]], fill=(255, 255, 255, 255), width=int(1.5 * scale * k), joint='curve')
    draw.polygon(shape, fill=(0, 0, 0, 255))
    return big.resize((big.width // k, big.height // k), Image.LANCZOS), (1.6 * scale, 1.8 * scale)


POINTER, POINTER_AT = pointer_shape()


def space_at(t):
    """0 on the first space, 1 on the one to its right. The Mac takes about half a second to move."""
    at = 0.0
    for s in motion['spaces']:
        at += s['way'] * smooth((t - s['t'] - 0.08) / 0.55)
    return min(1.0, max(0.0, at))


def screen_at(frame):
    t = frame['t']
    tab = round(smooth((t - TAP - 0.06) / 0.25) * 6) / 6
    left = first_space(tab, max(0, round(-frame['scroll'])), TAP <= t < TAP + 0.16)
    space = space_at(t)
    image = left.copy()
    if space:
        shift = round(space * (SW + 40))
        image = Image.new('RGB', (SW, SH), (10, 10, 12))
        image.paste(left, (-shift, 0))
        image.paste(second_space(), (SW + 40 - shift, 0))
    draw = ImageDraw.Draw(image)
    image.paste(Image.blend(image.crop((0, 0, SW, 44)), Image.new('RGB', (SW, 44), (16, 16, 18)), 0.72), (0, 0))
    draw.ellipse((SW - 66, 12, SW - 46, 32), fill=(240, 74, 56))      # AirPointer in the menu bar, pointing
    x, y = frame['cursor']
    if 0 <= t - TAP < 0.4:
        p = (t - TAP) / 0.4
        ring = Image.new('L', image.size, 0)
        r = 20 + 62 * smooth(p)
        ImageDraw.Draw(ring).ellipse((x - r, y - r, x + r, y + r), outline=int(230 * (1 - p)), width=9)
        image.paste((240, 74, 56), (0, 0), ring)
    image.paste(POINTER, (round(x - POINTER_AT[0]), round(y - POINTER_AT[1])), POINTER)
    return image


# ------------------------------------------------------------------ onto the picture
def perspective(source, target):
    rows, values = [], []
    for (x, y), (u, v) in zip(target, source):
        rows += [[x, y, 1, 0, 0, 0, -u * x, -u * y], [0, 0, 0, x, y, 1, -v * x, -v * y]]
        values += [u, v]
    return np.linalg.solve(np.array(rows, float), np.array(values, float))


SS = 2
xs, ys = [p[0] for p in layout['screen']], [p[1] for p in layout['screen']]
SBOX = (int(min(xs)) - 5, int(min(ys)) - 5, int(max(xs)) + 6, int(max(ys)) + 6)
SSIZE = (SBOX[2] - SBOX[0], SBOX[3] - SBOX[1])
WARP = perspective([(0, 0), (SW, 0), (SW, SH), (0, SH)], [((x - SBOX[0]) * SS, (y - SBOX[1]) * SS) for x, y in layout['screen']])
SCREEN_MASK = rounded((SW, SH), 30).transform((SSIZE[0] * SS, SSIZE[1] * SS), Image.PERSPECTIVE, WARP, Image.BICUBIC).resize(SSIZE, Image.LANCZOS)

SCREEN_EDGE = SCREEN_MASK.filter(ImageFilter.MaxFilter(5))      # covers the blank screen's own soft edge


def lift_blacks(image):
    """The dark of the room becomes the README images' stage."""
    return image.point([round(STAGE + v * (255 - STAGE) / 255) for v in range(256)] * 3)


desk = lift_blacks(Image.open(folder / 'desk.png').convert('RGB'))
MOVING = layout['moving']
MSIZE = (MOVING[2] - MOVING[0], MOVING[3] - MOVING[1])
feather = Image.new('L', MSIZE, 0)
ImageDraw.Draw(feather).rectangle((14, 14, MSIZE[0] if MOVING[2] >= W else MSIZE[0] - 14, MSIZE[1] if MOVING[3] >= H else MSIZE[1] - 14), fill=255)
feather = feather.filter(ImageFilter.GaussianBlur(6))


@lru_cache(4)
def scene(name):
    image = desk.copy()
    image.paste(lift_blacks(Image.open(folder / name).convert('RGB').crop(MOVING)), MOVING[:2], feather)
    return image


def finger_at(t):
    """How firmly a fingertip shows on the case: while it slides, taps, lifts or tips."""
    moving = [(0.40, 1.08), (1.30, 1.98), (2.30, 3.02), (TAP - 0.16, TAP + 0.16), (5.60, 7.36), (7.60, 9.36), (9.85, 11.12), (11.80, 13.07)]
    return max(min(smooth((t - a) / 0.14), smooth((b - t) / 0.14)) for a, b in moving)


def caption(t, strength=1.0):
    layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    step = max(n for n, s in enumerate(STEPS) if t >= s[0])
    draw = ImageDraw.Draw(layer)
    for n in range(len(STEPS)):
        draw.rounded_rectangle((60 + n * 54, 652, 102 + n * 54, 657), 3, fill=(245, 245, 247, 255) if n <= step else (98, 98, 102, 255))
    start, heading, words = STEPS[step]
    shown = strength * (smooth((t - start) / 0.22) if step else 1)
    draw.text((60, 680), heading, font=font(42, 650), fill=(245, 245, 247, round(255 * shown)))
    draw.text((60, 738), words, font=font(27, 400), fill=(178, 178, 184, round(255 * shown)))
    return layer


CORNERS = rounded((W, H), 36)


def picture(index):
    frame, place = motion['frames'][index], layout['frames'][index]
    t = frame['t']
    image = scene(place['image']).copy()
    shown = screen_at(frame).transform((SSIZE[0] * SS, SSIZE[1] * SS), Image.PERSPECTIVE, WARP, Image.BICUBIC).resize(SSIZE, Image.LANCZOS)
    image.paste((8, 8, 9), SBOX[:2], SCREEN_EDGE)
    image.paste(shown, SBOX[:2], SCREEN_MASK)
    firm = finger_at(t)
    if firm > 0:
        x, y = place['touch']
        r = 25 + 9 * (1 - firm)
        box, k = (round(x) - 48, round(y) - 48), 4
        disc, ring = Image.new('L', (96 * k, 96 * k), 0), Image.new('L', (96 * k, 96 * k), 0)
        around = [(x - box[0] - r) * k, (y - box[1] - r) * k, (x - box[0] + r) * k, (y - box[1] + r) * k]
        ImageDraw.Draw(disc).ellipse(around, fill=round(135 * firm))
        ImageDraw.Draw(ring).ellipse(around, outline=round(240 * firm), width=round(3.2 * k))
        image.paste((52, 52, 58), box, disc.resize((96, 96), Image.LANCZOS))
        image.paste((255, 255, 255), box, ring.resize((96, 96), Image.LANCZOS))
    return image


def finished(index):
    image, t = picture(index), motion['frames'][index]['t']
    words = caption(t)
    left = motion['length'] - t
    if left <= FADE:
        # The last words go before the first ones come back, so they never overlap.
        gone = 1 - (left - 1 / FPS) / FADE
        image = Image.blend(image, picture(0), smooth(gone))
        words = caption(t, smooth(1 - gone * 2)) if gone < 0.5 else caption(0, smooth(gone * 2 - 1))
    image.paste(words, (0, 0), words)
    image = image.convert('RGBA')
    image.putalpha(CORNERS)
    return image


if '--stills' in sys.argv:
    at = sys.argv.index('--stills')
    chosen = [int(i) for i in sys.argv[at + 1].split(',')]
    sheet = Image.new('RGB', (W * 2, H * ((len(chosen) + 1) // 2)), (13, 17, 23))
    for n, i in enumerate(chosen):
        still = finished(i)
        sheet.paste(still, ((n % 2) * W, (n // 2) * H), still)
    sheet.save(sys.argv[at + 2])
else:
    frames = [finished(i) for i in range(len(motion['frames']))]
    frames[0].save(sys.argv[3], save_all=True, append_images=frames[1:], duration=round(1000 / FPS), loop=0, quality=88, method=4, kmin=9, kmax=20)
    print('SAVED', sys.argv[3], len(frames), 'frames', round(Path(sys.argv[3]).stat().st_size / 1e6, 2), 'MB')
