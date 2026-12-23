"""Builds the player character, the Leukocyte Knight, from nothing and writes it as a rigged .glb.

Run it with Blender's Python module (built with bpy 5.3.1; numpy comes with it):

    python -I tools/art/build_leukocyte_knight.py [--out assets/player/leukocyte_knight.glb]

Then `just import`: Godot unpacks the textures beside the .glb.

How it works, top to bottom:
  1. Forms    smooth body volumes as signed distance functions, blended like clay.
  2. Plates   an outline drawn on a form becomes an armour plate: laid on the form, thick, bevelled.
  3. Paint    seams, glow lines and wear go into one shared texture (colour, normal, emission).
  4. Parts    the character, region by region. Outlines are read off the approved drawing sheet.
  5. Rig      bones, weights, and the looping clips.

Space: metres, Blender axes. +X is the character's right, +Y is ahead, +Z is up, and the origin is
the middle of the body (soles at -0.9). The glTF export turns that into Godot's -Z ahead, +Y up.
Everything is computed, and random numbers are seeded, so the same script gives the same model.
"""

import copy
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "player", "leukocyte_knight.glb")
RNG = np.random.default_rng(3)

# --- Fixed by the game -------------------------------------------------------------------------
SHOULDER = np.array([0.31, 0.0, 0.40])  # right shoulder joint; WeaponArm in scenes/player.tscn
MUZZLE = np.array([0.31, 0.95, 0.40])  # straight ahead of that joint; WeaponArm/Muzzle
FPS = 30

# --- Look --------------------------------------------------------------------------------------
METAL, ARMOUR, SUIT, GLOW, FIN = range(5)  # metal first: Godot ignores the first one's vertex shading
MATERIALS = [
    # name, base colour (sRGB), metallic, roughness, alpha, emission strength (its colour is painted)
    ("blaster_metal", (0.36, 0.41, 0.48), 0.6, 0.38, 1.0, 0.0),
    ("ivory_armour", (0.92, 0.915, 0.86), 0.0, 0.42, 1.0, 1.6),
    ("undersuit", (0.20, 0.285, 0.375), 0.0, 0.55, 1.0, 1.6),
    ("teal_glow", (0.08, 0.42, 0.40), 0.0, 0.30, 1.0, 1.4),
    ("teal_fin", (0.20, 0.72, 0.67), 0.0, 0.30, 0.82, 0.6),
]
# A little light of their own, painted cool: under the lung's red light ivory turns to flesh and the suit to black.
OWN_LIGHT = {ARMOUR: (0.28, 0.34, 0.31), SUIT: (0.03, 0.095, 0.14)}
ATLAS = 2048  # px, square


# =================================================================================================
# 1. Forms: signed distance functions over (N, 3) arrays
# =================================================================================================
def rotation(rx=0.0, ry=0.0, rz=0.0):
    """Degrees about X, then Y, then Z."""
    ax, ay, az = np.radians([rx, ry, rz])
    cx, sx, cy, sy, cz, sz = np.cos(ax), np.sin(ax), np.cos(ay), np.sin(ay), np.cos(az), np.sin(az)
    x = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    y = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    z = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return z @ y @ x


def egg(centre, radii, rx=0.0, ry=0.0, rz=0.0):
    """An ellipsoid."""
    c, r, m = np.array(centre, float), np.array(radii, float), rotation(rx, ry, rz)

    def f(p):
        q = (p - c) @ m
        k0 = np.linalg.norm(q / r, axis=1)
        k1 = np.linalg.norm(q / (r * r), axis=1) + 1e-9
        return k0 * (k0 - 1.0) / k1

    return f


def limb(a, b, ra, rb):
    """A capsule whose radius runs from ra to rb."""
    a, b = np.array(a, float), np.array(b, float)
    ab = b - a

    def f(p):
        t = np.clip((p - a) @ ab / (ab @ ab), 0.0, 1.0)
        return np.linalg.norm(p - a - t[:, None] * ab, axis=1) - (ra + (rb - ra) * t)

    return f


def slab(centre, half, r, rx=0.0, ry=0.0, rz=0.0):
    """A box with rounded edges of radius r; half includes the rounding."""
    c, h, m = np.array(centre, float), np.array(half, float) - r, rotation(rx, ry, rz)

    def f(p):
        q = np.abs((p - c) @ m) - h
        return np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(axis=1), 0) - r

    return f


def blend(k, *forms):
    """Smooth union; k is the size of the fillet."""

    def f(p):
        d = forms[0](p)
        for g in forms[1:]:
            e = g(p)
            h = np.maximum(k - np.abs(d - e), 0.0) / k
            d = np.minimum(d, e) - h * h * k * 0.25
        return d

    return f


def both(form):
    """The form and its mirror image."""

    def f(p):
        q = p.copy()
        q[:, 0] = np.abs(q[:, 0])
        return form(q)

    return f


def grow(form, by):
    return lambda p: form(p) - by


def gradient(form, p, e=0.0012):
    g = np.empty_like(p)
    for i in range(3):
        d = np.zeros(3)
        d[i] = e
        g[:, i] = form(p + d) - form(p - d)
    return g / (np.linalg.norm(g, axis=1, keepdims=True) + 1e-12)


def cast(form, origin, direction, far):
    """Walks rays onto the form. A ray that misses ends on the nearest spot of the silhouette."""
    t = np.zeros(len(origin))
    best, best_t = np.full(len(origin), 1e9), np.zeros(len(origin))
    for _ in range(90):
        d = form(origin + direction * t[:, None])
        closer = np.abs(d) < best
        best[closer], best_t[closer] = np.abs(d[closer]), t[closer]
        t = np.clip(t + d * 0.8, 0.0, far)
    p = origin + direction * best_t[:, None]
    for _ in range(4):
        p = p - gradient(form, p) * form(p)[:, None]
    return p


# =================================================================================================
# Drawing on forms: domains map flat (u, v) metres to rays that hit the form
# =================================================================================================
class Flat:
    """Projects straight along `into`; u runs along `right`, v along `up`."""

    def __init__(self, right, up, into, at=(0, 0, 0)):
        self.u, self.v, self.d, self.at = (np.array(a, float) for a in (right, up, into, at))

    def rays(self, uv):
        o = self.at + uv[:, :1] * self.u + uv[:, 1:2] * self.v - self.d * 0.6
        return o, np.repeat(self.d[None], len(uv), 0), 1.2

    def uv(self, p):
        q = p - self.at
        return np.stack([q @ self.u, q @ self.v], 1)


class Round:
    """Wraps around an axis: u is the angle times `r`, v the way along the axis.
    0 degrees points along `zero`, 90 along `quarter`."""

    def __init__(self, at, axis, zero, quarter, r):
        self.at, self.w = np.array(at, float), np.array(axis, float) / np.linalg.norm(axis)
        z = np.array(zero, float)
        z -= self.w * (z @ self.w)
        self.e1 = z / np.linalg.norm(z)
        q = np.array(quarter, float)
        q -= self.w * (q @ self.w) + self.e1 * (q @ self.e1)
        self.e2, self.r, self.zero = q / np.linalg.norm(q), r, 0.0

    def rays(self, uv):
        a = uv[:, :1] / self.r
        out = np.cos(a) * self.e1 + np.sin(a) * self.e2
        return self.at + uv[:, 1:2] * self.w + out * 0.4, -out, 0.4

    def uv(self, p):
        q = p - self.at
        return np.stack([np.arctan2(q @ self.e2, q @ self.e1) * self.r, q @ self.w], 1)

    def degrees(self, deg):
        return math.radians((deg - self.zero + 180) % 360 - 180) * self.r

    def turn(self, middle):
        """The same domain cut open opposite `middle` (degrees), so a plate there stays in one piece."""
        a = math.radians(middle)
        d = Round(self.at, self.w, self.e1, self.e2, self.r)
        d.zero = middle
        d.e1, d.e2 = math.cos(a) * self.e1 + math.sin(a) * self.e2, -math.sin(a) * self.e1 + math.cos(a) * self.e2
        return d


class Dome:
    """Rays out of a centre: a flat disc laid over a dome, `pole` in the middle, v toward `up`."""

    def __init__(self, at, pole, up, r):
        self.at, self.n = np.array(at, float), np.array(pole, float) / np.linalg.norm(pole)
        v = np.array(up, float)
        v -= self.n * (v @ self.n)
        self.v = v / np.linalg.norm(v)
        self.u, self.r = np.cross(self.v, self.n), r

    def rays(self, uv):
        q = np.linalg.norm(uv, axis=1, keepdims=True) + 1e-9
        a = q / self.r
        out = np.cos(a) * self.n + np.sin(a) * (uv[:, :1] * self.u + uv[:, 1:2] * self.v) / q
        return self.at + out * 0.4, -out, 0.4

    def uv(self, p):
        q = p - self.at
        q = q / np.linalg.norm(q, axis=1, keepdims=True)
        a = np.arccos(np.clip(q @ self.n, -1, 1))[:, None]
        s = np.stack([q @ self.u, q @ self.v], 1)
        return s / (np.linalg.norm(s, axis=1, keepdims=True) + 1e-9) * a * self.r


# Points read off the sheet, in quarter pixels of each view (y runs down, 1237.6 to the metre).
# The game sets the shoulders wider than the sheet does, so the chest widens to meet them.
UNIT = 1237.6


def widen(y):
    return float(np.interp(y, [330, 470, 740, 900], [1.0, 1.20, 1.18, 1.0]))


class Pick:
    """A point on the sheet; it becomes the point of the form that is drawn there."""

    def __init__(self, view, x, y, smooth):
        z = 0.9 - (y - 20) / UNIT
        self.smooth = smooth
        if view == "back":
            self.o, self.d = (widen(y) * (x - 543) / UNIT, -1, z), (0, 1, 0)
        elif view == "front":
            self.o, self.d = (widen(y) * abs(x - 636) / UNIT, 1, z), (0, -1, 0)
        else:
            self.o, self.d = (1, (x - 338) / UNIT, z), (-1, 0, 0)

    def mirrored(self):
        m = copy.copy(self)
        m.o, m.d = (-self.o[0], *self.o[1:]), (-self.d[0], *self.d[1:])
        return m

    def on(self, form):
        return cast(form, np.array([self.o], float), np.array([self.d], float), 2.0)


def bk(x, y, smooth=0):
    return Pick("back", x, y, smooth)


def fr(x, y, smooth=0):
    """Front view; the side does not matter, the point lands on the character's right half."""
    return Pick("front", x, y, smooth)


def sd(x, y, smooth=0):
    return Pick("side", x, y, smooth)


def to_uv(points, dom, form):
    """Outline points to (u, v, smooth). A plain tuple is (degrees, v) on Round, (u, v) elsewhere;
    an array is (u, v) already."""
    out = []
    for p in points:
        if isinstance(p, Pick) and form is None:  # a side-view point drawn straight onto a fin's plane
            out.append((p.o[1] - dom.at[1], p.o[2] - dom.at[2], p.smooth))
        elif isinstance(p, Pick):
            u, v = dom.uv(p.on(form))[0]
            out.append((u, v, p.smooth))
        else:
            u = dom.degrees(p[0]) if isinstance(dom, Round) and isinstance(p, tuple) else p[0]
            out.append((u, p[1], p[2] if len(p) > 2 else 0))
    return out


def curve(points, closed, step=0.004):
    """A fine polyline: straight between corners, a Catmull-Rom spline through smooth points."""
    n, out = len(points), []
    xy = np.array([p[:2] for p in points], float)
    smooth = [bool(p[2]) if len(p) > 2 else False for p in points]
    for i in range(n if closed else n - 1):
        j = (i + 1) % n
        a, b = xy[i], xy[j]
        length = np.linalg.norm(b - a)
        k = max(1, int(math.ceil(length / step))) if smooth[i] or smooth[j] else 1
        before = xy[i - 1] if smooth[i] and (closed or i > 0) else 2 * a - b
        after = xy[(j + 1) % n] if smooth[j] and (closed or j < n - 1) else 2 * b - a
        t = np.arange(k)[:, None] / k
        out.append(0.5 * (2 * a + (b - before) * t + (2 * before - 5 * a + 4 * b - after) * t**2
                          + (3 * a - before - 3 * b + after) * t**3))
    pts = np.concatenate(out)
    return pts if closed else np.vstack([pts, xy[-1]])


def round_corners(p, r):
    """Cuts each corner of a closed polyline and puts a small arc in its place."""
    out, n = [], len(p)
    for i in range(n):
        a, b, c = p[i - 1], p[i], p[(i + 1) % n]
        la, lc = np.linalg.norm(a - b), np.linalg.norm(c - b)
        if la < 1e-6 or lc < 1e-6:
            continue
        da, dc = (a - b) / la, (c - b) / lc
        bend = math.acos(max(-1.0, min(1.0, float(-(da @ dc)))))
        if bend < 0.25:
            out.append(b)
            continue
        cut = min(r, la * 0.45, lc * 0.45)
        s, e = b + da * cut, b + dc * cut
        steps = 2 if bend < 0.9 else 3
        for t in np.linspace(0, 1, steps + 1):
            out.append((1 - t) ** 2 * s + 2 * t * (1 - t) * b + t * t * e)
    return np.array(out)


