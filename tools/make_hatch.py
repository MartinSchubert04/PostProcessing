"""Genera assets/textures/ink/hatch.png (tileable). Requiere numpy y Pillow.

Cada texel guarda un umbral: la oscuridad (0 luz .. 1 negro) desde la que ese punto lleva tinta.
El umbral crece SLOPE por paso al alejarse del eje: más oscuro = línea más gorda, y nunca hay saltos.

RGB = tres direcciones de trazo, en parches como el kakeami (hatch_thresholds_screen)
A   = STRIPS tiras horizontales, una fila de trazos por tira (hatch_thresholds_world)

Las constantes en mayúscula están repetidas en shaders/ink/hatch.gdshaderinc.
"""
from pathlib import Path
import numpy as np
from PIL import Image

SIZE = 1024
PITCH = 16                 # texels por paso (separación entre líneas)
N = SIZE // PITCH          # pasos por lado
STRIPS = 32
SLOPE = 1.7                # umbral que se gana por paso de distancia al eje
RANGE = 1.25               # umbral máximo guardado: pasado de 1 el papel queda limpio aun en lo más oscuro
CORE = 0.08                # medio ancho mínimo del plumín, en pasos: con menos de ~1 px la línea sale punteada
rng = np.random.default_rng(11)

# ángulo (grados), umbral de la primera línea, dispersión, tamaño de parche, desvío de ángulo
LAYERS = ((52.0, 0.17, 0.17, 11.0, 4.0),
          (127.0, 0.43, 0.15, 9.0, 5.0),
          (4.0, 0.67, 0.13, 8.0, 6.0))


def wobble(s, length, amp):
    """Temblor de la mano: pocas ondas lentas, en pasos."""
    out = np.zeros_like(s)
    for k, a in ((0.11, 1.0), (0.27, 0.45), (0.6, 0.2)):
        out += a * np.sin(2 * np.pi * (s * length * k * rng.uniform(0.7, 1.3) + rng.random()))
    return out * amp


def stroke(s, v, length, base):
    """Umbral de un trazo. s = 0..1 a lo largo, v = distancia al eje en pasos."""
    bow = rng.normal(0, 0.012) * length
    tilt = rng.normal(0, 0.10)
    v = v - bow * 4 * s * (1 - s) - tilt * (s - 0.5) - wobble(s, length, 0.035)
    # El plumín apoya rápido y sale afinando; uno de cada cuatro va al revés
    q = 1 - s if rng.random() < 0.25 else s
    attack = min(rng.uniform(0.8, 1.8) / length, 0.3)
    release = min(rng.uniform(3.0, 7.0) / length, 0.65)
    taper = 0.5 * np.clip(1 - q / attack, 0, 1) ** 1.6
    taper += 0.6 * np.clip(1 - (1 - q) / release, 0, 1) ** 1.7
    t = base + taper + wobble(s, length, 0.03) + SLOPE * np.maximum(np.abs(v) - CORE, 0)
    return np.where((s < 0) | (s > 1), 9.0, t)


def draw(field, cx, cy, ang, length, base):
    """Estampa un trazo con envoltura; gana el umbral más bajo."""
    ca, sa = np.cos(ang), np.sin(ang)
    hx = int((abs(ca) * length / 2 + abs(sa) + 0.7) * PITCH) + 1
    hy = int((abs(sa) * length / 2 + abs(ca) + 0.7) * PITCH) + 1
    ix, iy = int(cx * PITCH), int(cy * PITCH)
    y, x = np.mgrid[iy - hy:iy + hy + 1, ix - hx:ix + hx + 1]
    dx, dy = x / PITCH - cx, y / PITCH - cy
    t = stroke((dx * ca + dy * sa) / length + 0.5, -dx * sa + dy * ca, length, base)
    np.minimum.at(field, (y % SIZE, x % SIZE), t)


