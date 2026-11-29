"""Debug preview: one hero composited on cobalt and white, side by side (writes out/preview-<style>.png)."""
import sys
import numpy as np
from PIL import Image
from post import XCASSETS, OUT
s = sys.argv[1]
g = np.asarray(Image.open(XCASSETS / f"{s}-glass.imageset/{s}-glass.png")).astype(float) / 255
a = g[..., 3:4]
bgs = [np.array([0x31, 0x24, 0xF6]) / 255, np.ones(3), np.array([0.05, 0.05, 0.07])]
out = np.concatenate([g[..., :3] * a + b * (1 - a) for b in bgs], axis=1)
Image.fromarray((out * 255).round().astype(np.uint8)).save(OUT / f"preview-{s}.png")
