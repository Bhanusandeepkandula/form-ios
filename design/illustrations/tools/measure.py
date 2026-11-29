import sys, glob, os
import numpy as np
from PIL import Image
ink = np.array([11, 10, 31]) / 255
white = np.array([1, 1, 1.0])
def lum(a):
    a = np.where(a <= 0.03928, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)
    return a[..., 0] * .2126 + a[..., 1] * .7152 + a[..., 2] * .0722
def L1(c):
    return float(lum(np.array(c)[None, :])[0])
for f in sorted(glob.glob(os.path.join(sys.argv[1], '*.png'))):
    name = os.path.basename(f)[:-4]
    canvas = name.split('-')[-1]
    px = np.asarray(Image.open(f).convert('RGB')).astype(float) / 255
    L = lum(px)
    if canvas in ('ember', 'jade', 'daylight'):
        c = (L + .05) / (L1(ink) + .05)
    else:
        c = (L1(white) + .05) / (L + .05)
    print(f"{name:28s} min {c.min():.2f}  p5 {np.percentile(c, 5):.2f}")
