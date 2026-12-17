"""Genera assets/textures/arcane/brush_strokes.png (tileable). Requiere numpy y Pillow.

RG = vector al centro de la pincelada (0.5 = cero, +-MAX_OFFSET px)
B  = valor al azar de la pincelada
A  = cerdas (relieve dentro del trazo); nunca 0 para que el importador no toque RGB
"""
from pathlib import Path
import numpy as np
from PIL import Image

SIZE = 1024
MAX_OFFSET = 64.0
rng = np.random.default_rng(7)

def smooth_noise(cells):
    """Ruido de valor tileable, 0..1."""
    g = rng.random((cells, cells))
    t = np.arange(SIZE) / SIZE * cells
    i = t.astype(int)
    f = t - i
    f = f * f * (3 - 2 * f)
    j = (i + 1) % cells
    a = g[i][:, i] * (1 - f) + g[i][:, j] * f
    b = g[j][:, i] * (1 - f) + g[j][:, j] * f
    return a * (1 - f[:, None]) + b * f[:, None]

flow = smooth_noise(4) * np.pi * 1.6
out = np.zeros((SIZE, SIZE, 4), np.float32)
out[..., :2] = 0.5
out[..., 2] = 0.5
out[..., 3] = 0.5

# De los trazos grandes a los chicos, como se pinta: primero la mancha, después el detalle
for count, length, width in ((2200, 58, 20), (2600, 42, 13), (1500, 28, 7)):
    for _ in range(count):
        cx, cy = rng.random(2) * SIZE
        ang = flow[int(cy), int(cx)] + rng.normal(0, 0.35)
        l, w = length * rng.uniform(0.7, 1.08), width * rng.uniform(0.7, 1.2)
        r = int(max(l, w)) + 2
        y, x = np.mgrid[-r:r + 1, -r:r + 1].astype(np.float32)
        u = (x * np.cos(ang) + y * np.sin(ang)) / l
        v = (-x * np.sin(ang) + y * np.cos(ang)) / w
        # cerdas: líneas a lo largo del trazo que además desflecan la punta
        lanes = rng.random(14)
        lane = np.interp((v + 1) * 6.5, np.arange(14), lanes)
        mask = (np.abs(v) < 1 - 0.25 * np.abs(u) ** 3) & (np.abs(u) < 0.72 + 0.28 * lane)
        px = (int(cx) + x[mask].astype(int)) % SIZE
        py = (int(cy) + y[mask].astype(int)) % SIZE
        out[py, px, 0] = 0.5 - x[mask] / (2 * MAX_OFFSET)
        out[py, px, 1] = 0.5 - y[mask] / (2 * MAX_OFFSET)
        out[py, px, 2] = rng.random()
        out[py, px, 3] = 0.15 + 0.85 * (0.65 * lane[mask] + 0.35 * (1 - np.abs(v[mask])))

dst = Path(__file__).parent.parent / "assets/textures/arcane/brush_strokes.png"
Image.fromarray((np.clip(out, 0, 1) * 255).round().astype(np.uint8), "RGBA").save(dst, optimize=True)
print(dst, dst.stat().st_size // 1024, "KB")
