#!/usr/bin/env python3
# Draws Zyxdrasil's icon: Yggdrasil, the world tree, in the green of the
# window's TERM look. The ground between crown and roots is a row of 16
# steps, as in a tracker pattern.
#
#   python3 linux/make-icon.py [out.png] [size]
#
# Needs python3-cairo. Writes linux/zyxdrasil-icon.png (256x256) by default.
import math
import os
import sys

import cairo

FG = (0.33, 1.0, 0.55)      # TERM green, as in src/window/look.c
BG = (0.075, 0.08, 0.078)
GROUND = 156                # y of the ground, in 256x256 units
STEPS_LIT = {0, 3, 4, 7, 8, 10, 12, 15}


def rounded(cr, x, y, w, h, r):
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def fit(cr):
    # the tree is drawn at full size, then fitted inside the tile
    cr.translate(128, 130)
    cr.scale(0.8, 0.8)
    cr.translate(-128, -122)


def branch(cr, x, y, ang, length, width, depth, spread, tips):
    x2 = x + math.cos(ang) * length
    y2 = y + math.sin(ang) * length
    cr.set_line_width(width)
    cr.move_to(x, y)
    cr.line_to(x2, y2)
    cr.stroke()
    if depth == 0:
        tips.append((x2, y2))
        return
    for side in (-1, 1):
        branch(cr, x2, y2, ang + side * spread, length * 0.78, width * 0.66,
               depth - 1, spread * 0.92, tips)


def tree(cr):
    cr.save()
    fit(cr)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_width(16)
    cr.move_to(128, GROUND)
    cr.line_to(128, 116)
    cr.stroke()
    crown, roots = [], []
    for side in (-1, 1):
        branch(cr, 128, 116, -math.pi / 2 + side * 0.6, 36, 11, 3, 0.55, crown)
        branch(cr, 128, GROUND, math.pi / 2 + side * 0.85, 28, 10, 2, 0.5, roots)
    for tips, r in ((crown, 7), (roots, 4.5)):
        for x, y in tips:
            cr.arc(x, y, r, 0, 2 * math.pi)
            cr.fill()
    cr.restore()


def steps(cr):
    cr.save()
    fit(cr)
    w, gap, trunk_gap = 9, 3, 14
    x0 = 128 - (16 * w + 15 * gap) / 2
    for i in range(16):
        x = x0 + i * (w + gap) + (trunk_gap if i >= 8 else -trunk_gap)
        cr.rectangle(x, GROUND + 2, w, 6)
        cr.set_source_rgba(*FG, 1.0 if i in STEPS_LIT else 0.22)
        cr.fill()
    cr.restore()


def draw(path, size):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    cr = cairo.Context(surf)
    cr.scale(size / 256.0, size / 256.0)
    rounded(cr, 8, 8, 240, 240, 52)
    cr.set_source_rgb(*BG)
    cr.fill_preserve()
    cr.set_source_rgba(1, 1, 1, 0.07)
    cr.set_line_width(2)
    cr.stroke()

    # glow: the tree painted softly, offset in a disc around itself
    glow = cairo.ImageSurface(cairo.FORMAT_ARGB32, 256, 256)
    gc = cairo.Context(glow)
    gc.set_source_rgb(*FG)
    tree(gc)
    offsets = [(dx, dy) for dx in range(-6, 7, 2) for dy in range(-6, 7, 2)
               if dx * dx + dy * dy <= 36]
    cr.save()
    rounded(cr, 8, 8, 240, 240, 52)
    cr.clip()
    for dx, dy in offsets:
        cr.set_source_surface(glow, dx, dy)
        cr.paint_with_alpha(0.9 / len(offsets))
    cr.restore()

    cr.set_source_rgb(*FG)
    tree(cr)
    steps(cr)
    surf.write_to_png(path)


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "zyxdrasil-icon.png")
    size = int(sys.argv[2]) if len(sys.argv) > 2 else 256
    draw(out, size)