def thin_out(p, tolerance, longest):
    """Drops points of a closed polyline that a straight edge covers, then splits long edges."""
    keep = list(range(len(p)))
    changed = True
    while changed and len(keep) > 4:
        changed, i = False, 0
        while i < len(keep) and len(keep) > 4:
            a, c = p[keep[i - 1]], p[keep[(i + 1) % len(keep)]]
            lo, hi = keep[i - 1], keep[(i + 1) % len(keep)]
            span = [k % len(p) for k in range(lo + 1, hi if hi > lo else hi + len(p))]
            if np.linalg.norm(c - a) < longest and to_polyline(p[span], np.array([a, c]), False).max() < tolerance:
                keep.pop(i)
                changed = True
            i += 1
    q, out = p[keep], []
    for i in range(len(q)):
        a, b = q[i], q[(i + 1) % len(q)]
        k = max(1, int(math.ceil(np.linalg.norm(b - a) / longest)))
        out += [a + (b - a) * t / k for t in range(k)]
    return np.array(out)


def to_polyline(p, line, closed):
    """Distance from each point to a polyline."""
    a = line
    b = np.roll(line, -1, 0) if closed else line[1:]
    if not closed:
        a = line[:-1]
    best = np.full(len(p), 1e9)
    for s, e in zip(a, b):
        d = e - s
        t = np.clip((p - s) @ d / (d @ d + 1e-12), 0, 1)
        best = np.minimum(best, np.hypot(*(p - s - t[:, None] * d).T))
    return best


def inside(p, poly):
    x, y, hit = p[:, 0], p[:, 1], np.zeros(len(p), bool)
    for (x0, y0), (x1, y1) in zip(poly, np.roll(poly, -1, 0)):
        cross = (y0 > y) != (y1 > y)
        if cross.any():
            hit[cross] ^= x[cross] < (x1 - x0) * (y[cross] - y0) / (y1 - y0) + x0
    return hit


def area(poly):
    x, y = poly.T
    return 0.5 * float(np.sum(x * np.roll(y, -1) - y * np.roll(x, -1)))


# =================================================================================================
# 2. Geometry: everything below adds pieces to one Mesh
# =================================================================================================
class Patch:
    """A rectangle of the shared texture, in the flat metres its piece was drawn in."""

    def __init__(self, lo, hi, paint, material, density=1.0):
        self.lo, self.hi, self.paint, self.density = np.array(lo), np.array(hi), paint, density
        self.material = material
        self.at = None  # px corner in the atlas, set by pack()


class Model:
    def __init__(self):
        self.verts, self.faces, self.uvs, self.face_material, self.weights = [], [], [], [], []
        self.patches, self.count = [], 0

    def add(self, verts, faces, material, weights, uv=None, patch=None, mirrored=False):
        """weights: a bone name, a list of {bone: weight} per vertex, or a function from points to one.
        uv is in the patch's metres."""
        verts = np.asarray(verts, float)
        if callable(weights):
            weights = weights(verts)
        if mirrored:
            verts = verts * [-1, 1, 1]
            faces = [f[::-1] for f in faces]
        if isinstance(weights, str):
            weights = [{weights: 1.0}] * len(verts)
        if mirrored:
            weights = [{other_side(b): w for b, w in ws.items()} for ws in weights]
        self.verts.append(verts)
        self.faces += [tuple(i + self.count for i in f) for f in faces]
        self.face_material += [material] * len(faces)
        self.uvs.append((patch, material, np.zeros((len(verts), 2)) if uv is None else np.asarray(uv, float)))
        self.weights += weights
        self.count += len(verts)


def other_side(bone):
    return bone[:-2] + {".R": ".L", ".L": ".R"}.get(bone[-2:], bone[-2:])


MODEL = Model()


def place(points, frame):
    return points if frame is None else points @ frame[:3, :3].T + frame[:3, 3]


def put(verts, faces, material, bone, uv=None, patch=None, frames=(None,), mirror=False):
    """Adds a piece on the right side, and with mirror a copy on the left. `frames` moves the piece
    from the space it was modelled in: (right side, left side as seen in the mirror).
    mirror="only" leaves the right one out."""
    if mirror != "only":
        MODEL.add(place(verts, frames[0]), faces, material, bone, uv, patch)
    if mirror:
        MODEL.add(place(verts, frames[-1]), faces, material, bone, uv, patch, mirrored=True)


# Edge profiles: (distance in from the edge, height), as parts of (bevel, thickness)
ROUNDED = [(0.0, 0.45), (0.3, 0.80), (1.0, 1.0)]
CRISP = [(0.0, 0.45), (1.0, 1.0)]
CHAMFER = [(0.0, 0.25), (0.12, 0.42), (1.0, 1.0)]
SOFT = [(0.0, 0.0), (0.35, 0.62), (1.0, 1.0)]


def plate(form, dom, outline, bone, material=ARMOUR, thick=0.012, bevel=0.007, crown=0.0, crown_width=0.05,
          lift=0.0, skirt=0.012, corner=0.008, grid=0.034, profile=None, holes=(), seams=(), glows=(),
          hexes=False, paint="armour", lining=False, frames=(None,), mirror=False, middle=False, density=1.0,
          longest=0.032):
    """Lays an armour plate on a form.

    outline: corners (or smooth points) on the domain. holes: windows cut through, with their own bevel.
    crown: extra height toward the middle.
    seams, glows: lines painted on it, each a list of points, or a tuple (points, width).
    lining: also build the inside, for plates that stand clear of the body.
    middle: the plate crosses the middle of the body, so its lines are painted on both halves."""
    profile = profile or (ROUNDED if bevel > 0.007 else CRISP)
    rings_in = [outline, *holes]
    fine = []
    for i, ring in enumerate(rings_in):
        p = round_corners(curve(to_uv(ring, dom, form), True), corner)
        p = p[::-1] if (area(p) < 0) == (i == 0) else p  # outline turns left, holes turn right
        fine.append(p)
    rings = [thin_out(p, 0.0010, longest) for p in fine]

    def edge_distance(q):
        return np.min([to_polyline(q, r, True) for r in rings], axis=0)

    def is_in(q):
        ok = inside(q, rings[0])
        for r in rings[1:]:
            ok &= ~inside(q, r)
        return ok

    points, edges, dist = [], [], []

    def add_ring(q, ok, d):
        base, idx = len(points), np.full(len(q), -1)
        idx[ok] = base + np.arange(ok.sum())
        points.extend(q[ok])
        dist.extend([d] * int(ok.sum()))
        edges.extend((int(idx[i]), int(idx[(i + 1) % len(q)])) for i in range(len(q))
                     if idx[i] >= 0 and idx[(i + 1) % len(q)] >= 0)

    boundary = []  # (first index, count) of each ring's outer edge
    for r in rings:
        boundary.append((len(points), len(r)))
        add_ring(r, np.ones(len(r), bool), 0.0)
    for part, _ in profile[1:]:
        for r in rings:
            d = part * bevel
            before, after = r - np.roll(r, 1, 0), np.roll(r, -1, 0) - r
            before /= np.linalg.norm(before, axis=1, keepdims=True)
            after /= np.linalg.norm(after, axis=1, keepdims=True)
            normal = np.stack([-(before + after)[:, 1], (before + after)[:, 0]], 1)
            normal /= np.linalg.norm(normal, axis=1, keepdims=True) + 1e-9
            across = np.maximum(np.sum(normal * np.stack([-after[:, 1], after[:, 0]], 1), 1), 0.6)
            q = r + normal * (d / across)[:, None]
            gap = np.linalg.norm(np.roll(q, -1, 0) - q, axis=1)
            ok = is_in(q) & (edge_distance(q) > d * 0.93) & ((gap > d * 0.12) | (np.arange(len(q)) % 2 == 0))
            add_ring(q, ok, d)
    lo, hi = rings[0].min(0), rings[0].max(0)
    rows = np.arange(lo[1] + grid * 0.5, hi[1], grid * 0.866)
    inner = [(x + (i % 2) * grid * 0.5, y) for i, y in enumerate(rows) for x in np.arange(lo[0], hi[0], grid)]
    if inner:
        inner = np.array(inner)
        inner = inner[is_in(inner)]
        d = edge_distance(inner)
        ok = d > bevel + grid * 0.4
        points.extend(inner[ok])
        dist.extend(d[ok])

    vs, _, fs, *_ = delaunay_2d_cdt([Vector(p) for p in points], edges, [], 0, 1e-7)
    uv = np.array([v[:] for v in vs])
    if len(vs) != len(points):  # touching points were merged; fall back to measuring
        dist = edge_distance(uv)
    dist = np.asarray(dist, float)
    tris = np.array([f[:] for f in fs if len(f) == 3])
    tris = tris[is_in(uv[tris].mean(1))]

    origin, direction, far = dom.rays(uv)
    surface = cast(form, origin, direction, far)
    normal = gradient(form, surface)
    height = np.interp(dist, [a * bevel for a, _ in profile], [b * thick for _, b in profile]) + lift
    height += crown * (1 - (1 - np.clip(dist / crown_width, 0, 1)) ** 2)
    top = surface + normal * height[:, None]
    e1, e2 = top[tris[:, 1]] - top[tris[:, 0]], top[tris[:, 2]] - top[tris[:, 0]]
    if np.sum(np.cross(e1, e2) * normal[tris[:, 0]]) < 0:
        tris = tris[:, ::-1]
        flipped = True
    else:
        flipped = False

    verts, faces, tex = [top], [tuple(t) for t in tris], [uv]
    count = len(top)
    for start, n in boundary:  # walls, from the edge down into the body
        low = surface[start:start + n] - normal[start:start + n] * skirt
        verts += [top[start:start + n], low]
        tex += [uv[start:start + n]] * 2
        for i in range(n):
            a, b = count + i, count + (i + 1) % n
            quad = (a, a + n, b + n, b)
            faces.append(quad[::-1] if flipped else quad)
        count += 2 * n
    if lining:
        verts.append(surface - normal * skirt)
        tex.append(uv)
        faces += [tuple(int(i) + count for i in t[::-1]) for t in tris]
        count += len(uv)
    verts = np.concatenate(verts)

    def lines(items, width):
        items = [item if isinstance(item, tuple) else (item, width) for item in items]
        items += [([p.mirrored() for p in pts], w) for pts, w in items] if middle else []
        return [(curve(to_uv(pts, dom, form), False), w) for pts, w in items]

    look = dict(kind=paint, rings=fine, seams=lines(seams, 0.0022), glows=lines(glows, 0.006), hexes=hexes)
    margin = 0.004
    patch = Patch(lo - margin, hi + margin, look, material, density)
    MODEL.patches.append(patch)
    put(verts, faces, material, bone, np.concatenate(tex), patch, frames, mirror)


def strip(form, dom, line, width, bone, material=GLOW, thick=0.003, **kw):
    """A band along a line drawn on the form. width: one number, or one per point of the line."""
    c = curve(to_uv(line, dom, form), False, 0.006)
    along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=1))])
    w = np.full(len(c), width) if np.isscalar(width) else np.interp(
        along / along[-1], np.linspace(0, 1, len(width)), width)
    t = np.gradient(c, axis=0)
    n = np.stack([-t[:, 1], t[:, 0]], 1)
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    ring = np.vstack([c + n * w[:, None] / 2, (c - n * w[:, None] / 2)[::-1]])
    kw = dict(dict(bevel=min(0.003, float(np.min(w)) * 0.4 + 0.0005), corner=0.002, skirt=0.006, grid=0.05,
                   paint="glow" if material == GLOW else "armour", density=0.5), **kw)
    plate(form, dom, list(ring), bone, material, thick, **kw)


def tube(path, radii, bone, material, sides=8, up=(0, 0, 1), caps=True, frames=(None,), mirror=False):
    """A tube through points. radii: one per point, a number or (across, along `up`)."""
    path = np.array(path, float)
    r = np.array([x if np.ndim(x) else (x, x) for x in radii], float)
    t = np.gradient(path, axis=0)
    t /= np.linalg.norm(t, axis=1, keepdims=True)
    up = np.array(up, float)
    a = np.linspace(0, 2 * np.pi, sides, endpoint=False) + np.pi / sides
    verts, faces = [], []
    for p, d, (rx, ry) in zip(path, t, r):
        v = up - d * (up @ d)
        v /= np.linalg.norm(v)
        u = np.cross(d, v)
        verts += [p + u * rx * math.cos(x) + v * ry * math.sin(x) for x in a]
    n = len(path)
    for i in range(n - 1):
        for k in range(sides):
            q = (k + 1) % sides
            faces.append((i * sides + k, i * sides + q, (i + 1) * sides + q, (i + 1) * sides + k))
    if caps:
        faces.append(tuple(range(sides))[::-1])
        faces.append(tuple((n - 1) * sides + k for k in range(sides)))
    put(np.array(verts), faces, material, bone, frames=frames, mirror=mirror)


def lathe(at, axis, profile, bone, material, sides=20, frames=(None,), mirror=False):
    """Turns a profile of (way along the axis, radius) around it. Sharp steps: repeat a point."""
    at, w = np.array(at, float), np.array(axis, float) / np.linalg.norm(axis)
    u = np.cross(w, (0, 0, 1) if abs(w[2]) < 0.9 else (0, 1, 0))
    u /= np.linalg.norm(u)
    v = np.cross(w, u)
    a = np.linspace(0, 2 * np.pi, sides, endpoint=False)
    ring = np.outer(np.cos(a), u) + np.outer(np.sin(a), v)
    verts = np.concatenate([at + w * s + ring * r for s, r in profile])
    faces = []
    for i in range(len(profile) - 1):
        if profile[i] == profile[i + 1]:
            continue
        for k in range(sides):
            q = (k + 1) % sides
            faces.append((i * sides + k, i * sides + q, (i + 1) * sides + q, (i + 1) * sides + k))
    end = (len(profile) - 1) * sides
    if profile[0][1] > 1e-4:
        faces.append(tuple(range(sides))[::-1])
    if profile[-1][1] > 1e-4:
        faces.append(tuple(end + k for k in range(sides)))
    put(verts, faces, material, bone, frames=frames, mirror=mirror)


