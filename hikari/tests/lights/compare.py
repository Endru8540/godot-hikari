import sys
from PIL import Image
import numpy as np
a = np.asarray(Image.open(sys.argv[1]).convert("RGB")).astype(np.int32)
b = np.asarray(Image.open(sys.argv[2]).convert("RGB")).astype(np.int32)
d = np.abs(a - b)
print(f"max={d.max()} mean={d.mean():.4f} pixels>2={(d.max(axis=2) > 2).sum()} of {d.shape[0]*d.shape[1]}")
