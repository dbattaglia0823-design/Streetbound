"""Bake seamless, linear RGB detail fields for Streetbound, independent of map size."""
from pathlib import Path
from random import Random
import math
import sys

import numpy as np
from PIL import Image, ImageDraw

N = 384
rng = Random(21049)
noise = np.random.default_rng(49033)


def field(period):
    # Repeat before bicubic reconstruction to preserve both slope and value at seams.
    grid = noise.integers(0, 256, (period, period), dtype=np.uint8)
    image = Image.fromarray(np.tile(grid, (3, 3))).resize((N*3, N*3), Image.Resampling.BICUBIC)
    return np.asarray(image, dtype=float)[N:2*N, N:2*N] - 127.5


def wrapped(draw, line, ink, width=1):
    for dx in (-N, 0, N):
        for dy in (-N, 0, N):
            draw.line([(x+dx, y+dy) for x, y in line], fill=ink, width=width)


def bake(output):
    wear = 128 + .17*field(4) + .13*field(14) + .095*field(50) + .14*field(N)
    stone = 127 + .18*field(18) + .18*field(72)
    grass = 126 + .19*field(8) + .21*field(36)
    images = [Image.fromarray(np.clip(arr, 0, 255).astype('uint8')) for arr in (wear, grass, stone)]
    road, meadow, gravel = map(ImageDraw.Draw, images)
    # Branching seal lines in broken clusters. Change their visibility with a separate macro field.
    for _ in range(9):
        x, y, angle = rng.random()*N, rng.random()*N, rng.random()*math.tau
        for _ in range(rng.randint(7, 23)):
            angle += rng.uniform(-.78, .78)
            length = rng.uniform(2, 8)
            a, b = x + math.cos(angle)*length, y + math.sin(angle)*length
            wrapped(road, [(x, y), (a, b)], rng.randint(20, 60))
            if rng.random() < .19:
                wrapped(road, [(a, b), (a+y-b, b+a-x), (a+y-b+2, b+a-x+4)], 71)
            x, y = a, b
    for _ in range(2700):
        x, y = rng.random()*N, rng.random()*N
        r = rng.uniform(.1, 1.8)
        wrapped(gravel, [(x-r+1, y+1), (x+r+1, y+1)], 61, 2)
        wrapped(gravel, [(x-r, y), (x+r, y)], rng.randint(140, 229), 2)
    for _ in range(1400):
        x, y = rng.random()*N, rng.random()*N
        for _ in range(rng.randint(4, 13)):
            dx, dy = rng.uniform(-4, 5), rng.uniform(-6, 2)
            wrapped(meadow, [(x, y+1), (x+dx, y+dy+1)], rng.randint(44, 107))
            wrapped(meadow, [(x, y), (x+dx, y+dy)], rng.randint(145, 212))
    packed = Image.merge("RGB", images)
    # Six bits per channel are enough for subtle modulation.
    packed.point(lambda x: int(x)//4*4).save(output, optimize=True)


if __name__ == '__main__':
    bake(Path(sys.argv[1]))