def fin(plane, outline, thick, bone, ribs=(), edge=0.030, mirror=False, frames=(None,), grid=0.02, paint="fin",
        material=FIN, corner=0.002):
    """A blade in a plane (a Flat domain), thickest away from its free edges and sharp along them."""
    ring = round_corners(curve(to_uv(outline, plane, None), True), corner)
    ring = ring if area(ring) > 0 else ring[::-1]
    fine, ring = ring, thin_out(ring, 0.0007, 0.02)
    lo, hi = ring.min(0), ring.max(0)
    rows = np.arange(lo[1] + grid * 0.4, hi[1], grid * 0.866)
    inner = np.array([(x + (i % 2) * grid * 0.5, y) for i, y in enumerate(rows) for x in np.arange(lo[0], hi[0], grid)])
    inner = inner[inside(inner, ring)]
    inner = inner[to_polyline(inner, ring, True) > grid * 0.3]
    points = np.vstack([ring, inner])
    n = len(ring)
    vs, _, fs, *_ = delaunay_2d_cdt([Vector(p) for p in points], [(i, (i + 1) % n) for i in range(n)], [], 0, 1e-7)
    uv = np.array([v[:] for v in vs])
    tris = np.array([f[:] for f in fs if len(f) == 3])
    tris = tris[inside(uv[tris].mean(1), ring)]
    half = thick * 0.5 * np.clip(to_polyline(uv, ring, True) / edge, 0, 1) ** 0.75 + 0.0006
    mid = plane.at + uv[:, :1] * plane.u + uv[:, 1:2] * plane.v
    side = -plane.d * half[:, None]
    verts = np.vstack([mid + side, mid - side])
    k = len(mid)
    left = np.cross(plane.u, plane.v) @ -plane.d > 0
    front = tris if left else tris[:, ::-1]
    faces = [tuple(t) for t in front] + [tuple(int(i) + k for i in t[::-1]) for t in front]
    for i in range(n):
        q = (i, i + k, (i + 1) % n + k, (i + 1) % n)
        faces.append(q if left else q[::-1])
    look = dict(kind=paint, rings=[fine], seams=[], hexes=False,
                glows=[(curve(to_uv(r, plane, None), False), 0.0035) for r in ribs])
    patch = Patch(lo - 0.004, hi + 0.004, look, material, 0.7)
    MODEL.patches.append(patch)
    put(verts, faces, material, bone, np.vstack([uv, uv]), patch, frames, mirror)


def skin(form, lo, hi, cell, weigh, material=SUIT, mirror=False, frames=(None,)):
    """Turns a form into an even mesh (naive surface nets). weigh(points) gives the bone weights."""
    lo, hi = np.array(lo, float), np.array(hi, float)
    size = np.ceil((hi - lo) / cell).astype(int) + 1
    axes = [lo[i] + cell * np.arange(size[i]) for i in range(3)]
    pts = np.stack(np.meshgrid(*axes, indexing="ij"), -1).reshape(-1, 3)
    val = np.concatenate([form(c) for c in np.array_split(pts, 40)]).reshape(size)
    neg = val < 0
    corners = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    cut = lambda g, c: g[c[0]:size[0] - 1 + c[0], c[1]:size[1] - 1 + c[1], c[2]:size[2] - 1 + c[2]]
    total = sum(cut(neg, c).astype(int) for c in corners)
    live = (total > 0) & (total < 8)
    index = np.full(live.shape, -1)
    index[live] = np.arange(live.sum())
    acc, num = np.zeros(live.shape + (3,)), np.zeros(live.shape)
    for a in corners:
        for ax in range(3):
            if a[ax]:
                continue
            b = tuple(1 if i == ax else a[i] for i in range(3))
            va, vb = cut(val, a), cut(val, b)
            hit = (va < 0) != (vb < 0)
            t = np.where(hit, va / np.where(hit, va - vb, 1), 0)
            for i in range(3):
                acc[..., i] += hit * (a[i] + (t if i == ax else 0))
            num += hit
    cells = np.argwhere(live)
    verts = lo + (cells + acc[live] / num[live][:, None]) * cell
    for _ in range(3):
        verts -= gradient(form, verts) * form(verts)[:, None]
    faces = []
    for ax in range(3):
        b, c = (ax + 1) % 3, (ax + 2) % 3
        first = neg.take(range(size[ax] - 1), ax)
        second = neg.take(range(1, size[ax]), ax)
        for g in np.argwhere(first != second):
            if g[b] == 0 or g[c] == 0 or g[b] >= size[b] - 1 or g[c] >= size[c] - 1:
                continue
            quad = []
            for db, dc in ((-1, -1), (0, -1), (0, 0), (-1, 0)):
                h = g.copy()
                h[b] += db
                h[c] += dc
                quad.append(int(index[tuple(h)]))
            faces.append(tuple(quad) if first[tuple(g)] else tuple(quad[::-1]))
    put(verts, faces, material, weigh(verts), frames=frames, mirror=mirror)


# =================================================================================================
# 3. Paint: one texture atlas; each piece paints its own rectangle
# =================================================================================================
LATTICE = RNG.random((64, 64))


def noise(q, size, octaves=2):
    """Smooth value noise in 0..1 over points q; size is the width of its largest blobs."""
    total, weight = np.zeros(len(q)), 0.0
    for o in range(octaves):
        g = q * 2**o / size + 7.3 * (o + 1) + 0.35 * np.sin(q[:, ::-1] * 4.1 * 2**o / size)
        i = np.floor(g).astype(int)
        f = g - i
        f = f * f * f * (f * (f * 6 - 15) + 10)
        at = lambda dx, dy: LATTICE[(i[:, 0] + dx) % 64, (i[:, 1] + dy) % 64]
        v = (at(0, 0) * (1 - f[:, 0]) + at(1, 0) * f[:, 0]) * (1 - f[:, 1]) + (at(0, 1) * (1 - f[:, 0]) + at(1, 1) * f[:, 0]) * f[:, 1]
        total += v * 0.5**o
        weight += 0.5**o
    return total / weight


def soft(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def pack(patches):
    """Finds the largest scale at which every rectangle fits, in rows, tallest first."""
    order = sorted(patches, key=lambda p: -(p.hi[1] - p.lo[1]) * p.density)

    def fits(scale):
        x = y = row = 0
        for p in order:
            w, h = (np.ceil((p.hi - p.lo) * scale * p.density) + 4).astype(int)
            if x + w > ATLAS:
                x, y, row = 0, y + row, 0
            if w > ATLAS or y + h > ATLAS - 40:  # the top strip stays blank, for unpainted pieces
                return False
            p.at, p.size, p.scale = (x + 2, y + 2), (w - 4, h - 4), scale * p.density
            x, row = x + w, max(row, h)
        return True

    lo, hi = 100.0, 4000.0
    for _ in range(24):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if fits(mid) else (lo, mid)
    fits(lo)
    return lo


def paint_atlas(patches):
    colour = np.ones((ATLAS, ATLAS, 3))
    emission = np.zeros((ATLAS, ATLAS, 3))
    height = np.zeros((ATLAS, ATLAS))
    normal = np.zeros((ATLAS, ATLAS, 3))
    normal[..., 2] = 1
    for m, look in enumerate(MATERIALS):  # plain swatches for pieces without a painting of their own
        swatch = (slice(ATLAS - 32, ATLAS), slice(m * 32, m * 32 + 32))
        colour[swatch] = look[1]
        emission[swatch] = OWN_LIGHT[m] if m in OWN_LIGHT else glow_colour(np.full((32, 32), {GLOW: 0.9, FIN: 0.5}.get(m, 0.0)))
    for p in patches:
        (x0, y0), (w, h) = p.at, p.size
        x0, y0, w, h = x0 - 2, y0 - 2, w + 4, h + 4
        px, py = np.meshgrid(np.arange(w) + 0.5 - 2, np.arange(h) + 0.5 - 2)
        q = p.lo + np.stack([px.ravel(), py.ravel()], 1) / p.scale
        look = p.paint
        edge = np.min([to_polyline(q, r, True) for r in look["rings"]], axis=0).reshape(h, w)
        cloud = noise(q, 0.07, 3).reshape(h, w)
        tone, light, bump = np.ones((h, w)), np.zeros((h, w)), np.zeros((h, w))
        kind = look["kind"]
        tint = np.ones((h, w, 3))
        if kind == "armour":
            tone *= 0.93 + 0.10 * cloud
            tone *= 1 - 0.34 * (1 - soft(edge, 0.0005, 0.0045))  # grime in the edge, as the sheet inks it
            tone *= 1 - 0.10 * (1 - soft(edge, 0.004, 0.030))
            tint = 1 - (1 - tone[..., None]) * np.array([0.92, 1.0, 1.12])
            if look["hexes"]:
                tone_hex = hexagons(q, 0.017).reshape(h, w) * soft(edge, 0.008, 0.03)
                tint *= 1 - 0.05 * tone_hex[..., None]
                bump -= 0.00035 * tone_hex
        elif kind == "suit":
            tint = np.repeat((0.86 + 0.22 * cloud)[..., None], 3, 2) * (1 - 0.35 * (1 - soft(edge, 0.0, 0.005)))[..., None]
        elif kind == "glow":
            light = 0.80 + 0.28 * soft(cloud, 0.25, 0.75)
            light *= 0.62 + 0.38 * soft(edge, 0.0, 0.0035)
        elif kind == "nucleus":  # a cell nucleus: bright lobes of chromatin in a darker membrane
            clots = noise(q, 0.034, 3).reshape(h, w)
            light = 0.70 + 0.50 * soft(clots, 0.30, 0.78)
            light *= 0.45 + 0.55 * soft(edge, 0.0, 0.012)
        elif kind == "fin":
            tint = np.repeat((0.80 + 0.25 * cloud)[..., None], 3, 2)
            light = 0.35 + 0.5 * cloud + 0.9 * (1 - soft(edge, 0.0, 0.004))
        for line, width in look["seams"]:
            d = to_polyline(q, line, False).reshape(h, w)
            m = 1 - soft(d, width * 0.35, width * 0.95)
            tint *= 1 - 0.62 * m[..., None]
            bump -= 0.0012 * (1 - soft(d, width * 0.2, width * 1.3))
        for line, width in look["glows"]:
            d = to_polyline(q, line, False).reshape(h, w)
            m = 1 - soft(d, width * 0.38, width * 0.55)
            rim = (1 - soft(d, width * 0.5, width * 0.5 + 0.0028)) * (1 - m)
            if kind == "fin":
                light += 0.8 * m
            else:
                tint = tint * (1 - m[..., None]) + np.array([0.30, 0.62, 0.62]) * m[..., None]
                tint *= 1 - 0.55 * rim[..., None]
                light = np.maximum(light, m) + 0.10 * (1 - soft(d, width * 0.5, width * 0.5 + 0.014)) * (1 - m)
                bump -= 0.0015 * (1 - soft(d, width * 0.45, width * 0.75))
        area_ = (slice(y0, y0 + h), slice(x0, x0 + w))
        colour[area_] = np.clip(tint * MATERIALS[p.material][1], 0, 1)
        emission[area_] = np.maximum(glow_colour(light), tint * OWN_LIGHT.get(p.material, (0, 0, 0)))
        height[area_] = bump
        gy, gx = np.gradient(bump * p.scale)
        n = np.stack([-gx, -gy, np.ones_like(gx)], -1)
        normal[area_] = n / np.linalg.norm(n, axis=-1, keepdims=True)
    return colour, emission, normal * 0.5 + 0.5


def glow_colour(light):
    """Dark teal to teal to nearly white, by brightness 0..1.2."""
    stops = [0.0, 0.45, 0.85, 1.25]
    ramp = np.array([(0, 0, 0), (0.05, 0.50, 0.47), (0.15, 0.80, 0.74), (0.60, 0.98, 0.93)])
    return np.stack([np.interp(light, stops, ramp[:, i]) for i in range(3)], -1)


def hexagons(q, size):
    """1 on the borders of a honeycomb, 0 inside its cells."""
    a = np.array([1.0, math.sqrt(3)]) * size
    m = q % a - a / 2
    n = (q - a / 2) % a - a / 2
    g = np.where((np.sum(m * m, 1) < np.sum(n * n, 1))[:, None], m, n)
    g = np.abs(g)
    d = np.maximum(g[:, 0], g @ np.array([0.5, math.sqrt(3) / 2]))
    return soft(d, size * 0.5 - 0.0016, size * 0.5 - 0.0004)


# =================================================================================================
# 4. Parts. bk, fr and sd are points on the sheet's back, front and right-side view.
# =================================================================================================
X, Y, Z = np.eye(3)
SAGITTAL = Flat(Y, Z, -X)


def halves(right):
    """Closes an outline that is drawn on the right half only, for plates across the middle."""
    return right + [p.mirrored() for p in right[::-1] if abs(p.o[0]) > 1e-6]


def upright(a, b, r):
    """A Round domain along the leg line b-a, with v close to the height z. 0 out, 90 ahead, 270 back."""
    a, b = np.array(a, float), np.array(b, float)
    w = (a - b) / np.linalg.norm(a - b)
    return Round(a - w * (a[2] / w[2]), w, X, Y, r)


# --- Joints ------------------------------------------------------------------------------------
UPPER_ARM, FOREARM = 0.24, 0.25
WRIST_DROP = 0.09  # the forearm runs this far under the blaster's line


def aim(at, direction, outward):
    """Moves a limb modelled hanging from the origin (-Z), outside at +X, to point along `direction`."""
    z = -np.array(direction, float) / np.linalg.norm(direction)
    y = np.cross(z, outward)
    y /= np.linalg.norm(y)
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2], m[:3, 3] = np.cross(y, z), y, z, at
    return m