def patches(angle, size):
    """Voronoi tileable con celdas estiradas a lo largo del trazo. Devuelve semillas y mapa de celdas."""
    n = max(int(round(N / size)), 2)
    gy, gx = np.mgrid[0:n, 0:n]
    seeds = np.stack([gx + 0.5 * (gy % 2), gy], -1).reshape(-1, 2) + rng.uniform(-0.32, 0.32, (n * n, 2))
    seeds = seeds * N / n % N
    res = 256
    c = (np.arange(res) + 0.5) * N / res
    px, py = np.meshgrid(c, c)
    ca, sa = np.cos(angle), np.sin(angle)
    best = np.full((res, res), 1e9)
    label = np.zeros((res, res), int)
    for i, (sx, sy) in enumerate(seeds):
        for ox in (-N, 0, N):
            for oy in (-N, 0, N):
                dx, dy = px - sx - ox, py - sy - oy
                d = ((dx * ca + dy * sa) / 1.7) ** 2 + (-dx * sa + dy * ca) ** 2
                m = d < best
                best[m], label[m] = d[m], i
    return seeds, label


def make_layer(angle_deg, base, spread, size, jitter):
    field = np.full((SIZE, SIZE), 9.0)
    angle = np.radians(angle_deg)
    seeds, label = patches(angle, size)
    res = label.shape[0]
    along = np.arange(-size * 2.2, size * 2.2, 0.2)
    for i, (sx, sy) in enumerate(seeds):
        a = angle + np.radians(np.clip(rng.normal(0, jitter), -2 * jitter, 2 * jitter))
        ca, sa = np.cos(a), np.sin(a)
        for r in range(int(-size * 1.6), int(size * 1.6) + 1):
            off = r + rng.normal(0, 0.11)
            x = sx + along * ca - off * sa
            y = sy + along * sa + off * ca
            inside = label[(y * res / N).astype(int) % res, (x * res / N).astype(int) % res] == i
            if inside.sum() < 5:
                continue
            lo, hi = along[inside][0] - rng.uniform(0.0, 1.5), along[inside][-1] + rng.uniform(0.0, 1.5)
            # Los trazos muy largos se levantan y se retoman, como con la muñeca
            cuts = [lo, hi]
            if hi - lo > 17:
                m = lo + (hi - lo) * rng.uniform(0.35, 0.65)
                cuts = [lo, m, hi]
            # Primero entran filas salteadas y después se completa el medio
            b = base + spread * (0.75 * (r % 2) + rng.uniform(0, 0.45))
            for p, q in zip(cuts, cuts[1:]):
                mid = (p + q) / 2
                draw(field, sx + mid * ca - off * sa, sy + mid * sa + off * ca, a, q - p + 0.8, b)
    return field


def make_strips():
    field = np.full((SIZE, SIZE), 9.0)
    h = SIZE // STRIPS
    v = (np.arange(h) + 0.5) / PITCH - h / PITCH / 2
    for k in range(STRIPS):
        x, start = 0.0, rng.uniform(0, N)
        lengths = rng.uniform(7, 19, 6)
        lengths *= N / lengths.sum()
        for length in lengths:
            full = length + rng.uniform(0.3, 1.6)      # pisa un poco al siguiente
            cols = np.arange(int(full * PITCH) + 1)
            t = stroke((cols / PITCH / full)[None, :], v[:, None] + rng.normal(0, 0.05), full, 0.0 + rng.uniform(0, 0.06))
            ix = (cols + int((start + x) * PITCH)) % SIZE
            np.minimum.at(field, (np.arange(k * h, k * h + h)[:, None], ix[None, :]), t)
            x += length
    return field


if __name__ == "__main__":
    out = np.stack([make_layer(*l) for l in LAYERS] + [make_strips()], -1)
    # A arranca en 1/255 como mínimo para que el importador no toque RGB
    out = np.clip(out / RANGE, 1 / 255, 1)
    dst = Path(__file__).parent.parent / "assets/textures/ink/hatch.png"
    dst.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((out * 255).round().astype(np.uint8), "RGBA").save(dst, optimize=True)
    print(dst, dst.stat().st_size // 1024, "KB")
