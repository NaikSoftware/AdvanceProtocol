#!/usr/bin/env python3
"""Offline River landscape, spline and instance exporter. Internal XY in tiles, Z in cm."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT.parent / 'spec'
TILE, N = 800, 1009
LO, HI, SOUTH = -12.5, 37.5, 33.5
PPT = (N - 1) / (HI - LO)
V = np.linspace(LO, HI, N)
X, Y = np.meshgrid(V, V)
ROAD, FIELD, FOREST, HILL, MARSH, WATER, BUILDING, RUBBLE, BRIDGE, BROKEN = range(10)
DIRS = [(0, -1), (1, 0), (0, 1), (-1, 0)]
SURF = ['asphalt', 'dirt', 'cobble']
WIDTH = [460, 270, 360]
LAYERS = ['Meadow', 'Ploughed', 'ForestFloor', 'Hill', 'Marsh', 'RoadAsphalt',
          'RoadDirt', 'RiverBank', 'RiverBed', 'Rubble', 'Yard', 'RoadCobble']
COLORS = ['#949652', '#684630', '#435439', '#b1ad60', '#758674', '#484948',
          '#ba9469', '#916f51', '#235665', '#746759', '#a88a59', '#8f8980']
DOC = ('Unreal cm, +X east, +Y south, Z up. Board tile centres (x,y) map to (800x,800y). ')
# glTF W/H/L extents in tile units, from the spec asset inventory.
BOXES = {
    'assets/props/bridge_river_centre.glb': [0.98, 0.468, 3.3],
    'assets/props/bridge_river_east.glb': [0.98, 0.24, 2],
    'assets/props/bridge_river_west.glb': [0.98, 0.637, 2],
    'assets/props/f8_shed.glb': [0.956, 0.475, 0.631],
    'assets/props/f8_shed_brick.glb': [0.7, 0.425, 0.525],
    'assets/props/f8_shed_lean.glb': [0.625, 0.395, 0.481],
    'assets/props/forest/forest_broadleaf_late.glb': [1.113, 1.613, 1.197],
    'assets/props/forest/forest_conifer.glb': [0.972, 1.61, 0.732],
    'assets/props/house_h5.glb': [0.938, 0.962, 0.759],
    'assets/props/house_h6.glb': [0.863, 1.32, 0.859],
    'assets/props/house_h7.glb': [0.913, 0.795, 0.869],
    'assets/props/house_h8.glb': [0.905, 0.725, 0.806],
    'assets/props/infra_fence_yard.glb': [1.0, 0.225, 0],
    'assets/props/infra_hay_round.glb': [0.15, 0.164, 0.169],
    'assets/props/infra_pole_concrete_10kv.glb': [0.237, 1.338, 0.03],
    'assets/props/ruin_h1.glb': [0.907, 0.346, 0.749],
    'assets/props/ruin_h3.glb': [0.731, 0.318, 0.831],
    'assets/props/ruin_half_house1.glb': [0.99, 0.975, 0.805],
    'assets/props/ruin_half_house1_b.glb': [0.981, 0.975, 0.808],
    'assets/props/ruin_half_shed.glb': [0.956, 0.476, 0.931],
    'assets/props/vegetation/bank_veg_late.glb': [0.57, 0.497, 0.62],
    'assets/props/vegetation/meadow_veg_late.glb': [1.345, 1.596, 1.319],
    'assets/props/vegetation/yard_veg_late.glb': [1.476, 1.565, 1.478],
    'assets/units/set1/armoured_car.glb': [0.33, 0.322, 0.828],
    'assets/units/set1/assault_soldier.glb': [0.11, 0.298, 0.103],
    'assets/units/set1/engineer_vehicle.glb': [0.518, 0.424, 1.17],
    'assets/units/set1/field_gun.glb': [0.498, 0.401, 0.716],
    'assets/units/set1/medium_tank.glb': [0.426, 0.315, 1.013],
    'assets/units/set1/rifle_soldier.glb': [0.092, 0.225, 0.087],
    'assets/units/set2/armoured_car.glb': [0.33, 0.385, 0.828],
    'assets/units/set2/assault_soldier.glb': [0.112, 0.298, 0.098],
    'assets/units/set2/engineer_vehicle.glb': [0.576, 0.329, 1.524],
    'assets/units/set2/field_gun.glb': [0.486, 0.348, 0.793],
    'assets/units/set2/medium_tank.glb': [0.408, 0.307, 1.028],
    'assets/units/set2/rifle_soldier.glb': [0.083, 0.225, 0.083],
}

# House, facing, yard, gardens, shed. The fenced extensions retain their terrain.
PLOTS = [
    ((12, 6), 'E', [(11, 6), (12, 6), (11, 7), (12, 7)], [(11, 6)], (11, 7)),
    ((15, 6), 'W', [(15, 6), (15, 7)], [], (15, 7)),
    ((8, 4), 'N', [(7, 4), (8, 4)], [(7, 4)], None),
    ((12, 4), 'E', [(11, 4), (12, 4)], [(11, 4)], None),
    ((5, 7), 'W', [(5, 5), (5, 6), (5, 7)], [], None),
    ((10, 15), 'S', [(x, y) for x in (9, 10) for y in (13, 14, 15)], [(10, 14), (9, 14)], (9, 15)),
    ((15, 15), 'N', [(15, 15), (15, 16), (16, 16)], [(15, 16)], (16, 16)),
    ((22, 13), 'W', [(22, 13), (23, 13), (22, 14)], [(23, 13)], (22, 14)),
    ((12, 17), 'E', [(11, 17), (12, 17)], [(11, 17)], None)]
ORCHARDS = [(16, 6), (16, 7), (5, 8), (14, 15), (16, 17)]
ROUTES = [[(6, -13), (6, 3), (13, 3), (13, 5), (21, 5), (21, 18), (19, 18), (19, 34)],
          [(38, -.8), (33, -.8)], [(-13, 22.5), (-8, 22.5)]]


def export(path, doc, **data):
    body = json.dumps(dict(_doc=DOC + doc, **data), indent=2, allow_nan=False,
                      default=lambda x: x.tolist())
    path.write_text(body + '\n')
    return body


def smooth(a, b, x):
    f = np.clip((x-a)/(b-a), 0, 1)
    return f*f*(3-2*f)


def gaussian(a, sigma):
    n = math.ceil(3.5*sigma)
    k = np.exp(-.5*(np.arange(-n, n+1)/sigma)**2)
    k /= k.sum()
    return np.convolve(np.pad(a, n, mode='edge'), k, 'valid')


def blur(a, sigma):
    # Separable Gaussian via edge padded linear FFT convolution.
    s = PPT*sigma
    n = math.ceil(3.5*s)
    k = np.exp(-.5*(np.arange(-n, n+1)/s)**2)
    b = np.pad(a.astype(float), n, mode='edge')
    ft = np.fft.rfft(np.roll(np.pad(k/k.sum(), (0, len(b)-len(k))), -n))
    return np.fft.irfft2(np.fft.rfft2(b)*ft*ft[np.minimum(np.arange(len(b)),
                        len(b)-np.arange(len(b)))][:, None], s=b.shape)[n:-n, n:-n]


def wave(rng, s, wavelength):
    return sum(np.sin(s*(math.tau/wavelength)*f + rng.uniform(0, math.tau))*w
               for f, w in [(1, .63), (.72, .37)])


def noise(rng, wavelength):
    # Smooth lattice noise with independently phased knots.
    step = wavelength*.52
    n = math.ceil(50/step)+4
    grid = rng.uniform(-1, 1, (n, n))
    def axis():
        p = (V-LO)/step + rng.random()
        i = p.astype(int)
        return i, smooth(0, 1, p-i)
    i, u = axis()
    j, v = axis()
    rows = grid[:, i]*(1-u)+grid[:, i+1]*u
    return rows[j]*(1-v[:, None])+rows[j+1]*v[:, None]


def sample(a, x, y):
    u = np.clip((np.asarray(x)-LO)*PPT, 0, N-1)
    v = np.clip((np.asarray(y)-LO)*PPT, 0, N-1)
    i, j = np.minimum(u.astype(int), N-2), np.minimum(v.astype(int), N-2)
    u, v = u-i, v-j
    return (a[j, i]*(1-u)+a[j, i+1]*u)*(1-v)+(a[j+1, i]*(1-u)+a[j+1, i+1]*u)*v


def pixel(x):
    return round((x-LO)*PPT)


def lookup(a, x, y):
    return a[np.clip(np.floor(y-LO).astype(int), 0, 45), np.clip(np.floor(x-LO).astype(int), 0, 49)]


def at(a, p):
    return a[p[1]+12, p[0]+12]


def cells(mask):
    return np.argwhere(mask)[:, ::-1]-12


def neighbours(p):
    for a, b in DIRS:
        yield p[0]+a, p[1]+b


def components(points, diagonal=False):
    todo = set(map(tuple, points))
    while todo:
        group = [min(todo)]
        todo.remove(group[0])
        for x, y in group:
            adj = list(neighbours((x, y)))
            if diagonal:
                adj += [(x+i, y+j) for i in (-1, 1) for j in (-1, 1)]
            for q in adj:
                if q in todo:
                    group.append(q)
                    todo.remove(q)
        yield group


def arclength(p):
    return np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]


def resample(p, step):
    s = arclength(p)
    t = np.linspace(0, s[-1], max(2, round(s[-1]/step)+1))
    return np.column_stack([np.interp(t, s, a) for a in p.T])


def window(p, q, r):
    def span(a, b):
        return slice(max(0, pixel(min(a, b)-r)), min(N, pixel(max(a, b)+r)+1))
    return span(p[1], q[1]), span(p[0], q[0])


def capsule(x, y, p, q, r, h):
    """Minimise |P-A-t(B-A)| - r - t(h-r) exactly, including contained discs."""
    dx, dy = q-p
    u, v = x-p[0], y-p[1]
    length = math.hypot(dx, dy)
    dr = h-r
    if abs(dr) >= length:
        t = float(dr>0)
    else:
        # Stationary point in the tangent/normal frame, clamped to the segment.
        t = np.clip((u*dx+v*dy+abs(u*dy-v*dx)*dr/math.sqrt(length**2-dr**2))/length**2, 0, 1)
    return np.hypot(u-t*dx, v-t*dy)-r-t*dr, t


def water_distance(points, axis, radii):
    x, y = np.asarray(points).T
    d = np.full(np.shape(x), np.inf)
    for a, b, r, h in zip(axis, axis[1:], radii, radii[1:]):
        d = np.minimum(d, capsule(x, y, a, b, r, h)[0])
    return d


def read_map():
    data = json.loads((SPEC/'river.json').read_text())
    def grid(name):
        a = np.array(data['outer'][name+'_ids'])
        a[12:34, 12:38] = data[name+'_ids']
        assert a.max()<255
        return a
    kind, surf = grid('tiles'), grid('surface')
    bridges = []
    for b in data['bridges']+data['ring_bridges']:
        x, y = b['cells'][0]
        n = len(b['cells'])
        surf[y+12:y+12+n, x+12] = at(surf, (x, y-1))
        bridges.append((x, y+(n-1)/2, n))
    return data, kind, surf, bridges


def course(kind, bridges, rng):
    wet = np.isin(kind, [WATER, BRIDGE, BROKEN])
    assert len(list(components(cells(wet), True)))==1, 'Disconnected river'
    # This map has exactly one contiguous interval in each column.
    rows = [np.flatnonzero(col)-12 for col in wet.T]
    assert all(len(r) and np.all(np.diff(r)==1) for r in rows)
    mids = [r.mean() for r in rows]
    raw = np.column_stack((np.arange(-12, 38), mids))
    p = resample(np.vstack(([LO, mids[0]], raw, [HI, mids[-1]])), .35)
    x = p[:, 0]
    s = arclength(p)
    y = gaussian(p[:, 1], 1.2/.35)+.35*wave(rng, s, 4.5)+.10*wave(rng, s, 2.6)
    # Softly constrain wander to the medial band, then project away from land.
    middle = np.interp(x, raw[:, 0], mids)
    y = middle + .29*np.tanh((y-middle)/.29)
    for cx, cy, n in bridges:
        y = cy+(y-cy)*smooth(.60, 1.52, abs(x-cx))
    land = cells(~wet)
    land = land[(land[:, 1]>=3)&(land[:, 1]<=18)]
    dx2 = (x[:, None]-land[:, 0])**2
    for _ in range(10):
        off = y[:, None]-land[:, 1]
        d = np.sqrt(dx2+off**2)
        delta = (np.maximum(1.15-d, 0)*np.sign(off)).sum(axis=1)
        y = .65*y+.35*gaussian(y, .95)+.42*delta
        for cx, cy, n in bridges:
            y[abs(x-cx)<=.61] = cy
        y[0], y[-1] = mids[0], mids[-1]
    # Include pin boundaries exactly, even where the sample phase misses them.
    pins = [cx+t for cx, _, _ in bridges for t in (-.6, .6)]
    xx = sorted([a for a in x if min(abs(a-b) for b in pins)>.13]+pins)
    y = np.interp(xx, x, y)
    x = np.array(xx)
    for cx, cy, n in bridges:
        y[abs(x-cx)<.601] = cy
    # Pull the best supporting knot towards marginal water cells. The derivative
    # includes the change in usable radius as the knot moves away from land.
    wet_points = cells(kind==WATER)
    pinned = np.zeros(len(x), bool)
    for cx, cy, n in bridges:
        pinned |= abs(x-cx)<.601
    pinned[[0, -1]] = True
    local = land[(land[:, 1]>=5)&(land[:, 1]<=16)]
    for _ in range(24):
        dist = np.hypot(x[:, None]-local[:, 0], y[:, None]-local[:, 1])
        nearest = np.argmin(dist, axis=1)
        cap = np.minimum(1.22, dist.min(axis=1)-.35)
        grad = (y-local[nearest, 1])/(cap+.35)*(cap<1.22)
        for cx, cy, n in bridges:
            gap = np.maximum(abs(x-cx)-.5, 0)
            dy = np.maximum(n/2-abs(y-cy), 0)
            bound = np.hypot(gap, dy)-.155
            grad = np.where(bound-.03<cap, -np.sign(y-cy)*dy/np.maximum(bound+.155, .01), grad)
            cap = np.minimum(cap, bound-.03)
        dist = np.hypot(x-wet_points[:, 0, None], y-wet_points[:, 1, None])
        miss = dist-cap
        j = np.argmin(miss, axis=1)
        force = (wet_points[:, 1]-y[j])/np.maximum(dist.min(axis=1), .3)+grad[j]
        push = np.bincount(j, force*np.clip(miss.min(axis=1)+.045, 0, .17), minlength=len(y))
        change = .24*gaussian(push, .65)+.15*(gaussian(y, .85)-y)
        y[~pinned] += change[~pinned]
    # A single gradient can stall between two equally near obstacles. Test
    # smooth local displacements against all affected centres before accepting.
    for _ in range(3):
        for wx, wy in wet_points:
            idx = np.flatnonzero(abs(x-wx)<2.9)
            if np.min(np.hypot(x[idx]-wx, y[idx]-wy)-cap[idx])<-.03:
                continue
            targets = wet_points[abs(wet_points[:, 0]-wx)<=1.55]
            xx = x[idx]
            profiles = np.exp(-.5*((xx-wx-np.arange(-.45, .46, .15)[:, None])/.48)**2)
            shifts = (np.arange(-.44, .45, .04)[:, None, None]*profiles).reshape(-1, len(idx))
            candidates = y[idx]+shifts*(~pinned[idx])
            sites = local[abs(local[:, 0]-wx)<4.5]
            bound = np.full_like(candidates, 1.22)
            for lx, ly in sites:
                bound = np.minimum(bound, np.hypot(xx-lx, candidates-ly)-.35)
            for cx, cy, n in bridges:
                gap = np.maximum(abs(xx-cx)-.5, 0)
                dy = np.maximum(n/2-abs(candidates-cy), 0)
                bound = np.minimum(bound, np.hypot(gap, dy)-.185)
            cost = .006*np.sum((candidates-y[idx])**2, axis=1)
            cost += .035*np.sum(np.diff(candidates, n=2, axis=1)**2, axis=1)
            cost += np.sum(np.maximum(.60-bound, 0)**2, axis=1)
            for tx, ty in targets:
                uncovered = (np.hypot(xx-tx, candidates-ty)-bound).min(axis=1)
                cost += np.maximum(uncovered+.035, 0)**2
            best = cost.argmin()
            y[idx], cap[idx] = candidates[best], bound[best]
    axis = np.column_stack((x, y))
    s = arclength(axis)
    target = .98+.30*wave(rng, s, 4.5)+.12*wave(rng, s, 2)+.12*wave(rng, s, 3.1)+.08*wave(rng, s, 1.55)
    # Width floor near the outermost wet centres, so wide reaches stay covered.
    wide = np.interp(x, raw[:, 0], [len(r)-2 for r in rows])
    target = np.maximum(target, .68+.47*wide)
    # Linear interpolation error of distance to a convex obstacle is bounded
    # by L²/(8*d_min) along a segment of length L. Reserve this at each knot.
    lengths = np.diff(s)
    reserve = np.maximum(np.r_[lengths, 0], np.r_[0, lengths])**2/(8*.67)
    limit = np.hypot(x[:, None]-land[:, 0], y[:, None]-land[:, 1]).min(axis=1)-.32
    for cx, cy, n in bridges:
        gap = np.maximum(abs(x-cx)-.5, 0)
        dy = np.maximum(n/2-abs(y-cy), 0)
        limit = np.minimum(limit, np.hypot(gap, dy)-.155)
    limit -= reserve
    r = np.minimum(limit, target)
    r = np.minimum(limit, np.maximum(.56, gaussian(r, .90)))
    for point in cells(kind==WATER):
        dist = np.linalg.norm(axis-point, axis=1)
        if np.min(dist-r)>-.055:
            j = np.argmin(dist-limit)
            r = np.maximum(r, np.minimum(limit, min(limit[j], dist[j]+.08)-.36*abs(s-s[j])))
    r = np.minimum(r, 1.45*np.median(r))
    assert r.min()>.40, 'Collapsed water width'
    extra = np.arange(1, 4)*.5
    axis = np.column_stack((np.r_[LO-extra[::-1], x, HI+extra], np.pad(y, 3, mode='edge')))
    return axis, np.pad(r, 3, mode='edge')


def catmull(points, steps=64):
    """Uniform Catmull-Rom with one-sided endpoint tangents, in cm."""
    p = np.array([[v['x_cm'], v['y_cm'], v['half_left_cm']] for v in points])
    assert all(v['half_left_cm']==v['half_right_cm'] for v in points)
    m = np.gradient(p, axis=0)
    delta = np.diff(p, axis=0)
    a = m[:-1]+m[1:]-2*delta
    b = 3*delta-2*m[:-1]-m[1:]
    t = np.arange(steps)[None, :, None]/steps
    curve = ((a[:, None]*t+b[:, None])*t+m[:-1, None])*t+p[:-1, None]
    # Linear chord error <= max |P''| dt²/8. P'' is affine on each span.
    bound = np.maximum(abs(2*b), abs(6*a+2*b))/(8*steps**2)
    return np.vstack((curve.reshape(-1, 3), p[-1])), bound


def spline_errors(curve, bound, axis, r):
    # At equal X the vertical difference bounds geometric distance both ways.
    # Between consecutive knots of the merged polylines it is affine.
    x, y = axis.T*TILE
    u, v, h = curve.T
    spans = len(bound)
    steps = (len(u)-1)//spans
    indices = np.arange(len(u)-1)//steps
    errors = np.zeros((spans, 2))
    for j, (dense, sparse) in enumerate(((y, v), (r*TILE, h))):
        diff = abs(sparse-np.interp(u, x, dense))
        np.maximum.at(errors[:, j], indices, np.maximum(diff[:-1], diff[1:]))
        if np.all(np.diff(u)>0):
            np.maximum.at(errors[:, j], np.searchsorted(u[steps::steps], x, side='left'),
                          abs(dense-np.interp(x, u, sparse)))
        errors[:, j] += bound[:, j+1]+bound[:, 0]*max(abs(np.diff(dense)/np.diff(x)))
    errors[indices[np.diff(u)<=0]] = np.inf
    return errors


def refine_spline(points, selected, axis, r):
    controls = [points[i] for i in selected]
    stations = np.array([p['s_cm'] for p in points])
    for _ in range(16):
        curve, bound = catmull(controls)
        errors = spline_errors(curve, bound, axis, r)
        # Resolve width changes too, especially where land pinches the river.
        bad = np.flatnonzero((errors[:, 0]>19) | (errors[:, 1]>25))
        if not len(bad):
            return controls
        # Split neighbours with short spans to avoid disproportionate tangents.
        split = set(bad)
        for i in bad:
            if not np.any((stations>controls[i]['s_cm']) & (stations<controls[i+1]['s_cm'])):
                split.update(j for j in (i-1, i+1) if 0<=j<len(controls)-1)
        for i in sorted(split, reverse=True):
            left, right = controls[i:i+2]
            mid = (left['s_cm']+right['s_cm'])/2
            candidates = np.flatnonzero((stations>left['s_cm']) & (stations<right['s_cm']))
            if len(candidates):
                point = points[candidates[abs(stations[candidates]-mid).argmin()]]
            else:
                # Even adjacent dense knots can overshoot at a sharp turn.
                point = {k:(left[k]+right[k])/2 for k in left}
            controls.insert(i+1, point)
    raise ValueError('Sparse spline refinement did not converge')


def river_fields(axis, r, base, bridges, rng):
    s = arclength(axis)
    x, y = axis.T
    angle = np.unwrap(np.arctan2(np.gradient(y, s), np.gradient(x, s)))
    bend = gaussian(np.gradient(angle, s), 1.15)
    bank = gaussian(sample(base, x, y), 8)
    # Impose a gentle downstream grade even when the valley itself rises.
    bank = gaussian(np.minimum.accumulate(bank-.70*s), 5)
    depth = 113+8*np.tanh(abs(bend)*3)
    run_noise = .10*wave(rng, s, 3.7)
    d = np.full_like(X, 10.)
    run = np.full_like(X, .4)
    bed = np.full_like(X, 110.)
    station = np.zeros_like(X)
    for i, (a, b) in enumerate(zip(axis, axis[1:])):
        w = window(a, b, 3.2)
        u, v = X[w], Y[w]
        dist, t = capsule(u, v, a, b, r[i], r[i+1])
        closer = dist<d[w]
        def interp(values):
            return values[i]+t*(values[i+1]-values[i])
        side = np.clip(((b[0]-a[0])*(v-a[1])-(b[1]-a[1])*(u-a[0])) /
                       (.45*(s[i+1]-s[i])), -1, 1)
        inner = np.tanh(interp(bend)*side*5)
        slope = .4+interp(run_noise)*(1-abs(inner))+.27*inner+.045*inner**2
        for field, value in [(d, dist), (run, slope), (station, interp(s)),
                            (bed, interp(depth)-21*inner)]:
            np.copyto(field[w], value, where=closer)
    # Soften slope and depth transitions where different discs own nearby pixels.
    run = blur(run, .13)
    bed = blur(bed, .16)
    top = np.interp(station, s, bank)
    land = base+(top-base)*smooth(1.55, .12, d)
    profile = np.clip(d/run, 0, 1)
    land -= 125*(1-profile)**1.35
    # Underwater shelf falls more slowly on the inside of a bend.
    height = np.where(d<=0, top-125-bed*smooth(0, -(.24+.66*run), d), land)
    decks = {cx:float(np.interp(cx, x, bank)) for cx, _, _ in bridges}
    points = [dict(x_cm=a*TILE, y_cm=b*TILE, z_cm=z-125, width_cm=2*h*TILE,
                   half_left_cm=h*TILE, half_right_cm=h*TILE, depth_cm=dep, bank_top_cm=z,
                   curvature=c/TILE, s_cm=length*TILE)
              for (a, b), h, z, dep, c, length in zip(axis, r, bank, depth, bend, s)]
    selected = [0]
    for i in range(1, len(s)):
        pin = any(abs(abs(x[i]-cx)-.6)<.001 for cx, _, _ in bridges)
        if pin or i in (3, len(s)-4, len(s)-1) or s[i]-s[selected[-1]]>=2.65-1.3*min(abs(bend[i])*2, 1):
            selected.append(i)
    return height, d, run, decks, points, refine_spline(points, selected, axis, r)


def road_graph(kind, surf):
    nodes = set(map(tuple, cells((kind==ROAD)|(kind==BRIDGE))))
    adj = {p:sorted(q for q in neighbours(p) if q in nodes) for p in nodes}
    ends = {p for p in nodes if len(adj[p])!=2}
    seen = set()
    lines = []
    for start in sorted(ends)+sorted(nodes-ends):
        for q in adj[start]:
            if (start, q) in seen:
                continue
            path = [start]
            while True:
                p = path[-1]
                path.append(q)
                seen.update([(p, q), (q, p)])
                if q in ends or q==start:
                    break
                q = next(v for v in adj[q] if v!=p)
            # Use the incident branch material right up to the shared node.
            types = [int(at(surf, p)) for p in path]
            if len(path)>2:
                types[0], types[-1] = types[1], types[-2]
            for i in (0, -1):
                x, y = path[i]
                dx = -1 if x==-12 else int(x==37)
                dy = -1 if y==-12 else int(y==33)
                if dx or dy:
                    pos = 0 if i==0 else len(path)
                    path.insert(pos, (x+2.5*dx, y+2.5*dy))
                    types.insert(pos, types[i])
            segment = [path[0]]
            for a, b, t, u in zip(path, path[1:], types, types[1:]):
                if t!=u:
                    joint = tuple((np.array(a)+b)*.5)
                    lines.append((t, np.array(segment+[joint], float)))
                    segment = [joint]
                segment.append(b)
            lines.append((types[-1], np.array(segment, float)))
    return lines, sorted(p for p in ends if len(adj[p])>2)


def round_road(path, bridges, rng):
    pts = [path[0]]
    corners = []
    for a, b, c in zip(path, path[1:], path[2:]):
        u, v = (b-a)/np.linalg.norm(b-a), (c-b)/np.linalg.norm(c-b)
        if np.allclose(u, v):
            continue
        radius = .79
        angles = np.linspace(0, math.pi/2, 15)
        pts.extend(b+radius*((1-np.cos(t))*v+(np.sin(t)-1)*u) for t in angles)
        corners.append(b)
    p = resample(np.array(pts+[path[-1]]), .08)
    s = arclength(p)
    factor = smooth(0, 1.1, np.minimum(s, s[-1]-s))
    for cx, cy, n in bridges:
        factor *= smooth(.4, 1.6, np.hypot(p[:, 0]-cx, np.maximum(abs(p[:, 1]-cy)-n/2, 0)))
    for b in corners:
        factor *= smooth(.85, 1.85, np.linalg.norm(p-b, axis=1))
    tang = np.gradient(p, axis=0)
    normal = tang[:, ::-1]*[-1, 1]/np.linalg.norm(tang, axis=1)[:, None]
    shifted = p+normal*(.075*wave(rng, s, 3.8)*factor)[:, None]
    fine = np.column_stack([gaussian(a, 1.3) for a in shifted.T])
    fine[[0, -1]] = path[[0, -1]]
    return resample(fine, .25)


def bridge_asset(x):
    return 'bridge_river_'+{13:'centre', 21:'east'}.get(x, 'west')


def build_roads(kind, surf, height, water, bridges, decks, rng):
    lines, junctions = road_graph(kind, surf)
    edge = np.full_like(X, 10.)
    material = np.zeros(X.shape, int)
    grade = height.copy()
    roads = []
    for t, path in lines:
        p = round_road(path, bridges, rng)
        s = arclength(p)
        x, y = p.T
        z = gaussian(sample(height, x, y), 3.1)
        for j in (0, -1):
            z += (sample(height, *p[j])-z[j])*smooth(1.5, 0, abs(s-s[j]))
        spans = []
        on = np.zeros(len(p), bool)
        for cx, cy, n in bridges:
            gap = np.maximum(abs(y-cy)-n/2, 0)
            near = np.hypot(x-cx, gap)
            z += (decks[cx]-z)*smooth(1.45, .22, near)
            ids = np.flatnonzero(near<.001)
            if len(ids):
                # Arc distances measured locally on the straight crossing.
                j = ids[len(ids)//2]
                mid = s[j]+(cy-y[j])*np.sign(y[j+1]-y[j])
                spans.append([(mid-n/2)*TILE, (mid+n/2)*TILE])
                on |= near<.001
        half = WIDTH[t]/(2*TILE)
        crown = 5 if t==0 else 0
        for i, (a, b) in enumerate(zip(p, p[1:])):
            w = window(a, b, half+.75)
            d, f = capsule(X[w], Y[w], a, b, 0, 0)
            closer = d-half<edge[w]
            line = z[i]+f*(z[i+1]-z[i])
            line -= crown*np.minimum(1, (d/half)**2)
            np.copyto(grade[w], line, where=closer)
            np.copyto(edge[w], d-half, where=closer)
            material[w][closer] = t
        roads.append(dict(id=len(roads), surface=SURF[t], width_cm=WIDTH[t],
                          on_bridge_spans=sorted(spans), points=np.c_[p*TILE, z], on=on))
    height += (grade-height)*smooth(.19, 0, edge)*smooth(0, .14, water)
    for x, y, n in bridges:
        w = window((x, y-n/2), (x, y+n/2), .9)
        # Full deck plus 0.1 tile shoulders, fading over 2 m on the approach.
        width, _, length = BOXES['assets/props/'+bridge_asset(x)+'.glb']
        gap = np.maximum(abs(X[w]-x)-width/2-.1, abs(Y[w]-y)-max(n, length)/2-.05)
        pad = smooth(.25, 0, gap)*smooth(0, .10, water[w])
        height[w] += (decks[x]-height[w])*pad
    for road in roads:
        p = road['points']
        off = ~road.pop('on')
        p[off, 2] = sample(height, *(p[off, :2].T/TILE))
    return roads, [[x*TILE, y*TILE, sample(height, x, y)] for x, y in junctions], edge, material


def terrain(kind, rng):
    # Keep domain warp at zero in a small core around each rules centre.
    core = np.maximum(abs(X-X.round()), abs(Y-Y.round()))
    amp = smooth(.07, .40, core)
    def warp():
        # Broad meander plus finer wobble, so area edges never trace cell lines.
        return (.46*noise(rng, 2.4)+.24*noise(rng, .9)+.09*noise(rng, .38))*amp
    u, v = X+warp(), Y+warp()
    warped = lookup(kind, u, v)
    hill = blur((warped==HILL), .60)
    relief = 170*noise(rng, 15)+35*noise(rng, 1.35)
    relief += (480+66*noise(rng, 4.2))*hill
    relief -= 51*blur(warped==MARSH, .29)
    return relief, warped, u, v, core


def paint(out, kind, surf, warped, core, water, run, edge, material, rng):
    layers = LAYERS if np.any((kind==ROAD)&(surf==2)) else LAYERS[:-1]
    weights = np.zeros((len(layers), N, N), np.float32)
    jitter = noise(rng, .43)
    # Plough only the interior of agricultural parcels, leaving a grass headland.
    ploughed = (kind==FIELD)&(surf==1)
    px, py = X+.042*jitter, Y+.04*noise(rng, .98)
    inside = lookup(ploughed, px, py)
    for dx, dy in DIRS:
        inside &= lookup(ploughed, px+dx*.15, py+dy*.15)
    for i, k in [(1, FIELD), (2, FOREST), (3, HILL), (4, MARSH), (9, RUBBLE), (10, BUILDING)]:
        binary = inside if i==1 else (warped==k)&~inside
        a = np.clip(blur(binary, .089 if i==1 else .145), 0, 1)
        a += jitter*a*(1-a)*.31
        if i==1:
            a *= smooth(.188, .29, edge)
        weights[i] = a
    weights[0] = np.maximum(0, 1-weights.sum(axis=0))
    weights /= weights.sum(axis=0)
    def over(i, alpha):
        weights[:] *= 1-alpha
        weights[i] += alpha
    # Keep the dry bank tail subtle near protected land centres.
    bank = smooth(run+.13+.055*jitter, .04, water)
    bank *= 1-.8*smooth(.12, .26, water)*smooth(.34, .09, core)
    over(7, bank)
    road = smooth(.028, -.028, edge+.021*jitter)*smooth(.02, .10, water)
    over(6, .62*(material==1)*smooth(.11, .02, edge)*smooth(.04, .14, water))
    for t, i in enumerate((5, 6, 11)):
        if i<len(weights):
            over(i, road*(material==t))
    over(8, smooth(.024, -.024, water))
    dominant = weights.argmax(axis=0)
    packed = np.rint(weights*255).astype(np.int16)
    j, i = np.indices(X.shape)
    packed[dominant, j, i] += 255-packed.sum(axis=0, dtype=np.int16)
    assert packed.min()>=0 and packed.max()<=255 and np.all(packed.sum(axis=0)==255), 'Bad mask sum'
    packed = packed.astype(np.uint8)
    dominant = packed.argmax(axis=0).astype(np.uint8)
    files = {name:'masks/'+name+'.png' for name in layers}
    for name, w in zip(layers, packed):
        Image.fromarray(w).save(out/files[name])
    Image.fromarray(dominant).save(out/'masks/dominant.png')
    return files, packed, dominant


def yaw(dx, dy):
    return math.degrees(math.atan2(dy, dx))


def in_world(x, y):
    return LO<=x<=HI and LO<=y<=SOUTH


def tree_spill_cm(kind, x, y):
    i, j = math.floor(x+.5), math.floor(y+.5)
    if not (-12<=i<=37 and -12<=j<=33):
        return math.inf
    if at(kind, (i, j))==FOREST:
        return 0.
    if at(kind, (i, j))!=FIELD:
        return math.inf
    # Exact distance to neighbouring forest squares, including diagonal corners.
    return TILE*min((math.hypot(max(abs(x-a)-.5, 0), max(abs(y-b)-.5, 0))
                     for a in range(max(-12, i-1), min(37, i+1)+1)
                     for b in range(max(-12, j-1), min(33, j+1)+1)
                     if at(kind, (a, b))==FOREST), default=math.inf)


def bridge_gap(x, y, bridges):
    return min(math.hypot(max(abs(x-a)-.5, 0), max(abs(y-b)-n/2, 0)) for a, b, n in bridges)


def plots(kind):
    roads = cells(kind==ROAD)
    for house, face, yard, gardens, shed in PLOTS:
        yield house, 'NESW'.index(face)*90-90, yard, gardens, shed, False
    ring = [(x, y) for x, y in cells(kind==BUILDING) if not (0<=x<26 and 0<=y<22)]
    for group in components(ring):
        centre = np.mean(group, axis=0)
        h = min(group, key=lambda p:math.dist(p, centre))
        road = min(roads, key=lambda p:math.dist(p, h))
        yield h, yaw(*(road-h)), group, [], None, True


def pads(height, homes, edge, water):
    for (x, y), *_ in homes:
        w = window((x, y), (x, y), .92)
        d = np.hypot(X[w]-x, Y[w]-y)
        blend = smooth(.87, .52, d)*smooth(0, .14, edge[w])*smooth(.06, .3, water[w])
        height[w] += (sample(height, x, y)-height[w])*blend


class Scene:
    def __init__(self, kind, surf, height, edge, water, bridges, seed):
        self.kind, self.surf = kind, surf
        self.height, self.edge, self.water = height, edge, water
        self.bridges = bridges
        self.items, self.assets, self.wires = [], {}, []
        self.rng = random.Random(seed)
        self.houses = []

    def clear(self, x, y, road=.035, bank=.015):
        return (in_world(x, y) and sample(self.edge, x, y)>road and sample(self.water, x, y)>bank)

    def add(self, kind, asset, x, y, angle=None, scale=1, z=None, **extra):
        key = asset.replace('/', '_')
        if key not in self.assets:
            folder = 'assets/' if asset.startswith('units/') else 'assets/props/'
            path = folder+asset+'.glb'
            note = 'Choose a child mesh from the seasonal library.' if 'vegetation/' in asset else ''
            if kind=='fence':
                note = 'Align long axis to yaw (raw glTF long axis +X, rotate local mesh if needed).'
            self.assets[key] = dict(path=path, bbox_tiles=BOXES[path], note=note)
        if z is None:
            z = sample(self.height, x, y)
        if angle is None:
            angle = self.rng.uniform(-180, 180)
        item = dict(asset=key, x_cm=x*TILE, y_cm=y*TILE, z_cm=z, yaw_deg=180-(180-angle)%360,
                    scale=scale, kind=kind)
        if extra:
            item['extra'] = extra
        self.items.append(item)
        return len(self.items)-1

    def fences(self, house, yard):
        roads = cells(self.kind==ROAD)
        edges = []
        for x, y in yard:
            for dx, dy in DIRS:
                if (x+dx, y+dy) not in yard:
                    edges.append((x+.42*dx, y+.42*dy, -dy, dx))
        def access(e):
            x, y, _, _ = e
            return np.hypot(roads[:, 0]-x, roads[:, 1]-y).min()+.04*math.dist(house, (x, y))
        gate = min(edges, key=access)
        for e in edges:
            x, y, dx, dy = e
            if not self.clear(x, y):
                continue
            attrs = {}
            if e==gate:
                # Retain scale 1 and specify the two visible parts in mesh coordinates.
                attrs = dict(gate_gap_cm=200, visible_intervals_cm=[[-400, -100], [100, 400]])
            self.add('fence', 'infra_fence_yard', x, y, yaw(dx, dy), **attrs)

    def village(self, homes):
        rng = self.rng
        used = set(ORCHARDS)
        def garden(x, y):
            for dx, dy in rng.sample([(-1, -1), (-1, 1), (1, -1), (1, 1)], rng.randint(2, 4)):
                self.add('garden', 'vegetation/yard_veg_late', x+dx*rng.uniform(.11, .27),
                         y+dy*rng.uniform(.11, .27))
        def outbuilding(q, h):
            x, y = q
            a = x+.075*(1 if x>=h[0] else -1)
            b = y+.075*(1 if y>=h[1] else -1)
            asset = rng.choice(['f8_shed', 'f8_shed_brick', 'f8_shed_lean'])
            self.add('shed', asset, a, b, yaw(h[0]-a, h[1]-b))
        for h, angle, yard, gardens, shed, ring in homes:
            used.add(h)
            asset = 'house_h'+str(rng.randint(5, 8))
            self.add('house', asset, *h, angle, ring=ring)
            w, _, l = self.assets[asset]['bbox_tiles']
            self.houses.append((*h, math.hypot(w, l)*.5))
            if ring:
                for q in yard:
                    if q!=h:
                        if rng.random()<.5:
                            outbuilding(q, h)
                        else:
                            garden(*q)
                        used.add(q)
            else:
                self.fences(h, yard)
                if shed:
                    outbuilding(shed, h)
                    used.add(shed)
                for q in gardens:
                    garden(*q)
                    used.add(q)
        for p in map(tuple, cells(self.kind==BUILDING)):
            if p not in used:
                garden(*p)
        for x, y in ORCHARDS:
            grid = [(a, b) for a in (-.28, 0, .28) for b in (-.21, .21)]
            for a, b in rng.sample(grid, rng.randint(4, 6)):
                self.add('orchard', 'forest/forest_broadleaf_late', x+a+rng.uniform(-.04, .04),
                         y+b+rng.uniform(-.04, .04), scale=rng.uniform(.35, .45))
        ruins = ['h1', 'h3', 'half_house1', 'half_house1_b', 'half_shed']
        for p in cells(self.kind==RUBBLE):
            self.add('rubble', 'ruin_'+rng.choice(ruins), *p, rng.randrange(4)*90+rng.uniform(-8, 8))
        for x, y in [(17, 4.2), (9.3, 5), (18.5, 14.5), (9.5, 19.4)]:
            for j in range(rng.randint(2, 3)):
                self.add('hay', 'infra_hay_round', x+(j-1)*.19, y+rng.uniform(-.1, .1))

    def crossings(self, decks):
        for x, y, n in self.bridges:
            asset = bridge_asset(x)
            top = .21 if x==21 else .30
            self.add('bridge', asset, x, y, 90, z=decks[x]-top*TILE, deck_top_z_cm=decks[x],
                     length_cells=n, broken_variant='assets/props/'+asset+'_broken.glb',
                     ring=x<0 or x>25, floats=x==21)

    def spawns(self, data):
        for spawn in data['spawns']:
            owner = spawn['owner']
            name = spawn['type_name']
            slug = name.lower().replace('squad', 'soldier')
            asset = f'units/set{owner+1}/{slug}'
            x, y = spawn['pos']
            squad = name.endswith('_SQUAD')
            for a, b in DIRS if squad else [(0, 0)]:
                radius = self.rng.uniform(.11, .15)
                angle = yaw(*spawn['facing_grid'])+(self.rng.uniform(-12, 12) if squad else 0)
                self.add('unit', asset, x+a*radius, y+b*radius, angle, owner=owner, type_name=name,
                         facing_name=spawn['facing_name'], tile=[x, y])

    def power(self):
        for index, route in enumerate(ROUTES):
            pts = np.array(route, float)
            directions = np.sign(np.diff(pts, axis=0))
            offsets = directions[:, ::-1]*[.45, -.45]
            if index:
                # The side routes are already offset from the road row.
                offsets[:, 1] = (.45-.2 if index==1 else .45-.5)
            pts[:-1] += offsets
            pts[1:] += offsets
            pts = np.clip(pts, [LO+.03, LO+.03], [HI-.03, SOUTH-.03])
            prev = None
            maximum = 9 if index else 7.5
            for i, (p, q) in enumerate(zip(pts, pts[1:])):
                length = math.dist(p, q)
                count = math.ceil(length/(maximum-.95))
                for j in range(count+int(i==len(pts)-2)):
                    along = length*j/count
                    for shift in [0]+[sign*k*.1 for k in range(1, 41) for sign in (1, -1)]:
                        if not 0<=along+shift<=length:
                            continue
                        a, b = p+directions[i]*(along+shift)
                        if self.clear(a, b, .045, .1) and (prev is None or math.dist((a, b), last)<=maximum):
                            break
                    else:
                        raise AssertionError(f'No pole site at {p}, offset {along}')
                    node = self.add('pole', 'infra_pole_concrete_10kv', a, b, yaw(*directions[i])+90)
                    if prev is not None:
                        self.wires.append([prev, node])
                    prev, last = node, (a, b)

    def trees(self, forest, u, v):
        # Bridson active list, with fresh random seeds for disconnected fragments.
        rng = self.rng
        buckets = {}
        active = []
        size = 4.5/8
        valid = (forest>=128)&(self.edge>.26)&(self.water>.14)&(Y<SOUTH)
        source = lookup(self.surf, u, v)
        edge_tree = blur((forest<128), .4)>.009
        def try_tree(x, y):
            if not in_world(x, y):
                return False
            j, i = pixel(y), pixel(x)
            if not valid[j, i] or tree_spill_cm(self.kind, x, y)>50:
                return False
            species = source[j, i]
            pine = species==1 or (species==0 and rng.random()<.5)
            gap = size if pine else .50
            bx, by = math.floor(x/size), math.floor(y/size)
            for a in range(bx-1, bx+2):
                for b in range(by-1, by+2):
                    for xx, yy, g in buckets.get((a, b), ()):
                        if (xx-x)**2+(yy-y)**2<max(g, gap)**2:
                            return False
            if bridge_gap(x, y, self.bridges)<1.5 or sample(forest, x, y)<127.5:
                return False
            if not self.clear(x, y, .25, .125) or any(math.hypot(x-a, y-b)<r for a, b, r in self.houses):
                return False
            scale = rng.uniform(.93, 1.08) if pine else rng.uniform(.78, .93)
            if forest[j, i]<192 or edge_tree[j, i]:
                scale *= rng.uniform(.85, .9)
            asset = 'forest/forest_conifer' if pine else 'forest/forest_broadleaf_late'
            self.add('tree', asset, x, y, scale=scale)
            buckets.setdefault((bx, by), []).append((x, y, gap))
            active.append((x, y, gap))
            return True
        seeds = np.argwhere(valid)
        for j, i in rng.sample(seeds.tolist(), min(7000, len(seeds))):
            if not try_tree(V[i], V[j]):
                continue
            while active:
                k = rng.randrange(len(active))
                x, y, gap = active[k]
                for _ in range(35):
                    t = rng.random()*math.tau
                    r = gap*math.sqrt(1+3*rng.random())
                    if try_tree(x+r*math.cos(t), y+r*math.sin(t)):
                        break
                else:
                    active[k] = active[-1]
                    active.pop()

    def shoreline(self, run, weights):
        rng = self.rng
        gy, gx = np.gradient(self.water, 1/PPT)
        marsh = blur(weights[4]/255, .85)
        wet = self.water<=0
        total = covered = 0
        for side in (-1, 1):
            # Extract each bank from crossings of the same swept field.
            j = (wet.argmax(axis=0) if side==-1 else N-1-wet[::-1].argmax(axis=0))
            line = resample(np.c_[V, V[j]], .235)
            patches = []
            start = 0
            while start<len(line)-2:
                stop = min(len(line), start+rng.randint(4, 10))
                p = line[start:stop]
                x, y = p[len(p)//2]
                score = rng.random()+.8*sample(run, x, y)+1.4*sample(marsh, x, y)
                if all(bridge_gap(a, b, self.bridges)>1.53 for a, b in p):
                    patches.append((score, p))
                start = stop
            total += len(line)
            count = 0
            for _, patch in sorted(patches, key=lambda e:-e[0]):
                if count>=.46*len(line):
                    break
                variant = rng.choice(['reed', 'cattail'])
                for j, (x, y) in enumerate(patch):
                    normal = np.array([sample(gx, x, y), sample(gy, x, y)])
                    normal /= max(.01, np.linalg.norm(normal))
                    shore = np.array([x, y])-normal*sample(self.water, x, y)
                    a, b = shore-normal*rng.uniform(.03, .16)
                    if (in_world(a, b) and -.1875<sample(self.water, a, b)<-.005
                            and sample(self.edge, a, b)>.03 and bridge_gap(a, b, self.bridges)>=1.5):
                        self.add('reed', 'vegetation/bank_veg_late', a, b, scale=rng.uniform(.8, 1.03),
                                 variant=variant)
                        count += 1
                    if j==1 and rng.random()<.72:
                        for _ in range(rng.randint(2, 4)):
                            a, b = shore+normal*rng.uniform(.21, .47)+[rng.uniform(-.33, .33), 0]
                            if (self.clear(a, b, .06, .125) and sample(self.water, a, b)<.5
                                    and bridge_gap(a, b, self.bridges)>=1.5):
                                self.add('bush', 'vegetation/bank_veg_late', a, b,
                                         variant=rng.choice(['willow', 'alder']))
            covered += count
        candidate = ((weights[0]>143)&(self.water>.1)&(self.edge>.09)&(Y<SOUTH)
                     & ((self.water<1.5)|(self.edge<.56)|(weights[0]<243)))
        sites = np.argwhere(candidate)
        for j, i in rng.sample(sites.tolist(), min(450, len(sites))):
            x, y = V[i], V[j]
            if bridge_gap(x, y, self.bridges)>=1.5:
                self.add('meadow', 'vegetation/meadow_veg_late', x, y, scale=rng.uniform(.6, 1))
        return covered/total


def check_cells(kind, surf, weights, dominant, axis, r):
    errors = []
    wet = cells(kind==WATER)
    missed = wet[water_distance(wet, axis, r)>0].tolist()
    dry_centres = []
    for j, i in np.ndindex(kind.shape):
        k, t = kind[j, i], surf[j, i]
        x, y = i-12, j-12
        a, b = pixel(x), pixel(y)
        if k in (BRIDGE, BROKEN):
            continue
        centre = dominant[b, a]
        mean = weights[:, b-1:b+2, a-1:a+2].mean(axis=(1, 2)).argmax()
        if k==WATER:
            if [x, y] in missed and (centre!=8 or mean!=8):
                dry_centres.append([x, y])
            continue
        if k==ROAD:
            target = [5, 6, 11][t]
            w = window((x, y), (x, y), .33)
            near = np.hypot(X[w]-x, Y[w]-y)<=.3
            if np.any((dominant[w]==target)&near):
                continue
        else:
            target = [0, t, 2, 3, 4, 8, 10, 9][k]
            if centre==mean==target:
                continue
        errors.append((x, y, LAYERS[target], LAYERS[centre], LAYERS[mean]))
    return errors, missed, dry_centres


def check(out, scene, axis, r, weights, dominant, encoded, coverage, roads, seed, sparse):
    kind, surf = scene.kind, scene.surf
    land = cells(~np.isin(kind, [WATER, BRIDGE, BROKEN]))
    clearance = water_distance(land, axis, r)*TILE
    errors, missed, dry_centres = check_cells(kind, surf, weights, dominant, axis, r)
    for p, d in zip(land[clearance<240], clearance[clearance<240]):
        errors.append(('clearance', p.tolist(), d))
    curve, bound = catmull(sparse)
    deviation = spline_errors(curve, bound, axis, r)[:, 0].max()
    if deviation>20:
        errors.append(('sparse deviation exceeds 20 cm',))
        if not np.isfinite(deviation):
            deviation = None
    # Allow for chord and radius approximation in both clearance directions.
    margin = (np.linalg.norm(bound[:, :2], axis=1)+bound[:, 2]).max()
    wet = cells(kind==WATER)
    distances = water_distance(np.vstack((land, wet))*TILE, curve[:, :2], curve[:, 2])
    sparse_land = distances[:len(land)]-margin
    sparse_wet = distances[len(land):]+margin
    for p in land[sparse_land<240]:
        errors.append(('sparse clearance', p))
    for p in wet[sparse_wet>0]:
        errors.append(('sparse dry', p))
    edge_samples = np.array([[LO, 11], [LO, 12], [HI, 9], [HI, 10]])
    reaches = bool(np.all(water_distance(edge_samples, axis, r)<=0)
                   and axis[0, 0]<=LO and axis[-1, 0]>=HI and axis[3, 0]==LO and axis[-4, 0]==HI)
    dry = []
    deck_errors = []
    decks = {item['x_cm']/TILE:item for item in scene.items if item['kind']=='bridge'}
    for x, y, n in scene.bridges:
        deck = decks[x]
        length = scene.assets[deck['asset']]['bbox_tiles'][2]
        across = x+np.linspace(-.5, .5, 201)
        for sign in (-1, 1):
            line = np.c_[across, np.full_like(across, y+sign*n/2)]
            gap = water_distance(line, axis, r).min()
            dry.append(gap*TILE)
            # The centre mesh extends 0.15 tile past the logical span at each end.
            ends = y+sign*np.array([n, length])[:, None]/2
            grade = (sample(encoded, across, ends)-32768)/32
            deck_errors.append(abs(grade-deck['extra']['deck_top_z_cm']).max())
            if deck_errors[-1]>1:
                errors.append(('abutment grade', x, sign, deck_errors[-1]))
            if gap<.15:
                errors.append(('bridge end', x, y, sign, gap))
        pin = np.interp(x+np.linspace(-.6, .6, 51), *axis.T)
        if not np.allclose(pin, y):
            errors.append(('pin', x, y))
    items = scene.items
    xy = np.array([[a['x_cm'], a['y_cm']] for a in items])/TILE
    d = water_distance(xy, axis, r)
    road_d = np.full(len(items), np.inf)
    for road in roads:
        p = road['points'][:, :2]/TILE
        for a, b in zip(p, p[1:]):
            dist, _ = capsule(*xy.T, a, b, 0, 0)
            road_d = np.minimum(road_d, dist-road['width_cm']/(2*TILE))
    for i, j in scene.wires:
        if math.dist(xy[i], xy[j])>7.5:
            errors.append(('pole spacing', i, j))
    spills = []
    for j, item in enumerate(items):
        k = item['kind']
        if not in_world(*xy[j]):
            errors.append(('outside world', k, xy[j]))
        if k not in ('bridge', 'unit') and road_d[j]<=0:
            errors.append(('on road', k, xy[j]))
        if k not in ('reed', 'bridge') and d[j]<=0:
            errors.append(('in water', k, xy[j]))
        if k=='tree':
            spill = tree_spill_cm(kind, *xy[j])
            if spill>50:
                errors.append(('tree cell', xy[j]))
            elif spill>0:
                spills.append(spill)
        if k=='tree' and (d[j]<.125 or road_d[j]<.25 or bridge_gap(*xy[j], scene.bridges)<1.5):
            errors.append(('tree setback', xy[j]))
        if k=='reed' and not -.1875<=d[j]<=0:
            errors.append(('reed depth band', xy[j]))
    boundary = np.zeros_like(dominant, bool)
    boundary[:, 1:] |= dominant[:, 1:]!=dominant[:, :-1]
    boundary[1:] |= dominant[1:]!=dominant[:-1]
    edge = abs(((V-LO)+.5)%1-.5)*PPT<=1
    near = edge[:, None]|edge[None, :]
    observed, expected = near[boundary].mean(), near.mean()
    if observed>2*expected:
        print('WARNING: grid-aligned boundaries exceed twice the random baseline')
    widths = r*16
    summary = dict(seed=seed, placements=dict(Counter(i['kind'] for i in items)),
                   river_length_m=arclength(axis)[-1]*8, river_in_world_m=arclength(axis[3:-3])[-1]*8,
                   width_m_min_median_max=[widths.min(), np.median(widths), widths.max()],
                   height_range_m=[scene.height.min()/100, scene.height.max()/100],
                   trees_on_field=len(spills), max_tree_spill_cm=max(spills, default=0),
                   sparse_points=len(sparse), sparse_max_deviation_bound_cm=deviation,
                   sparse_min_clearance_cm=sparse_land.min(), sparse_min_wet_margin_cm=-sparse_wet.max(),
                   sparse_dry_cells=wet[sparse_wet>0], max_deck_end_error_cm=max(deck_errors),
                   min_clearance_cm=clearance.min(), land_centres=len(land), edges_wet=reaches,
                   min_bridge_end_gap_cm=min(dry), bridges_checked=len(dry)//2,
                   uncovered_water_cells=missed, water_kind_exceptions=dry_centres,
                   water_cells=int((kind==WATER).sum()),
                   cobble_road_cells=cells((kind==ROAD)&(surf==2)),
                   boundary_grid_fraction=observed, random_grid_fraction=expected,
                   reed_coverage_estimate=coverage, mask_sum_range=[int(weights.sum(0).min()),
                   int(weights.sum(0).max())], encoded_range=[int(encoded.min()), int(encoded.max())],
                   errors=errors)
    print(export(out/'checks.json', 'Widths are full channel widths. Fractions are in [0,1]. '
                 'Cell lists use board tiles. Length includes extensions unless marked in_world.', **summary))
    assert not errors, f'{len(errors)} failed cells or placements, see checks.json'
    assert reaches, 'Water does not reach both edge rows'
    assert len(missed)<=.10*(kind==WATER).sum(), f'Excess dry WATER cells {missed}'
    assert encoded.min()>=0 and encoded.max()<=65535, 'Height clipping'
    assert np.isfinite(scene.height).all(), 'Non-finite terrain'
    return missed, summary['height_range_m']


def preview(out, scene, dominant, roads, board, quick):
    x0, y0, cols, rows, scale = (-1.5, -1.5, 28, 24, 80) if board else (LO, LO, 50, 46, 32)
    if quick:
        scale //= 2
    size = (cols*scale, rows*scale)
    def screen(x, y):
        return (x-x0)*scale, (y-y0)*scale
    def pos(it):
        return screen(it['x_cm']/TILE, it['y_cm']/TILE)
    def render(array, method=Image.Resampling.BILINEAR):
        return Image.fromarray(array).transform(size, Image.Transform.AFFINE,
            (PPT/scale, 0, (x0-LO)*PPT+.5, 0, PPT/scale, (y0-LO)*PPT+.5), method)
    palette = np.array([list(bytes.fromhex(c[1:])) for c in COLORS])
    dy, dx = np.gradient(scene.height, TILE/PPT)
    shade = np.clip((1+.68*dx+.86*dy)/np.sqrt(1+dx**2+dy**2), .55, 1.35)
    rgb = np.clip(palette[dominant]*shade[:, :, None], 0, 255).astype(np.uint8)
    image = render(rgb)
    draw = ImageDraw.Draw(image, 'RGBA')
    outline = abs(scene.water)<.034
    image.paste('#96b5a5', mask=render(outline.astype(np.uint8)*220))
    def line(points, color, width=1):
        draw.line(points, fill=color, width=width)
    for road in roads:
        line([screen(x/TILE, y/TILE) for x, y, z in road['points']], (245, 214, 160, 160))
    for a, b in scene.wires:
        line([pos(scene.items[a]), pos(scene.items[b])], (43, 28, 23, 185), max(1, scale//38))
    for it in scene.items:
        x, y = pos(it)
        k, key = it['kind'], it['asset']
        t = math.radians(it['yaw_deg'])
        c, s = math.cos(t)*scale, math.sin(t)*scale
        def pt(u, v):
            return x+c*u-s*v, y+s*u+c*v
        def poly(points, color):
            draw.polygon([pt(*p) for p in points], fill=color, outline='#2d271f')
        if k in ('house', 'shed', 'bridge', 'rubble'):
            w, _, l = np.array(scene.assets[key]['bbox_tiles'])*.5
            color = dict(house='#b95439', shed='#996951', bridge='#c4bfaa', rubble='#776058')[k]
            poly([(-l, -w), (l, -w), (l, w), (-l, w)], color)
            line([pt(-l, 0), pt(l, 0)], '#4d4035', 2)
            line([pt(l, -w*.55), pt(l, w*.55)], '#f5ddab', 3)
        elif k=='unit':
            color = '#72bcff' if it['extra']['owner']==0 else '#ff8362'
            f = .43 if 'soldier' in key else 1
            poly([(f*u, f*v) for u, v in [(.42, 0), (-.27, .21), (-.14, 0), (-.27, -.21)]], color)
        elif k=='fence':
            for a, b in it.get('extra', {}).get('visible_intervals_cm', [[-400, 400]]):
                line([pt(a/TILE, 0), pt(b/TILE, 0)], '#563c28', max(1, scale//35))
        elif k=='pole':
            line([pt(-.15, 0), pt(.15, 0)], '#241c18', 3)
            line([pt(0, -.15), pt(0, .15)], '#241c18', 3)
        elif k=='reed':
            line([(x, y), (x+2, y-.10*scale)], '#dec585', 2)
        else:
            color, radius = {'tree':('#244529' if 'conifer' in key else '#514733', .24),
                            'bush':('#586539', .13), 'meadow':('#c4b171', .027),
                            'garden':('#687037', .07), 'hay':('#edc466', .09),
                            'orchard':('#546133', .23)}[k]
            r = max(1, scale*radius*it['scale'])
            draw.ellipse((x-r, y-r, x+r, y+r), fill=color, outline='#263421' if r>3 else None)
            if r>4:
                draw.ellipse((x-.6*r, y-.6*r, x+.3*r, y+.3*r), fill=(212, 210, 137, 55))
    for i in range(cols+1):
        line([(i*scale, 0), (i*scale, size[1])], (235, 229, 211, 63))
    for j in range(rows+1):
        line([(0, j*scale), (size[0], j*scale)], (235, 229, 211, 63))
    draw.rectangle([screen(-.5, -.5), screen(25.5, 21.5)], outline='#641019', width=3)
    if board:
        font = ImageFont.load_default(size=13 if not quick else 10)
        for y in range(-1, 23):
            for x in range(-1, 27):
                draw.text(screen(x, y), '=.T^%~Br#x'[at(scene.kind, (x, y))], font=font,
                          fill='#f4f1da', stroke_width=1, stroke_fill='#342f26', anchor='mm')
    image.save(out/('preview_board.png' if board else 'preview_world.png'))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=Path(__file__).resolve().parent/'out')
    parser.add_argument('--seed', type=int, default=1337)
    parser.add_argument('--quick', action='store_true')
    args = parser.parse_args()
    out = args.out.resolve()
    if not out.is_relative_to(ROOT):
        parser.error('--out must be inside RiverProto')
    (out/'masks').mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(args.seed)
    data, kind, surf, bridges = read_map()
    axis, r = course(kind, bridges, rng)
    base, warped, u, v, core = terrain(kind, rng)
    height, water, run, decks, points, sparse = river_fields(axis, r, base, bridges, rng)
    roads, junctions, edge, material = build_roads(kind, surf, height, water, bridges, decks, rng)
    homes = list(plots(kind))
    pads(height, homes, edge, water)
    files, weights, dominant = paint(out, kind, surf, warped, core, water, run, edge, material, rng)
    scene = Scene(kind, surf, height, edge, water, bridges, args.seed)
    scene.village(homes)
    scene.crossings(decks)
    scene.spawns(data)
    scene.power()
    scene.trees(weights[2], u, v)
    coverage = scene.shoreline(run, weights)
    assert np.all(np.diff([p['z_cm'] for p in points])<=0), 'Uphill river'
    assert sum(len(r['on_bridge_spans']) for r in roads)==len(bridges), 'Missing road deck'
    encoded = np.rint(height*32+32768)
    missed, limits = check(out, scene, axis, r, weights, dominant, encoded, coverage, roads, args.seed, sparse)
    Image.fromarray(encoded.astype(np.uint16)).save(out/'heightmap.png')
    np.save(out/'height_cm.npy', height.astype(np.float32))
    with Image.open(out/'heightmap.png') as saved:
        assert saved.mode=='I;16' and np.array_equal(np.asarray(saved), encoded), 'PNG round trip'
    for name, layer in zip(files.values(), weights):
        with Image.open(out/name) as saved:
            assert saved.mode=='L' and np.array_equal(np.asarray(saved), layer), name
    export(out/'landscape.json', 'Row 0 north, column 0 west. Landscape Z=0. Layers in dominant '
           'index order, weights sum to 255. Last 32 m south are unpopulated.',
           resolution=[N, N], quads_per_section=63, sections_per_component=1, components=[16, 16],
           scale_cm=[TILE/PPT, TILE/PPT, 4.0], location_cm=[-10000, -10000, 0], z_scale=4.,
           z_encoding='z_cm = (uint16 - 32768) / 128 * z_scale', height_range_m=limits,
           heightmap='heightmap.png', height_field='height_cm.npy', layers=files,
           layer_order=list(files), dominant='masks/dominant.png',
           cell_to_pixel='(column,row) = ((x+12.5)*1008/50, (y+12.5)*1008/50)')
    spans = [dict(x_cm=x*TILE, y_cm=y*TILE, pinned_x_cm=[(x-.6)*TILE, (x+.6)*TILE],
                  deck_y_cm=[(y-n/2)*TILE, (y+n/2)*TILE], deck_top_z_cm=decks[x])
             for x, y, n in bridges]
    export(out/'river_spline.json', 'Linear disc sweep of dense points, s from upstream extension. '
           'Surface Z, full width and positive depth in cm. Curvature in 1/cm, positive toward '
           'flow right. Three extra points beyond each edge. Sparse controls use uniform Catmull-Rom for XY and half-width. '
           'Uncovered cells are board tile indices.', flow='west_to_east', points=points,
           points_sparse=sparse, bridges=spans, uncovered_water_cells=missed)
    export(out/'roads.json', 'XYZ triples in cm at finished grade or deck. Bridge intervals are '
           'horizontal arc lengths in cm from each start. Junction positions are shared.',
           roads=roads, junctions=junctions)
    export(out/'placements.json', 'Yaw degrees atan2(dy,dx), 0 east, 90 south. Assumes glTF front '
           '-Z imports as +X. Apply constant yaw correction if needed. Uniform scale on top of '
           '800 uu per glTF unit. Paths relative to AdvanceProtocol. bbox_tiles = glTF width, '
           'height, length. Wires index items from zero. Gate intervals are visible portions along '
           'the fence in cm, clip mesh at gate. Unit tiles are board indices. Bridge Z is mesh '
           'origin, deck_top_z_cm is bank grade including floating pontoon.',
           assets=scene.assets, items=scene.items, wires=scene.wires)
    for board in (False, True):
        preview(out, scene, dominant, roads, board, args.quick)


if __name__=='__main__':
    main()