def reach(at, direction, length):
    return np.array(at) + np.array(direction, float) / np.linalg.norm(direction) * length


ELBOW = SHOULDER + [0.008, math.sqrt(UPPER_ARM**2 - WRIST_DROP**2 - 0.008**2), -WRIST_DROP]
WRIST = ELBOW + [0, FOREARM, 0]
MOUNT = (SHOULDER - [ELBOW[0], 0, ELBOW[2]])  # from the forearm's line up to the blaster's
# The left arm hangs. As seen in the mirror, so on the right side too:
ELBOW_L = reach(SHOULDER, (0.06, -0.10, -1), UPPER_ARM)
WRIST_L = reach(ELBOW_L, (-0.06, 0.42, -1), FOREARM)
HAND_L = (-0.12, 0.34, -1)
UPPER_FRAMES = (aim(SHOULDER, ELBOW - SHOULDER, X), aim(SHOULDER, ELBOW_L - SHOULDER, X))
FORE_FRAMES = (aim(ELBOW, Y, MOUNT), aim(ELBOW_L, WRIST_L - ELBOW_L, X))
CAP_FRAMES = (aim(ELBOW, (WRIST - ELBOW) + (ELBOW - SHOULDER), X),
              aim(ELBOW_L, (WRIST_L - ELBOW_L) + (ELBOW_L - SHOULDER), X))
HAND_FRAMES = (aim(WRIST, (0, 1, -0.10), MOUNT), aim(WRIST_L, HAND_L, X))

HIP, KNEE = np.array([0.112, 0.055, -0.06]), np.array([0.150, 0.055, -0.400])
ANKLE, BALL = np.array([0.196, -0.008, -0.800]), np.array([0.212, 0.095, -0.868])
TOE = np.array([0.255, 0.255, -0.890])

# --- Forms -------------------------------------------------------------------------------------
CHEST = both(blend(0.05, egg((0, 0.015, 0.39), (0.19, 0.150, 0.20)), egg((0.106, -0.070, 0.43), (0.124, 0.085, 0.15)),
                   egg((0.140, -0.01, 0.33), (0.087, 0.110, 0.13)), egg((0.082, 0.060, 0.425), (0.135, 0.132, 0.105))))
TRUNK = both(blend(0.05, egg((0, 0.062, 0.12), (0.142, 0.132, 0.34)), egg((0, 0.060, -0.010), (0.158, 0.122, 0.105)),
                   egg((0.082, -0.002, -0.052), (0.080, 0.080, 0.088))))
COLLAR = both(blend(0.05, egg((0, -0.010, 0.53), (0.100, 0.095, 0.11)), limb((0.03, -0.02, 0.545), (0.25, -0.005, 0.462), 0.07, 0.052)))
THIGH = blend(0.04, egg((0.127, 0.062, -0.17), (0.090, 0.108, 0.26)), limb((0.127, 0.060, -0.15), (0.150, 0.058, -0.365), 0.080, 0.064))
SHIN = blend(0.03, limb((0.156, 0.042, -0.430), (0.195, -0.006, -0.780), 0.056, 0.036),
             egg((0.168, -0.012, -0.540), (0.080, 0.086, 0.135)), limb((0.194, -0.006, -0.72), (0.196, -0.006, -0.80), 0.036, 0.043))
SKULL = both(blend(0.03, egg((0, 0.056, 0.748), (0.084, 0.104, 0.087)), egg((0, 0.095, 0.690), (0.071, 0.087, 0.105)),
                   egg((0, 0.135, 0.640), (0.045, 0.050, 0.062))))
HEEL = slab((0.197, -0.047, -0.861), (0.038, 0.032, 0.036), 0.019)
FOOT = blend(0.02, slab((0.197, -0.030, -0.862), (0.036, 0.046, 0.034), 0.026), limb(ANKLE + [0, 0.01, 0.02], BALL + [0, 0, 0.004], 0.044, 0.034),
             egg((0.214, 0.085, -0.872), (0.050, 0.060, 0.030)))
UPPER = blend(0.03, egg((0, 0.012, -0.13), (0.058, 0.062, 0.115)), limb((0, 0, -0.05), (0, 0, -0.24), 0.052, 0.042))
FORE = blend(0.03, egg((0, 0.004, -0.080), (0.058, 0.060, 0.105)), limb((0, 0, -0.02), (0, 0, -0.25), 0.045, 0.036))
PAD = egg((-0.034, 0, 0.012), (0.110, 0.104, 0.104))
PAD_RIGHT = blend(0.03, egg(SHOULDER + [-0.036, -0.004, 0.006], (0.108, 0.106, 0.108)), limb(SHOULDER + [-0.02, -0.012, 0.03], SHOULDER + [-0.055, -0.012, 0.062], 0.066, 0.056))
PAD_BAND = blend(0.03, egg(SHOULDER + [-0.036, -0.004, 0.004], (0.103, 0.100, 0.103)), limb(SHOULDER + [0.0, -0.02, -0.02], SHOULDER + [0.040, -0.022, -0.118], 0.066, 0.022))

AROUND = Round((0, 0.03, 0), Z, -Y, X, 0.17)  # the torso: 0 at the spine, 90 right, 180 breastbone
AROUND_FRONT = AROUND.turn(180)
AROUND_SIDE = AROUND.turn(90)
THIGH_D = upright(HIP + [0.012, 0.005, 0], KNEE, 0.085)
SHIN_D = upright(KNEE + [0.004, -0.02, 0], ANKLE, 0.066)
ARM_D = Round((0, 0, 0), Z, X, Y, 0.055)


# --- Back: the carapace with the lobed nucleus -------------------------------------------------
def build_back():
    lobe = [bk(728, 503, 1), bk(738, 535, 1), bk(715, 592, 1), bk(655, 650), bk(630, 640, 1), bk(618, 604, 1),
            bk(640, 555, 1), bk(690, 507, 1)]
    channel = [bk(642, 668), bk(657, 664), bk(657, 700), bk(712, 742), bk(750, 744), bk(743, 778), bk(702, 762), bk(640, 712)]
    plate(CHEST, AROUND, [
        bk(588, 508), bk(612, 484), bk(682, 459), bk(738, 486, 1), bk(752, 560, 1), bk(768, 640, 1), bk(780, 715, 1),
        bk(764, 792), bk(728, 850), bk(690, 832, 1), bk(612, 768), bk(575, 742), bk(566, 650, 1), bk(572, 560, 1)],
        "chest", thick=0.020, bevel=0.0085, crown=0.010, crown_width=0.06, grid=0.026, holes=[lobe, channel],
        seams=[[bk(655, 722), bk(610, 768)], [bk(752, 500), bk(728, 503)], [bk(612, 484), bk(640, 520), bk(646, 545)], [bk(750, 744), bk(780, 715)]], mirror=True)
    shrink = lambda pts, k, c: [bk(c[0] + (p[0] - c[0]) * k, c[1] + (p[1] - c[1]) * k, 1) for p in pts]
    core = [(728, 503), (738, 535), (715, 592), (655, 648), (630, 638), (618, 604), (640, 555), (690, 507)]
    plate(CHEST, AROUND, shrink(core, 0.90, (678, 572)), "chest", GLOW, thick=0.010, bevel=0.016, profile=SOFT, crown=0.014,
          crown_width=0.03, paint="nucleus", mirror=True, grid=0.014)
    strip(CHEST, AROUND, [bk(649, 672), bk(649, 704), bk(706, 752), bk(741, 760)], [0.007, 0.007, 0.010, 0.016], "chest",
          mirror=True, thick=0.006, density=1.0)
    # The middle lobe runs down the spine, proud of the plates, and the back fin grows out of it.
    plate(CHEST, AROUND, halves([bk(543, 478), bk(578, 494), bk(574, 560, 1), bk(562, 650, 1), bk(563, 712), bk(543, 742)]),
          "chest", GLOW, thick=0.022, bevel=0.020, profile=SOFT, crown=0.012, crown_width=0.03, paint="nucleus", grid=0.016)
    plate(CHEST, AROUND, halves([bk(543, 752), bk(568, 732), bk(574, 756), bk(543, 790)]), "chest", thick=0.018, bevel=0.007)
    # Collar and the slopes to the shoulders
    plate(COLLAR, AROUND, halves([bk(543, 340), bk(618, 340), bk(636, 382, 1), bk(664, 410), bk(634, 455), bk(604, 482), bk(570, 486), bk(543, 478)]),
          "chest", thick=0.016, bevel=0.008, middle=True, seams=[[bk(664, 408), bk(630, 380), bk(585, 380), bk(570, 400)]])
    plate(COLLAR, AROUND, [bk(676, 394), bk(796, 440), bk(790, 478), bk(664, 474), bk(642, 456)], "chest", thick=0.018, bevel=0.008, mirror=True)
    above = Flat(X, Y, -Z)  # and under both slopes, over the top of the shoulder
    plate(COLLAR, above, [(0.095, -0.034), (0.262, -0.036), (0.278, 0.0), (0.262, 0.036), (0.095, 0.034)], "chest", thick=0.012, bevel=0.007, mirror=True)
    fin(SAGITTAL, [sd(255, 392), sd(205, 372, 1), sd(130, 356, 1), sd(48, 352), sd(82, 395, 1), sd(102, 452), sd(108, 476, 1), sd(122, 520, 1),
                   sd(128, 560), sd(200, 560), sd(255, 470)],
        0.030, dorsal_weights, ribs=[[sd(75, 362), sd(180, 420), sd(220, 470)], [sd(106, 460), sd(160, 455), sd(215, 480)]])


def dorsal_weights(p):
    k = soft(-0.12 - p[:, 1], 0.0, 0.08)
    return [{"chest": 1 - a, "back_fin": a} for a in k]


# --- Waist: dark suit with glow lines, belt plates and tail plate ------------------------------
def build_waist():
    strip(TRUNK, AROUND, [bk(543, 792), bk(543, 1012)], [0.010, 0.006], "spine")
    strip(TRUNK, AROUND, [bk(660, 838), bk(672, 862, 1), bk(625, 912, 1), bk(610, 1000)], 0.0055, "spine", mirror=True)
    for a, b in [((560, 850), (612, 905)), ((706, 880), (650, 922)), ((716, 850), (690, 842))]:
        strip(TRUNK, AROUND, [bk(*a), bk(*b)], 0.003, "spine", SUIT, thick=0.0015, mirror=True, paint="suit")
    plate(TRUNK, AROUND, halves([bk(543, 1012, 1), bk(585, 1010, 1), bk(620, 1018), bk(604, 1062, 1), bk(575, 1100, 1), bk(543, 1110, 1)]),
          "hips", thick=0.016, bevel=0.010, crown=0.006)
    plate(TRUNK, AROUND_SIDE, [bk(634, 1018), bk(680, 975, 1), bk(727, 948), sd(300, 985), sd(400, 960, 1), sd(462, 957), sd(515, 990, 1), sd(548, 1040),
                               sd(540, 1092), sd(500, 1035, 1), sd(450, 1010, 1), sd(340, 1035, 1), bk(742, 1010), bk(700, 1015, 1), bk(645, 1046)],
          "hips", thick=0.016, bevel=0.008, mirror=True)
    # Belly
    plate(TRUNK, AROUND_FRONT, halves([fr(636, 792), fr(690, 765), fr(740, 800), fr(768, 830), fr(734, 885), fr(712, 1015), fr(690, 1064, 1), fr(636, 1086, 1)]),
          "spine", thick=0.016, bevel=0.007, middle=True, seams=[[fr(715, 850), fr(690, 855), fr(636, 885)], [fr(712, 940), fr(690, 950), fr(636, 978)], [fr(636, 790), fr(636, 1086)]])
    strip(TRUNK, AROUND_FRONT, [fr(780, 848), fr(742, 892), fr(728, 1010)], 0.0075, "spine", mirror=True)
    strip(TRUNK, AROUND_FRONT, [fr(728, 1022), fr(706, 1082)], [0.022, 0.018], "hips", mirror=True, thick=0.008)
    plate(TRUNK, AROUND_FRONT, halves([fr(636, 1098, 1), fr(680, 1086, 1), fr(702, 1076), fr(728, 1100), fr(692, 1215), fr(664, 1250), fr(636, 1254)]),
          "hips", thick=0.018, bevel=0.009, crown=0.006)


# --- Chest front -------------------------------------------------------------------------------
def build_chest():
    plate(CHEST, AROUND_FRONT, [fr(652, 570), fr(690, 516), fr(795, 520), fr(858, 600, 1), fr(858, 665), fr(770, 720), fr(690, 706), fr(652, 660)],
          "chest", thick=0.020, bevel=0.010, crown=0.005, crown_width=0.04, hexes=True, mirror=True,
          seams=[[fr(652, 640), fr(700, 676), fr(765, 690), fr(858, 632)]])
    strip(CHEST, AROUND_FRONT, [fr(636, 568), fr(636, 690)], 0.018, "chest", thick=0.008)
    plate(CHEST, AROUND_FRONT, halves([fr(636, 682), fr(700, 716), fr(636, 780)]), "chest", GLOW, thick=0.026, bevel=0.012, profile=CHAMFER, crown=0.004, paint="glow")
    plate(CHEST, AROUND_FRONT, [fr(700, 734), fr(716, 716), fr(772, 732), fr(800, 712), fr(792, 756), fr(752, 798), fr(700, 760)], "chest",
          thick=0.014, bevel=0.007, mirror=True)
    plate(CHEST, AROUND_SIDE.turn(120), [fr(808, 716), fr(862, 690), sd(400, 700), sd(392, 770), sd(470, 748)], "chest", thick=0.013, bevel=0.007, mirror=True)
    plate(CHEST, AROUND_SIDE.turn(120), [sd(478, 772), sd(390, 790), sd(388, 846), sd(440, 850, 1), sd(522, 812)], "chest", thick=0.013, bevel=0.007, mirror=True)
    strip(CHEST, AROUND_SIDE.turn(120), [sd(400, 782), sd(455, 760), sd(496, 760), sd(528, 806)], 0.006, "chest", mirror=True)
    # Collar plates at the front
    plate(blend(0.03, CHEST, COLLAR), AROUND_FRONT, halves([fr(636, 527), fr(660, 520), fr(702, 482), fr(780, 478), fr(806, 494), fr(690, 512), fr(662, 560), fr(636, 566)]),
          "chest", thick=0.024, bevel=0.007)
    plate(COLLAR, AROUND_FRONT, [fr(752, 402), fr(842, 446), fr(806, 484), fr(745, 446)], "chest", thick=0.018, bevel=0.008, mirror=True)


