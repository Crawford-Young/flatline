"""Bakes two repeating 128^3 volumes the looks' shaders read, each laid out as 16 x 8 slices. Every
channel repeats in all three directions.

assets/looks/tissue_cells.png
R  distance to the nearest wall between cells, 8 cells across (the capillary net runs along those walls)
G  distance to the nearest cell centre, 8 cells across (pores and granules sit at the centres)
B  soft noise
A  as R, 16 cells across

assets/looks/tissue_slopes.png, so that one read gives a bump map its height and its slope
RGB  how much tissue_cells' R grows from one voxel to the next along x, y and z: -SLOPE_TOP to SLOPE_TOP
A    tissue_cells' R

Run: python3 tools/art/bake_tissue_cells.py   (needs numpy and pillow)
"""
from pathlib import Path

import numpy as np
from PIL import Image

N = 128
OUT = Path(__file__).resolve().parents[2] / "assets/looks"
SLOPE_TOP = 0.16  # wall.gdshader has the same number
rng = np.random.default_rng(7)


def soft_noise(scale: float) -> np.ndarray:
    """Periodic noise with features about `scale` voxels wide, mean 0 and deviation 1."""
    freq = np.fft.fftfreq(N)
    fx, fy, fz = np.meshgrid(freq, freq, freq, indexing="ij")
    keep = np.exp(-((fx**2 + fy**2 + fz**2) * (np.pi * scale) ** 2) / 2)
    noise = np.fft.ifftn(np.fft.fftn(rng.standard_normal((N, N, N))) * keep).real
    return (noise - noise.mean()) / noise.std()


def cells(count: int, warp: float) -> tuple[np.ndarray, np.ndarray]:
    """Nearest and second nearest distance to `count`^3 jittered points, in cells."""
    points = rng.uniform(0.1, 0.9, (count, count, count, 3))
    axis = (np.arange(N) + 0.5) * count / N
    at = np.stack(np.meshgrid(axis, axis, axis, indexing="ij"), -1)
    at += warp * np.stack([soft_noise(N / count) for _ in range(3)], -1)
    base = np.floor(at).astype(int)
    first = np.full((N, N, N), 9.0)
    second = np.full((N, N, N), 9.0)
    for i in range(-1, 2):
        for j in range(-1, 2):
            for k in range(-1, 2):
                cell = base + (i, j, k)
                wrapped = cell % count
                there = points[wrapped[..., 0], wrapped[..., 1], wrapped[..., 2]] + cell
                d = np.linalg.norm(there - at, axis=-1)
                second = np.where(d < first, first, np.minimum(second, d))
                first = np.minimum(first, d)
    return first, second


def to_byte(values: np.ndarray, top: float) -> np.ndarray:
    return np.clip(values / top * 255, 0, 255).astype(np.uint8)


def main() -> None:
    first, second = cells(8, 0.12)
    centre, _ = cells(8, 0.05)
    fine_first, fine_second = cells(16, 0.12)
    volume = np.stack([
        to_byte(second - first, 1.0),
        to_byte(centre, 1.2),
        np.clip(127.5 + 45 * soft_noise(12), 0, 255).astype(np.uint8),
        to_byte(fine_second - fine_first, 1.0)], -1)
    save(volume, "tissue_cells.png")
    walls = np.clip(second - first, 0, 1)
    slopes = [np.roll(walls, -1, axis) - walls for axis in (2, 1, 0)]  # x runs along the last axis
    save(np.stack([*(to_byte(s + SLOPE_TOP, 2 * SLOPE_TOP) for s in slopes), to_byte(walls, 1.0)], -1), "tissue_slopes.png")


def save(volume: np.ndarray, name: str) -> None:
    rows = [np.concatenate([volume[r * 16 + c] for c in range(16)], axis=1) for r in range(8)]
    OUT.mkdir(parents=True, exist_ok=True)
    Image.fromarray(np.concatenate(rows, axis=0), "RGBA").save(OUT / name, optimize=True)


if __name__ == "__main__":
    main()