# --- Head --------------------------------------------------------------------------------------
def build_head():
    over = Round((0, 0.056, 0.745), X, -Y, Z, 0.10).turn(80)  # from the back of the head over the top to the brow
    plate(SKULL, over, halves([fr(636, 290), fr(732, 236), sd(484, 226), sd(474, 205), sd(440, 160, 1), sd(392, 143, 1), sd(345, 156, 1), sd(312, 182),
                               sd(300, 236), sd(276, 236), bk(543, 236)]), "head", thick=0.013, bevel=0.006, middle=True,
          seams=[[bk(620, 140), bk(592, 182), bk(543, 184)], [fr(690, 140), fr(702, 200), fr(664, 268)]])
    side = Dome((0, 0.056, 0.735), X, Z, 0.10)
    plate(SKULL, side, [sd(322, 192), sd(350, 166, 1), sd(392, 154, 1), sd(432, 168, 1), sd(464, 206), sd(470, 238), sd(520, 268), sd(530, 345), sd(500, 352),
                        sd(494, 312), sd(448, 290), sd(424, 300), sd(436, 346), sd(520, 384), sd(520, 408), sd(420, 350), sd(395, 300), sd(330, 290)],
          "head", thick=0.011, bevel=0.005, mirror=True)
    rear = Round((0, 0.056, 0.745), Z, -Y, X, 0.10)
    plate(SKULL, rear, halves([bk(543, 246), bk(645, 256), bk(655, 300), bk(632, 345), bk(614, 300), bk(588, 286), bk(543, 286)]), "head", thick=0.012, bevel=0.005,
          middle=True, seams=[[bk(598, 246), bk(592, 286)]])
    lathe((0.082, (388 - 338) / UNIT, 0.9 - 230 / UNIT), X, [(0, 0.040), (0.016, 0.040), (0.021, 0.036), (0.021, 0.036), (0.021, 0.030), (0.021, 0.030), (0.017, 0.028), (0.017, 0.028), (0.021, 0.024), (0.022, 0.0001)],
          "head", ARMOUR, mirror=True)
    front = Round((0, 0.056, 0.745), Z, Y, X, 0.10)
    plate(SKULL, front, halves([fr(636, 302), fr(728, 246), fr(722, 266), fr(690, 306), fr(664, 384), fr(636, 368)]), "head", GLOW, thick=0.007, bevel=0.005, paint="glow", crown=0.004)
    plate(SKULL, front, halves([fr(636, 378), fr(660, 398), fr(656, 426), fr(636, 428)]), "head", thick=0.012, bevel=0.005)
    crest = [sd(584, 240), sd(580, 208, 1), sd(558, 166, 1), sd(522, 122, 1), sd(440, 64, 1), sd(350, 32, 1), sd(256, 20), sd(276, 58, 1), sd(282, 102, 1), sd(262, 188),
             sd(330, 200), sd(520, 260)]
    fin(SAGITTAL, crest, 0.046, "head", edge=0.034, ribs=[[sd(265, 34), sd(400, 95), sd(540, 190)], [sd(292, 85), sd(380, 120), sd(440, 150)]])


# --- Arms --------------------------------------------------------------------------------------
def lens(form, dom, at, r, corners=10, **kw):
    """The round light in a shoulder pad. Returns its window, for the pad's `holes`."""
    ring = lambda q: [(at[0] + q * math.cos(a), at[1] + q * math.sin(a), 1) for a in np.linspace(0, 2 * np.pi, corners, endpoint=False)]
    plate(form, dom, ring(r - 0.004), "upper_arm.R", GLOW, thick=0.009, bevel=0.010, profile=SOFT, crown=0.003, paint="glow", **kw)
    return ring(r)


def build_pads():
    """The left pad hangs with its arm. The right one is drawn as it looks from behind with the arm
    raised, which is how the game always shows it: a cap, a lit gap, and a band under it running to a point."""
    cap = Dome((0, 0, 0.005), X, Z, 0.092)
    left = dict(frames=UPPER_FRAMES, mirror="only")
    window = lens(PAD, cap, (0, 0.012), 0.040, **left)
    plate(PAD, cap, [(-0.060, 0.172, 1), (0.060, 0.172, 1), (0.122, 0.105, 1), (0.142, 0.010), (0.106, -0.066), (0.044, -0.108), (-0.044, -0.108), (-0.106, -0.066), (-0.142, 0.010), (-0.122, 0.105, 1)],
          "upper_arm.R", thick=0.012, bevel=0.009, skirt=0.003, holes=[window], lining=True,
          seams=[[(-0.135, 0.022), (-0.092, 0.012), (-0.074, -0.040), (-0.032, -0.064), (0.032, -0.064), (0.074, -0.040), (0.092, 0.012), (0.135, 0.022)],
                 [(-0.128, 0.060), (-0.086, 0.066), (-0.050, 0.100), (0.050, 0.100), (0.086, 0.066), (0.128, 0.060)], [(-0.050, 0.100), (-0.036, 0.172)], [(0.050, 0.100), (0.036, 0.172)]], **left)

    side = Dome(SHOULDER + [-0.005, 0, 0], X, Z, 0.092)  # u runs ahead, v up
    window = lens(PAD_RIGHT, side, (-0.020, 0.026), 0.040)
    plate(PAD_RIGHT, side, [(-0.112, 0.128), (-0.060, 0.150, 1), (0.050, 0.146, 1), (0.120, 0.090, 1), (0.142, 0.020), (0.112, -0.028), (0.066, -0.040), (0.040, -0.074), (-0.034, -0.078), (-0.066, -0.046), (-0.112, -0.030), (-0.160, 0.016)],
          "upper_arm.R", thick=0.015, bevel=0.010, skirt=0.003, holes=[window], lining=True,
          seams=[[(-0.150, 0.050), (-0.104, 0.050), (-0.076, 0.084), (-0.062, 0.146)], [(-0.104, 0.050), (-0.088, -0.034)], [(0.130, 0.050), (0.084, 0.050), (0.060, 0.090), (0.050, 0.146)]])
    strip(PAD_BAND, side, [(-0.152, -0.004), (-0.114, -0.040), (-0.072, -0.056, 1), (-0.038, -0.088), (0.044, -0.084), (0.074, -0.050), (0.112, -0.038)], 0.013, "upper_arm.R", thick=0.007)
    plate(PAD_BAND, side, [(-0.156, -0.014), (-0.118, -0.048), (-0.076, -0.064, 1), (-0.042, -0.096), (0.046, -0.092), (0.078, -0.058), (0.118, -0.044), (0.104, -0.086), (0.056, -0.126), (0.010, -0.172), (-0.024, -0.176), (-0.074, -0.132), (-0.124, -0.086)],
          "upper_arm.R", thick=0.012, bevel=0.008, skirt=0.003, lining=True, seams=[[(-0.060, -0.080), (-0.040, -0.150)]])


def build_arms():
    build_pads()
    both_sides = dict(frames=UPPER_FRAMES, mirror=True)
    # Upper arm: a plate behind and outside, one over the biceps, a glow line between
    plate(UPPER, ARM_D.turn(-70), [(-170, -0.085), (-120, -0.070), (-60, -0.066), (28, -0.082), (28, -0.150), (12, -0.205), (-30, -0.200), (-60, -0.170), (-100, -0.165), (-140, -0.215), (-172, -0.170)],
          "upper_arm.R", thick=0.012, bevel=0.007, crown=0.004, seams=[[(-75, -0.066), (-85, -0.168)]], **both_sides)
    plate(UPPER, ARM_D.turn(110), [(44, -0.084), (90, -0.070), (150, -0.078), (178, -0.100), (176, -0.180), (130, -0.212), (70, -0.215), (44, -0.190)],
          "upper_arm.R", thick=0.012, bevel=0.008, crown=0.006, **both_sides)
    strip(UPPER, ARM_D, [(36, -0.080), (36, -0.150), (28, -0.215)], 0.0065, "upper_arm.R", **both_sides)
    strip(UPPER, ARM_D.turn(-60), [(-150, -0.062), (-60, -0.056), (30, -0.066)], 0.006, "upper_arm.R", **both_sides)
    # Elbow cap
    knob = Dome((0, 0.0, 0), -Y, Z, 0.05)
    plate(egg((0, 0, 0), (0.046, 0.052, 0.062)), knob, [(-0.022, 0.050), (0.022, 0.050), (0.038, 0.008), (0.030, -0.048), (0, -0.060), (-0.030, -0.048), (-0.038, 0.008)],
          "forearm.R", thick=0.014, bevel=0.018, profile=CHAMFER, corner=0.004, frames=CAP_FRAMES, mirror=True)
    # Forearm: the outer plate rises to a point beside the elbow; the inner one wraps around
    both_sides = dict(frames=FORE_FRAMES, mirror=True)
    plate(FORE, ARM_D, [(-28, 0.018), (18, 0.030), (52, -0.020), (66, -0.070, 1), (40, -0.130, 1), (52, -0.215), (50, -0.246), (-58, -0.246), (-60, -0.200), (-40, -0.140, 1), (-62, -0.080, 1), (-54, -0.030)],
          "forearm.R", thick=0.013, bevel=0.008, crown=0.004, seams=[[(-60, -0.212), (55, -0.212)]], **both_sides)
    plate(FORE, ARM_D.turn(180), [(76, -0.052), (120, -0.066), (180, -0.052), (240, -0.066), (288, -0.045), (286, -0.080, 1), (308, -0.138, 1), (290, -0.200), (292, -0.246), (62, -0.246), (62, -0.215), (52, -0.132, 1), (76, -0.076, 1)],
          "forearm.R", thick=0.012, bevel=0.007, crown=0.003, seams=[[(62, -0.212), (180, -0.205), (292, -0.212)], [(205, -0.060), (190, -0.205)]], **both_sides)
    strip(FORE, ARM_D, [(64, -0.012), (72, -0.072, 1), (46, -0.131, 1), (57, -0.215)], 0.0065, "forearm.R", **both_sides)
    strip(FORE, ARM_D, [(-64, -0.022), (-69, -0.080, 1), (-46, -0.139, 1), (-64, -0.205)], 0.0065, "forearm.R", **both_sides)


def build_hands():
    side = dict(frames=HAND_FRAMES, mirror=True)
    palm = blend(0.02, egg((-0.004, 0.0, -0.045), (0.020, 0.040, 0.048)), egg((-0.008, 0.026, -0.030), (0.018, 0.020, 0.030)), limb((0, 0, 0.02), (0, 0, -0.02), 0.030, 0.026))
    skin(palm, (-0.05, -0.06, -0.12), (0.05, 0.07, 0.03), 0.016, lambda p: "hand.R", **side)
    plate(grow(palm, 0.001), Flat(Y, Z, -X), [(-0.034, -0.012), (0.028, -0.012), (0.036, -0.045), (0.032, -0.084), (-0.036, -0.078), (-0.040, -0.040)], "hand.R",
          thick=0.008, bevel=0.006, crown=0.002, **side)
    for y, length, z in [(0.028, 0.072, -0.082), (0.010, 0.080, -0.086), (-0.008, 0.076, -0.084), (-0.025, 0.062, -0.078)]:
        finger((0.002, y, z), (-0.10, 0.10 * y / 0.028, -1), length, side)
    finger((-0.008, 0.040, -0.028), (-0.35, 0.55, -1), 0.070, side, bones=2)


def finger(root, direction, length, side, bones=3):
    """Dark inside, an ivory shell on the back of each bone, curling toward the palm (-X)."""
    p, d = np.array(root), np.array(direction, float) / np.linalg.norm(direction)
    path = [p]
    for i in range(bones):
        path.append(path[-1] + d * length / bones)
        d = rotation(ry=22) @ d
    tube(path, [0.0078, 0.0080, 0.0074, 0.0055][:bones + 1], "hand.R", SUIT, sides=6, up=X, **side)
    for a, b in zip(path, path[1:]):
        t = b - a
        out = X - t * (X @ t) / (t @ t)
        s = lambda k: a + t * k + out * 0.0022
        tube([s(0.06), s(0.14), s(0.84), s(0.94)], [0.0062, 0.0090, 0.0084, 0.0058], "hand.R", ARMOUR, sides=6, up=X, **side)


# --- Blaster, right forearm only, built along its own line: x = metres ahead of the shoulder -----
def build_blaster():
    line = SHOULDER
    lathe(line, Y, [(0.235, 0.0001), (0.238, 0.010), (0.246, 0.0175), (0.30, 0.0205)], "forearm.R", GLOW, sides=14)
    lathe(line, Y, [(0.276, 0.012), (0.276, 0.028), (0.276, 0.028), (0.284, 0.032), (0.31, 0.034)], "forearm.R", METAL, sides=16)
    housing = blend(0.02, limb(line + 0.31 * Y, line + 0.50 * Y, 0.040, 0.045), slab(line + [0, 0.40, -0.035], (0.034, 0.10, 0.045), 0.012))
    dom = Round(line, Y, Z, X, 0.04)  # 0 on top, 90 to the right
    window = lambda c, w=17: [(c - w, 0.365), (c - w + 6, 0.350), (c + w - 6, 0.350), (c + w, 0.365), (c + w, 0.455), (c + w - 6, 0.470), (c - w + 6, 0.470), (c - w, 0.455)]
    for c in (0, 62, -62):
        plate(housing, dom.turn(c), [(c - 29, 0.298), (c + 29, 0.298), (c + 29, 0.515), (c - 29, 0.515)], "forearm.R", thick=0.012, bevel=0.006, holes=[window(c)])
        plate(housing, dom.turn(c), [(c - 15, 0.362), (c - 10, 0.353), (c + 10, 0.353), (c + 15, 0.362), (c + 15, 0.458), (c + 10, 0.467), (c - 10, 0.467), (c - 15, 0.458)],
              "forearm.R", METAL, thick=0.008, bevel=0.004, holes=[[(c - 7, 0.372), (c + 7, 0.372), (c + 7, 0.448), (c - 7, 0.448)]], density=0.5)
        strip(housing, dom.turn(c), [(c, 0.374), (c, 0.446)], 0.009, "forearm.R", thick=0.005)
    for c in (126, -126):
        plate(housing, dom.turn(c), [(c - 32, 0.300), (c + 32, 0.300), (c + 32, 0.510), (c - 32, 0.510)], "forearm.R", thick=0.010, bevel=0.006)
    # Cuff, collar, barrel with a glowing core, and the bright tip that ends at the muzzle
    lathe(line, Y, [(0.505, 0.036), (0.512, 0.055), (0.519, 0.058), (0.583, 0.052), (0.592, 0.046), (0.592, 0.030)], "forearm.R", ARMOUR, sides=20)
    lathe(line, Y, [(0.588, 0.041), (0.598, 0.041), (0.602, 0.036), (0.612, 0.036), (0.616, 0.041), (0.626, 0.041), (0.632, 0.036), (0.632, 0.026)], "forearm.R", METAL, sides=18)
    lathe(line, Y, [(0.62, 0.0255), (0.80, 0.0255)], "forearm.R", GLOW, sides=14)
    barrel = limb(line + 0.62 * Y, line + 0.80 * Y, 0.0265, 0.0265)
    for c in (0, 90, 180, 270):
        plate(barrel, dom.turn(c), [(c - 27, 0.628), (c + 27, 0.628), (c + 27, 0.792), (c - 27, 0.792)], "forearm.R", ARMOUR if c in (0, 180) else METAL, thick=0.009, bevel=0.004, density=0.6)
    lathe(line, Y, [(0.785, 0.030), (0.790, 0.038), (0.796, 0.040), (0.822, 0.040), (0.830, 0.036), (0.830, 0.036), (0.830, 0.027)], "forearm.R", METAL, sides=18)
    lathe(line, Y, [(0.82, 0.0265), (0.912, 0.0265), (0.932, 0.0235), (0.945, 0.0145), (MUZZLE[1], 0.0001)], "forearm.R", GLOW, sides=16)
    lathe(line, Y, [(0.872, 0.0270), (0.874, 0.0305), (0.884, 0.0305), (0.886, 0.0270)], "forearm.R", METAL, sides=16)


# --- Legs --------------------------------------------------------------------------------------
def build_legs():
    m = dict(mirror=True)
    back, front, out = THIGH_D.turn(-60), THIGH_D.turn(110), THIGH_D.turn(0)
    plate(THIGH, back, [bk(730, 1212), bk(712, 1290, 1), bk(690, 1360, 1), bk(600, 1434), (196, -0.300), (196, -0.390), bk(655, 1602), bk(674, 1548), bk(702, 1528, 1), bk(745, 1530, 1), bk(774, 1560),
                        sd(330, 1530), sd(362, 1570), sd(412, 1590), sd(455, 1575), sd(470, 1350), sd(400, 1345, 1), sd(345, 1305, 1), sd(318, 1212, 1)],
          "thigh.R", thick=0.013, bevel=0.008, seams=[[bk(697, 1350), bk(738, 1495), bk(774, 1560)], [sd(362, 1335), sd(362, 1460), sd(398, 1495), sd(412, 1590)]], **m)
    plate(THIGH, front, [sd(478, 1350), sd(463, 1575), sd(500, 1520), fr(858, 1518), fr(800, 1518), fr(764, 1602), (186, -0.385), (186, -0.300), fr(698, 1440), fr(745, 1340), fr(770, 1165), fr(816, 1112), sd(505, 1160), sd(490, 1290, 1)],
          "thigh.R", thick=0.013, bevel=0.008, seams=[[fr(750, 1340), fr(800, 1452), fr(845, 1452), fr(875, 1290)], [fr(800, 1452), fr(798, 1518)], [fr(845, 1452), fr(850, 1518)]], **m)
    lens = [sd(385, 1110, 1), sd(410, 1150, 1), sd(408, 1200, 1), sd(385, 1212, 1), sd(362, 1180, 1), sd(362, 1130, 1)]
    plate(THIGH, out, [sd(345, 1080, 1), sd(312, 1140, 1), sd(320, 1220, 1), sd(352, 1290, 1), sd(400, 1326, 1), sd(455, 1300, 1), sd(480, 1220, 1), sd(470, 1130, 1), sd(410, 1075, 1)],
          "thigh.R", thick=0.018, bevel=0.009, crown=0.004, holes=[lens], **m)
    plate(THIGH, out, [sd(385, 1116, 1), sd(405, 1150, 1), sd(403, 1196, 1), sd(385, 1206, 1), sd(367, 1178, 1), sd(367, 1134, 1)], "thigh.R", GLOW, thick=0.012, bevel=0.008, profile=SOFT, crown=0.003, paint="glow", **m)
    strip(THIGH, out, [sd(313, 1205), sd(340, 1298, 1), sd(400, 1337, 1), sd(462, 1312, 1), sd(488, 1240)], 0.008, "thigh.R", **m)
    # Knee: cap in front, ribs behind, a lit slot above
    knee = egg(KNEE + [0.004, 0.004, 0.004], (0.060, 0.070, 0.085))
    plate(knee, Dome(KNEE + [0, 0, 0.004], Y, Z, 0.066), [(-0.022, 0.064), (0.022, 0.064), (0.044, 0.008), (0.024, -0.066), (-0.024, -0.066), (-0.044, 0.008)], "shin.R", thick=0.016, bevel=0.020, profile=CHAMFER, corner=0.004, **m)
    ribs = Round(KNEE, Z, -Y, X, 0.055)
    for i, z in enumerate((0.036, 0.018, 0.0, -0.018, -0.034)):
        w = 40 - 5 * abs(i - 2)
        plate(blend(0.02, egg(KNEE + [0.002, -0.004, 0], (0.052, 0.054, 0.10))), ribs, [(-w, z + 0.007), (w, z + 0.007), (w - 8, z - 0.007), (8 - w, z - 0.007)], "thigh.R" if i < 2 else "shin.R", SUIT, thick=0.013, bevel=0.004, corner=0.003, paint="suit", density=0.5, **m)
    # Shin and calf
    rear, fore = SHIN_D.turn(-90), SHIN_D.turn(90)
    plate(SHIN, rear, [bk(666, 1680), bk(690, 1704), bk(716, 1717, 1), bk(752, 1712, 1), bk(778, 1690), bk(802, 1652), sd(345, 1650), sd(372, 1665), sd(384, 1735, 1), sd(388, 1815, 1), sd(366, 1890, 1), sd(338, 1935), sd(338, 2140), sd(300, 2140),
                       bk(852, 2130), bk(836, 2094), bk(792, 2082, 1), bk(742, 2094), bk(722, 2122), (182, -0.80), (182, -0.62), (150, -0.54, 1), (165, -0.44)],
          "shin.R", thick=0.013, bevel=0.008, crown=0.003,
          seams=[[bk(680, 1692), bk(706, 1741), bk(772, 1741), bk(796, 1690)], [bk(762, 1892), bk(806, 1945), bk(840, 1888)], [bk(662, 1880), bk(712, 1968)], [sd(308, 1930), sd(308, 2080)]], **m)
    plate(SHIN, fore, [sd(385, 1672), sd(402, 1692), fr(872, 1755), fr(826, 1758), fr(764, 1690), (176, -0.445), (162, -0.54, 1), (190, -0.62), (190, -0.80), fr(818, 2140), fr(845, 2085, 1), fr(890, 2075, 1), fr(925, 2100), sd(350, 2140), sd(350, 1940), sd(378, 1895, 1), sd(400, 1815, 1), sd(396, 1735, 1)],
          "shin.R", thick=0.013, bevel=0.008, seams=[[fr(842, 1770), fr(852, 2075)], [fr(882, 1770), fr(885, 2075)]], **m)
    strip(SHIN, SHIN_D, [sd(378, 1672), sd(390, 1735, 1), sd(394, 1815, 1), sd(372, 1892, 1), sd(345, 1938)], 0.0075, "shin.R", **m)
    strip(SHIN, SHIN_D.turn(170), [(171, -0.44), (156, -0.54, 1), (185, -0.62)], 0.0075, "shin.R", **m)
    lathe((0.196, -0.006, -0.776), (0, 0, -1), [(0, 0.045), (0.010, 0.045), (0.014, 0.042), (0.014, 0.0001)], "shin.R", METAL, sides=16, **m)
    lathe(ANKLE + [0.040, 0.0, 0.022], X, [(0, 0.024), (0.014, 0.024), (0.019, 0.019), (0.021, 0.0001)], "shin.R", ARMOUR, sides=16, **m)
    turn = rotation(rz=-22)  # its tail points inward, so it shows its broad side from behind
    blade = Flat(turn @ Y, Z, turn @ -X, at=(0.172, -0.03, 0))
    fin(blade, [sd(262, 1770), sd(232, 1800), sd(190, 1872, 1), sd(154, 1960, 1), sd(136, 2042), sd(172, 2006, 1), sd(214, 1990, 1), sd(262, 2012), sd(300, 1990), sd(300, 1800)],
        0.020, calf_fin_weights, ribs=[[sd(270, 1840), sd(200, 1925), sd(158, 2000)], [sd(275, 1900), sd(232, 1950), sd(205, 1990)]], mirror=True)


def calf_fin_weights(p):
    k = soft(-0.070 - p[:, 1], 0.0, 0.07)
    return [{"shin.R": 1 - a, "calf_fin.R": a} for a in k]


def build_feet():
    m = dict(mirror=True)
    around = Round((0.198, -0.012, -0.85), Z, -Y, X, 0.05)
    plate(HEEL, around, [(-62, 0.018), (-42, 0.034), (42, 0.034), (62, 0.018), (84, -0.040), (-84, -0.040)], "foot.R", thick=0.011, bevel=0.009, corner=0.006, grid=0.011, longest=0.011, **m)
    # What pointed toes show from behind: a cuff that turns inside the shin's end, and a sole
    lathe(ANKLE, (0, 0.12, -1), [(0.004, 0.030), (0.006, 0.041), (0.018, 0.0455), (0.034, 0.0445), (0.046, 0.038), (0.047, 0.026)], "foot.R", METAL, sides=16, **m)
    under = Dome((0.206, 0.035, -0.835), -Z, Y, 0.055)
    plate(grow(blend(0.01, FOOT, HEEL), -0.006), under, [(-0.044, -0.061), (0.044, -0.061), (0.048, -0.030), (0.030, 0.000, 1), (0.044, 0.062), (-0.044, 0.062), (-0.030, 0.000, 1), (-0.048, -0.030)], "foot.R", thick=0.009, bevel=0.007, seams=[[(-0.034, 0.018), (0.034, 0.018)]], **m)
    top = Dome((0.206, 0.045, -0.875), (0.05, 0.45, 1), Y, 0.055)
    plate(FOOT, top, [(-0.030, -0.040), (0.030, -0.040), (0.046, 0.030), (0.026, 0.062), (-0.026, 0.062), (-0.042, 0.030)], "foot.R", thick=0.013, bevel=0.014, profile=CHAMFER, corner=0.005, **m)
    roots = [BALL + v for v in ([-0.028, 0.004, -0.004], [0.004, 0.018, 0.002], [0.032, 0.000, -0.004])]
    tips = [np.array(v) for v in ([0.186, 0.236, -0.893], [0.268, 0.262, -0.893], [0.345, 0.196, -0.890])]
    for a, b in zip(roots, tips):
        path = [a + (b - a) * t + [0, 0, 0.012 * math.sin(math.pi * t)] for t in (0, 0.12, 0.45, 0.8, 1)]
        tube(path, [(0.012, 0.012), (0.019, 0.017), (0.014, 0.013), (0.007, 0.007), (0.0015, 0.0015)], foot_fin_weights(path, 8), ARMOUR, sides=8, **m)
    web(roots, tips)


def foot_fin_weights(path, sides):
    k = soft(np.array(path)[:, 1], BALL[1] - 0.01, BALL[1] + 0.05)
    return [{"foot.R": 1 - a, "foot_fin.R": a} for a in np.repeat(k, sides)]


def web(roots, tips):
    """Skin between the toes, scalloped along its edge."""
    verts, uv, n, k = [], [], 7, 6
    for a0, a1, b0, b1 in ((roots[0], tips[0], roots[1], tips[1]), (roots[1], tips[1], roots[2], tips[2])):
        for i in range(n):
            s = i / (n - 1)
            reach_ = 0.96 - 0.62 * s * (1 - s)
            for j in range(k):
                t = reach_ * j / (k - 1)
                p = (a0 + (a1 - a0) * t) * (1 - s) + (b0 + (b1 - b0) * t) * s
                verts.append(p + [0, 0, 0.010 * math.sin(math.pi * t) - 0.004 * math.sin(math.pi * s)])
                uv.append((p[0], p[1]))
    verts, uv = np.array(verts), np.array(uv)
    faces = [(g + i * k + j, g + (i + 1) * k + j, g + (i + 1) * k + j + 1, g + i * k + j + 1) for g in (0, n * k) for i in range(n - 1) for j in range(k - 1)]
    m = len(verts)
    both_faces = faces + [tuple(i + m for i in f[::-1]) for f in faces]
    lo, hi = uv.min(0) - 0.004, uv.max(0) + 0.004
    look = dict(kind="fin", rings=[np.array([lo, (hi[0], lo[1]), hi, (lo[0], hi[1])])], seams=[], hexes=False,
                glows=[(np.array([(a + (b - a) * f)[:2] for f in (0.1, 0.8)]), 0.003) for a, b in ((roots[0] * 0.5 + roots[1] * 0.5, tips[0] * 0.5 + tips[1] * 0.5), (roots[1] * 0.5 + roots[2] * 0.5, tips[1] * 0.5 + tips[2] * 0.5))])
    patch = Patch(lo, hi, look, FIN, 0.6)
    MODEL.patches.append(patch)
    w = soft(verts[:, 1], BALL[1] - 0.01, BALL[1] + 0.05)
    weights = [{"foot.R": 1 - a, "foot_fin.R": a} for a in w] * 2
    put(np.vstack([verts, verts - [0, 0, 0.004]]), both_faces, FIN, weights, np.vstack([uv, uv]), patch, mirror=True)


# --- Undersuit ---------------------------------------------------------------------------------
def build_undersuit():
    legs = both(blend(0.03, limb(HIP + [0.008, 0, 0], KNEE, 0.070, 0.055), egg((0.130, 0.060, -0.17), (0.070, 0.095, 0.19)), limb(KNEE, ANKLE, 0.052, 0.030),
                      egg((0.168, -0.008, -0.54), (0.062, 0.070, 0.13)), limb(ANKLE, BALL, 0.033, 0.028), egg((0.197, -0.025, -0.858), (0.036, 0.046, 0.040))))
    neck = blend(0.04, limb((0, 0.005, 0.50), (0, 0.045, 0.70), 0.066, 0.060), egg((0, 0.06, 0.74), (0.080, 0.095, 0.085)))
    shoulders = both(limb((0.08, 0, 0.44), (0.30, 0, 0.405), 0.066, 0.054))
    body = blend(0.03, grow(CHEST, -0.010), TRUNK, grow(COLLAR, -0.008), neck, shoulders, legs)
    bend = weigh("hips", "spine", "chest", "neck", "head", "clavicle", "thigh", "shin", "foot")
    skin(body, (-0.40, -0.24, -0.93), (0.40, 0.28, 0.86), 0.0255, bend)
    # The sheet's muscle panels: a buttock and the back of the thigh, laid on the suit and bending with it
    m = dict(material=SUIT, thick=0.007, bevel=0.007, profile=SOFT, skirt=0.006, paint="suit", mirror=True, density=0.6, grid=0.024)
    plate(body, AROUND, [bk(562, 1118), bk(612, 1096, 1), bk(668, 1078), bk(716, 1098, 1), bk(722, 1165, 1), bk(700, 1228, 1), bk(645, 1256, 1), bk(590, 1240, 1), bk(560, 1190)],
          bend, crown=0.010, crown_width=0.05, **m)
    plate(body, THIGH_D.turn(-90), [bk(628, 1290), bk(660, 1280, 1), bk(700, 1255), bk(706, 1330, 1), bk(668, 1405, 1), bk(634, 1420)], bend, crown=0.004, **m)
    for elbow, wrist, mirror in ((ELBOW, WRIST, False), (ELBOW_L, WRIST_L, "only")):
        arm = blend(0.02, limb(SHOULDER, elbow, 0.052, 0.040), limb(elbow, wrist, 0.041, 0.028), egg(reach(SHOULDER, elbow - SHOULDER, 0.125), (0.050,) * 3))
        lo = np.min([SHOULDER, elbow, wrist], 0) - 0.09
        hi = np.max([SHOULDER, elbow, wrist], 0) + 0.09
        joints = dict(JOINTS, elbow=elbow, wrist=wrist)
        skin(arm, lo, hi, 0.0205, weigh("clavicle", "upper_arm", "forearm", "hand", joints=joints), mirror=mirror)


JOINTS = dict(shoulder=SHOULDER, elbow=ELBOW, wrist=WRIST, hip=HIP, knee=KNEE, ankle=ANKLE, ball=BALL)


def weigh(*bones, joints=JOINTS):
    """A function from points to smooth bone weights: by distance to a rough skeleton of thick lines."""
    j = joints
    middle = dict(hips=((-0.07, 0.05, 0.0), (0.07, 0.05, 0.0), 0.090), spine=((0, 0.05, 0.10), (0, 0.05, 0.20), 0.100),
                  chest=((-0.08, 0, 0.36), (0.08, 0, 0.36), 0.120), neck=((0, 0.01, 0.54), (0, 0.035, 0.62), 0.060),
                  head=((0, 0.05, 0.70), (0, 0.06, 0.80), 0.080))
    sides = dict(clavicle=((0.16, 0, 0.44), (0.27, 0, 0.41), 0.070), upper_arm=(j["shoulder"], j["elbow"], 0.050),
                 forearm=(j["elbow"], j["wrist"], 0.040), hand=(j["wrist"], j["wrist"] + (j["wrist"] - j["elbow"]), 0.030),
                 thigh=(j["hip"] - [0, 0, 0.02], j["knee"], 0.070), shin=(j["knee"], j["ankle"], 0.050), foot=(j["ankle"], j["ball"], 0.040))
    lines = []
    for b in bones:
        if b in middle:
            lines.append((b, *middle[b]))
        else:
            a, e, r = (np.array(x) for x in sides[b])
            lines += [(b + ".R", a, e, r), (b + ".L", a * [-1, 1, 1], e * [-1, 1, 1], r)]

    def f(p):
        d = np.stack([limb(a, e, r, r)(p) for _, a, e, r in lines], 1)
        w = np.exp(-(d - d.min(1, keepdims=True)) / 0.012)
        w[w < 0.04] = 0
        w[w < np.sort(w, 1)[:, -4][:, None]] = 0  # the game engine blends four bones
        w /= w.sum(1, keepdims=True)
        return [{lines[i][0]: float(r[i]) for i in np.flatnonzero(r)} for r in w]

    return f


# =================================================================================================
# 5. Rig and clips
# =================================================================================================
def bones():
    """name: (parent, head, tail), the left side mirrored from the right."""
    s = lambda p: np.array(p, float)
    right = {
        "clavicle.R": ("chest", s((0.05, 0.0, 0.47)), SHOULDER), "upper_arm.R": ("clavicle.R", SHOULDER, ELBOW),
        "forearm.R": ("upper_arm.R", ELBOW, WRIST), "hand.R": ("forearm.R", WRIST, WRIST + [0, 0.12, -0.012]),
        "thigh.R": ("hips", HIP, KNEE), "shin.R": ("thigh.R", KNEE, ANKLE), "calf_fin.R": ("shin.R", s((0.158, -0.080, -0.56)), s((0.158, -0.16, -0.68))),
        "foot.R": ("shin.R", ANKLE, BALL), "foot_fin.R": ("foot.R", BALL, TOE),
    }
    left = dict(right)
    left["upper_arm.R"] = ("clavicle.R", SHOULDER, ELBOW_L)
    left["forearm.R"] = ("upper_arm.R", ELBOW_L, WRIST_L)
    left["hand.R"] = ("forearm.R", WRIST_L, reach(WRIST_L, HAND_L, 0.12))
    out = {
        "root": (None, s((0, 0, 0)), s((0, 0.12, 0))), "hips": ("root", s((0, 0.05, 0.0)), s((0, 0.05, 0.09))),
        "spine": ("hips", s((0, 0.05, 0.09)), s((0, 0.04, 0.24))), "chest": ("spine", s((0, 0.04, 0.24)), s((0, 0.0, 0.50))),
        "neck": ("chest", s((0, 0.0, 0.52)), s((0, 0.03, 0.62))), "head": ("neck", s((0, 0.03, 0.62)), s((0, 0.05, 0.84))),
        "back_fin": ("chest", s((0, -0.12, 0.56)), s((0, -0.23, 0.60))),
    }
    out.update(right)
    flip = np.array([-1, 1, 1])
    for name, (parent, a, b) in left.items():
        out[other_side(name)] = (other_side(parent), a * flip, b * flip)
    return out


def swing(x=0.0, y=0.0, z=0.0):
    """A rotation in body axes, degrees. +x lifts what hangs down to the front, +y swings it to the
    character's left, +z turns what points ahead to the left."""
    return Matrix(rotation(x, y, z))


def wave(t, cycles=1, lag=0.0):
    return math.sin(2 * math.pi * (cycles * t - lag))


def sided(right, left):
    """Two poses for the same bones, right and left: {bone: (x, y, z)}, y and z given as on the right side."""
    out = {k + ".R": v for k, v in right.items()}
    out.update({k + ".L": (v[0], -v[1], -v[2]) for k, v in left.items()})
    return out


def leg(thigh, knee, foot, out=0.0, turn=0.0, flap=0.0, trail=0.0):
    """thigh: degrees forward. knee: degrees bent. foot: degrees the toes point. out: degrees outward."""
    return dict(thigh=(thigh, -out, turn), shin=(-knee, 0, 0), foot=(-foot, 0, 0), foot_fin=(flap, 0, 0), calf_fin=(trail, 0, 0))


def left_arm(raise_, out, elbow, hand=0.0, turn=0.0):
    return {"upper_arm.L": (raise_, out, turn), "forearm.L": (elbow, 0, 0), "hand.L": (hand, 0, 0)}


def idle(t):
    b, s = wave(t), wave(t, 1, 0.2)
    legs = sided(leg(-6 + 5 * s, 20 - 6 * s, 26 + 5 * b, 4, flap=8 * wave(t, 1, 0.45), trail=5 * s),
                 leg(4 - 5 * s, 34 + 7 * s, 30 - 5 * b, 5, flap=8 * wave(t, 1, 0.95), trail=-5 * s))
    return {**legs, "hips": (-4 + 1.2 * s, 0.8 * s, 0), "spine": (2 + 1.0 * b, 0, 0), "chest": (1 + 1.8 * b, -0.8 * s, 0), "head": (1 - 2.0 * b, 0, 1.5 * s),
            "clavicle.L": (0, 2.5 * b, 0), "back_fin": (0, 0, 7 * s), **left_arm(-4 + 5 * s, 10 + 5 * b, 18 + 6 * s, 6 * b, 0)}


def swim_forward(t):
    k = wave(t)
    legs = sided(leg(-31 + 17 * k, 14 + 14 * wave(t, 1, 0.22), 38 + 9 * wave(t, 1, 0.3), 1, flap=20 * wave(t, 1, 0.35), trail=8 * k),
                 leg(-31 - 17 * k, 14 - 14 * wave(t, 1, 0.22), 38 - 9 * wave(t, 1, 0.3), 1, flap=-20 * wave(t, 1, 0.35), trail=-8 * k))
    return {**legs, "hips": (-13, 2.5 * k, 3.5 * k), "spine": (7, -1 * k, -2 * k), "chest": (4, -1.5 * k, -2.5 * k), "neck": (3, 0, 0), "head": (5, 0, 1.0 * k),
            "back_fin": (0, 0, 9 * wave(t, 1, 0.2)), **left_arm(-38 + 7 * k, 9, 12 - 5 * k, -14)}


def swim_back(t):
    k = wave(t)
    legs = sided(leg(40 + 16 * k, 58 - 22 * wave(t, 1, 0.2), 12 - 14 * k, 9, flap=-18 * wave(t, 1, 0.3), trail=6 * k),
                 leg(40 - 16 * k, 58 + 22 * wave(t, 1, 0.2), 12 + 14 * k, 9, flap=18 * wave(t, 1, 0.3), trail=-6 * k))
    return {**legs, "hips": (12, 0, 3 * k), "spine": (-7, 0, -1.5 * k), "chest": (-4, 0, -1.5 * k), "head": (-3, 0, 0),
            "back_fin": (0, 0, 7 * wave(t, 1, 0.2)), **left_arm(42 + 12 * k, 24 + 8 * wave(t, 1, 0.25), 38 - 12 * k, 10 * k)}


def sideways(t, way):
    """way: +1 to the right, -1 to the left. The legs trail the other way in a scissor kick."""
    k = wave(t)
    near, far = leg(-12 + 24 * k, 26 - 14 * wave(t, 1, 0.2), 34, 0, flap=16 * wave(t, 1, 0.3)), leg(-12 - 24 * k, 26 + 14 * wave(t, 1, 0.2), 34, 0, flap=-16 * wave(t, 1, 0.3))
    legs = sided(near, far)
    for bone, extra in (("thigh.R", 12), ("thigh.L", 12), ("shin.R", 9), ("shin.L", 9), ("foot.R", 6), ("foot.L", 6)):
        x, y, z = legs[bone]
        legs[bone] = (x, y + way * extra, z)
    arm = left_arm(-10 + 6 * k, 34 + 8 * wave(t, 1, 0.25), 16, 6 * k) if way > 0 else left_arm(14 + 8 * k, 4, 30 + 8 * k, 0)
    return {**legs, "hips": (-5, way * 12, 4 * k), "spine": (2, -way * 6, -2 * k), "chest": (2, -way * 5, -2 * k), "head": (1, -way * 3, 0),
            "back_fin": (0, 0, way * 10 + 5 * k), **arm}


def swim_right(t):
    return sideways(t, 1)


def swim_left(t):
    return sideways(t, -1)


def swim_up(t):
    """A dolphin kick: legs together, one long wave from the chest to the fins, the left arm reaching up."""
    a, b, c, d = (wave(t, 1, lag) for lag in (0, 0.12, 0.26, 0.42))
    one = leg(4 + 20 * b, 24 - 22 * c, 46 + 10 * c, -5.5, flap=28 * d, trail=10 * c)
    return {**sided(one, one), "hips": (-2 + 6 * a, 0, 0), "spine": (1 - 4 * a, 0, 0), "chest": (1 - 3 * a, 0, 0), "neck": (5, 0, 0), "head": (11 + 2 * a, 0, 0),
            "back_fin": (0, 0, 4 * a), **left_arm(150 + 9 * b, 10, 14 + 8 * b, -8 + 10 * c)}


def swim_down(t):
    """Knees drawn up and wide, the fins push upward together."""
    a, b = wave(t), wave(t, 1, 0.2)
    one = leg(62 + 14 * a, 98 + 16 * b, 14 - 18 * b, 24 + 6 * a, -8, flap=-20 * wave(t, 1, 0.32), trail=6 * b)
    return {**sided(one, one), "hips": (4 - 3 * a, 0, 0), "spine": (-4 + 1.5 * a, 0, 0), "chest": (-3 + 1.5 * a, 0, 0), "head": (-8, 0, 0),
            "back_fin": (0, 0, 5 * a), **left_arm(18 + 8 * a, 34 + 9 * b, 30, 14 * b)}


def dash(t):
    """Stretched flat behind the gun: a short hard flutter kick, the left arm pressed along the body."""
    k, late, fin_ = wave(t), wave(t, 1, 0.16), wave(t, 1, 0.34)
    one = lambda s: leg(-32 + 11 * s * k, 9 - 8 * s * late, 50 + 5 * s * late, -5.5, flap=20 * s * fin_, trail=9 * s * late)
    return {**sided(one(1), one(-1)), "hips": (-13, 4 * k, 0), "spine": (7, -2 * k, 0), "chest": (3, -2 * k, 0), "neck": (4, 0, 0), "head": (8, 0, 0),
            "back_fin": (0, 0, 9 * late), **left_arm(-62 + 3 * k, -3, 2 + 2 * late, -14)}


CLIPS = [(idle, 90), (swim_forward, 30), (swim_back, 30), (swim_left, 30), (swim_right, 30), (swim_up, 30), (swim_down, 30), (dash, 12)]


def make_rig(skeleton):
    data = bpy.data.armatures.new("Knight")
    rig = bpy.data.objects.new("LeukocyteKnight", data)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (parent, head, tail) in skeleton.items():
        b = data.edit_bones.new(name)
        b.head, b.tail = head, tail
        b.align_roll(Vector((0, 0, 1)) if abs((tail - head)[2]) < np.linalg.norm(tail - head) * 0.8 else Vector((0, -1, 0)))
        b.parent = data.edit_bones[parent] if parent else None
    bpy.ops.object.mode_set(mode="POSE")
    for b in rig.pose.bones:
        b.rotation_mode = "QUATERNION"
    return rig


def joint_after(skeleton, pose, bone):
    """Where a bone's head goes under a pose, by walking its chain from the root."""
    chain = [bone]
    while skeleton[chain[-1]][0]:
        chain.append(skeleton[chain[-1]][0])
    at, turn = skeleton[chain[-1]][1], np.eye(3)
    for parent, child in zip(chain[::-1], chain[::-1][1:]):
        turn = turn @ np.array(swing(*pose.get(parent, (0, 0, 0))))
        at = at + turn @ (skeleton[child][1] - skeleton[parent][1])
    return at


def make_clips(rig, skeleton):
    """Keys every bone but the right arm on every frame. The hips shift so the right shoulder,
    where the weapon arm turns, never moves."""
    aimed = {"upper_arm.R", "forearm.R", "hand.R"}
    rig.animation_data_create()
    for clip, frames in CLIPS:
        action = bpy.data.actions.new(clip.__name__ + "-loop")
        action.use_fake_user = True
        rig.animation_data.action = action
        last = {}
        for f in range(frames + 1):
            pose = clip((f % frames) / frames)
            for b in rig.pose.bones:
                if b.name in aimed:
                    continue
                rest = b.bone.matrix_local.to_3x3()
                q = (rest.inverted() @ swing(*pose.get(b.name, (0, 0, 0))) @ rest).to_quaternion()
                if b.name in last and q.dot(last[b.name]) < 0:
                    q.negate()
                last[b.name] = b.rotation_quaternion = q
                b.keyframe_insert("rotation_quaternion", frame=f)
                if b.name == "hips":
                    b.location = rest.inverted() @ Vector(SHOULDER - joint_after(skeleton, pose, "upper_arm.R"))
                    b.keyframe_insert("location", frame=f)
    rig.animation_data.action = bpy.data.actions["idle-loop"]


# =================================================================================================
# Putting it together
# =================================================================================================
def make_mesh(rig):
    """One skinned mesh: joins the pieces, drops suit that no one can see, shades the recesses."""
    verts = np.concatenate(MODEL.verts)
    material = np.array(MODEL.face_material)
    uv = []
    for patch, m, q in MODEL.uvs:
        if patch is None:
            uv.append(np.tile([(m * 32 + 16) / ATLAS, (ATLAS - 16) / ATLAS], (len(q), 1)))
        else:
            uv.append((np.array(patch.at) + (q - patch.lo) * patch.scale) / ATLAS)
    uv = np.concatenate(uv)

    solid = [f for f, m in zip(MODEL.faces, material) if m != FIN]
    solid_material = material[material != FIN]
    tree = BVHTree.FromPolygons([Vector(v) for v in verts], solid)
    keep = visible_faces(verts, material, tree, solid_material)
    faces = [f for f, k in zip(MODEL.faces, keep) if k]

    mesh = bpy.data.meshes.new("LeukocyteKnight")
    mesh.from_pydata([Vector(v) for v in verts], [], faces)
    mesh.polygons.foreach_set("material_index", material[keep])
    layer = mesh.uv_layers.new(name="UVMap")
    loops = np.zeros(len(mesh.loops), int)
    mesh.loops.foreach_get("vertex_index", loops)
    layer.uv.foreach_set("vector", uv[loops].ravel().astype(np.float32))
    obj = bpy.data.objects.new("LeukocyteKnight", mesh)
    obj.name = "Body"
    bpy.context.scene.collection.objects.link(obj)
    groups = {b: obj.vertex_groups.new(name=b) for b in rig.data.bones.keys()}
    for i, ws in enumerate(MODEL.weights):
        for b, w in ws.items():
            groups[b].add([i], w, "REPLACE")

    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.delete_loose()
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.mesh.quads_convert_to_tris()
    bpy.ops.object.mode_set(mode="OBJECT")
    mesh.polygons.foreach_set("use_smooth", np.ones(len(mesh.polygons), bool))
    mesh.set_sharp_from_angle(angle=math.radians(38))
    smooth = obj.modifiers.new("Normals", "WEIGHTED_NORMAL")
    smooth.keep_sharp, smooth.weight = True, 60
    bpy.ops.object.modifier_apply(modifier=smooth.name)
    shade_recesses(mesh, tree)
    obj.parent = rig
    obj.modifiers.new("Armature", "ARMATURE").object = rig
    return obj


def visible_faces(verts, material, tree, solid_material):
    """False for undersuit faces that lie well under a plate."""
    n = np.zeros_like(verts)
    for f, m in zip(MODEL.faces, material):
        if m == SUIT:
            a = np.cross(verts[f[1]] - verts[f[0]], verts[f[2]] - verts[f[0]])
            n[list(f)] += a
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    under = np.zeros(len(verts), bool)
    for i in np.unique([i for f, m in zip(MODEL.faces, material) if m == SUIT for i in f]):
        _, hit_n, face, _ = tree.ray_cast(Vector(verts[i] + n[i] * 0.0008), Vector(n[i]), 0.05)
        under[i] = face is not None and solid_material[face] == ARMOUR and hit_n.dot(Vector(n[i])) > 0
    open_ = np.zeros(len(verts), bool)  # next to a visible point: kept, so no gap opens when joints bend
    for _ in range(2):
        for f, m in zip(MODEL.faces, material):
            if m == SUIT and not all(under[i] for i in f):
                open_[list(f)] = True
        under &= ~open_
    return np.array([m != SUIT or not all(under[i] for i in f) for f, m in zip(MODEL.faces, material)])


def shade_recesses(mesh, tree):
    """Darkens points with little open space in front of them, as vertex colours."""
    rays = RNG.normal(size=(28, 3))
    rays /= np.linalg.norm(rays, axis=1, keepdims=True)
    normals = np.zeros(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("normal", normals)
    normals = normals.reshape(-1, 3)
    shade = np.ones(len(mesh.vertices))
    for v in mesh.vertices:
        n = normals[v.index]
        d = rays + n * 1.02  # cosine-spread around the normal
        d /= np.linalg.norm(d, axis=1, keepdims=True)
        start = v.co + Vector(n * 0.0015)
        hit = 0.0
        for r in d:
            _, _, face, dist = tree.ray_cast(start, Vector(r), 0.10)
            hit += 0 if face is None else 1 - 0.6 * dist / 0.10
        shade[v.index] = 1 - hit / len(d)
    shade = np.clip(0.42 + 0.66 * shade, 0, 1)[:, None]
    tint = shade ** np.array([1.08, 1.0, 0.93])  # recesses go cooler
    layer = mesh.color_attributes.new("Shade", "FLOAT_COLOR", "POINT")
    layer.data.foreach_set("color", np.hstack([tint, np.ones((len(tint), 1))]).ravel().astype(np.float32))
    mesh.color_attributes.active_color = layer
    mesh.color_attributes.render_color_index = 0


def image(name, pixels, colour):
    img = bpy.data.images.new(name, ATLAS, ATLAS, alpha=False, is_data=not colour)
    rgba = np.ones((ATLAS, ATLAS, 4), np.float32)
    rgba[..., :3] = pixels
    img.pixels.foreach_set(rgba.ravel())
    img.pack()
    return img


def make_materials(mesh):
    colour, emission, normal = paint_atlas(MODEL.patches)
    images = image("colour", colour, True), image("glow", emission, True), image("normal", normal, False)
    for name, _, metallic, rough, alpha, strength in MATERIALS:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nodes, links = m.node_tree.nodes, m.node_tree.links
        bsdf = nodes["Principled BSDF"]
        bsdf.inputs["Metallic"].default_value, bsdf.inputs["Roughness"].default_value = metallic, rough
        bsdf.inputs["Alpha"].default_value = alpha
        m.use_backface_culling = True

        def texture(img):
            t = nodes.new("ShaderNodeTexImage")
            t.image = img
            return t.outputs["Color"]

        shade = nodes.new("ShaderNodeVertexColor")
        shade.layer_name = "Shade"
        mix = nodes.new("ShaderNodeMix")
        mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
        mix.inputs[0].default_value = 1.0
        links.new(texture(images[0]), mix.inputs[6])
        links.new(shade.outputs["Color"], mix.inputs[7])
        links.new(mix.outputs[2], bsdf.inputs["Base Color"])
        if strength:
            links.new(texture(images[1]), bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = strength
        if name == "ivory_armour":
            bump = nodes.new("ShaderNodeNormalMap")
            links.new(texture(images[2]), bump.inputs["Color"])
            links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
        mesh.materials.append(m)


def report(obj, skeleton):
    n = len(obj.data.vertices)
    p = np.zeros(n * 3)
    obj.data.vertices.foreach_get("co", p)
    p = p.reshape(-1, 3)
    aimed = {obj.vertex_groups[b].index for b in ("upper_arm.R", "forearm.R", "hand.R")}
    rest = np.array([not any(g.group in aimed for g in v.groups) for v in obj.data.vertices])
    print(f"triangles {len(obj.data.polygons)}  vertices {n}  materials {len(obj.data.materials)}  bones {len(skeleton)}")
    print("bounds, all          ", p.min(0).round(4), p.max(0).round(4))
    print("bounds, no right arm ", p[rest].min(0).round(4), p[rest].max(0).round(4))
    print("muzzle (furthest ahead)", p[p[:, 1].argmax()].round(4), " shoulder", skeleton["upper_arm.R"][1])


def main():
    out = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else OUT
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    for build in (build_back, build_waist, build_chest, build_head, build_arms, build_hands, build_blaster, build_legs, build_feet, build_undersuit):
        start = MODEL.count, len(MODEL.faces)
        build()
        print(f"{build.__name__:18} faces {len(MODEL.faces) - start[1]}")
    print(f"texture {pack(MODEL.patches):.0f} px/m")
    skeleton = bones()
    rig = make_rig(skeleton)
    obj = make_mesh(rig)
    make_materials(obj.data)
    make_clips(rig, skeleton)
    report(obj, skeleton)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animation_mode="ACTIONS", export_force_sampling=True,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_def_bones=False, export_image_format="AUTO", export_yup=True,
                              export_optimize_animation_size=True, export_optimize_animation_keep_anim_armature=False)
    print("wrote", out, os.path.getsize(out) // 1024, "KiB")


if __name__ == "__main__":
    main()
