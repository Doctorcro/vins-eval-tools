#!/usr/bin/env python3
"""Convert real-world RTK GPS ground truth (wr_exp) to TUM format.

Input: rostopic-echo CSV of /mavros/gpsstatus/gps1/raw (groundtruth_caseN_raw.csv):
  field.header.stamp [ns], field.lat / field.lon [deg*1e7], field.alt [mm], field.fix_type, field.h_acc [mm]
Output: TUM line  timestamp[s] x y z 0 0 0 1   (local ENU metres about the first fix, position only)
Also writes gt_info.txt next to the output (fix-type counts, accuracy).

Usage:
  gps_to_tum.py <groundtruth_caseN_raw.csv> <out.tum> [--min-fix N]
  # --min-fix 6 keeps only RTK-fixed points (4=DGPS, 5=RTK float, 6=RTK fixed); default keeps all
"""
import argparse
import collections
import csv
import math
import os

A = 6378137.0                 # WGS84 semi-major axis
E2 = 6.69437999014e-3         # WGS84 first eccentricity squared
MIN_DT = 0.01                 # s; closer stamps are duplicates of the previous fix


def ecef(lat, lon, h):
    la, lo = math.radians(lat), math.radians(lon)
    n = A / math.sqrt(1 - E2 * math.sin(la) ** 2)
    return ((n + h) * math.cos(la) * math.cos(lo),
            (n + h) * math.cos(la) * math.sin(lo),
            (n * (1 - E2) + h) * math.sin(la))


def enu(p, ref, lat0, lon0):
    la, lo = math.radians(lat0), math.radians(lon0)
    dx, dy, dz = (p[i] - ref[i] for i in range(3))
    e = -math.sin(lo) * dx + math.cos(lo) * dy
    n = -math.sin(la) * math.cos(lo) * dx - math.sin(la) * math.sin(lo) * dy + math.cos(la) * dz
    u = math.cos(la) * math.cos(lo) * dx + math.cos(la) * math.sin(lo) * dy + math.sin(la) * dz
    return e, n, u


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--min-fix", type=int, default=0, help="keep only fix_type >= N")
    a = ap.parse_args()

    rows = []
    with open(a.src) as f:
        for r in csv.DictReader(f):
            rows.append((int(r["field.header.stamp"]) * 1e-9, int(r["field.lat"]) * 1e-7,
                         int(r["field.lon"]) * 1e-7, int(r["field.alt"]) * 1e-3,
                         int(r["field.fix_type"]), int(r["field.h_acc"]) * 1e-3))
    rows.sort(key=lambda x: x[0])

    kept, last, dup, low = [], None, 0, 0
    for row in rows:
        if last is not None and row[0] - last < MIN_DT:   # same fix re-published (stamps µs apart)
            dup += 1
            continue
        if row[4] < a.min_fix:
            low += 1
            continue
        kept.append(row)
        last = row[0]
    if not kept:
        raise SystemExit(f"no GPS points left in {a.src}")

    lat0, lon0, alt0 = kept[0][1:4]
    ref = ecef(lat0, lon0, alt0)
    with open(a.dst, "w") as out:
        for t, lat, lon, alt, _, _ in kept:
            x, y, z = enu(ecef(lat, lon, alt), ref, lat0, lon0)
            out.write(f"{t:.9f} {x:.4f} {y:.4f} {z:.4f} 0 0 0 1\n")

    fixes = collections.Counter(r[4] for r in kept)
    hacc = sorted(r[5] for r in kept)
    info = os.path.join(os.path.dirname(os.path.abspath(a.dst)), "gt_info.txt")
    with open(info, "w") as f:
        f.write(f"# GPS ground truth from {a.src}\n")
        f.write("# position only (ENU about first fix); fix 4=DGPS 5=RTK float 6=RTK fixed\n")
        f.write(f"poses: {len(kept)}\n")
        f.write(f"duration_s: {kept[-1][0] - kept[0][0]:.1f}\n")
        f.write(f"dropped_duplicate_stamps: {dup}\n")
        f.write(f"dropped_below_min_fix_{a.min_fix}: {low}\n")
        for k in sorted(fixes):
            f.write(f"fix_type_{k}: {fixes[k]} ({100 * fixes[k] / len(kept):.1f}%)\n")
        f.write(f"h_acc_median_m: {hacc[len(hacc) // 2]:.3f}\n")
        f.write(f"h_acc_p95_m: {hacc[int(0.95 * (len(hacc) - 1))]:.3f}\n")
    print(f"{a.dst}: {len(kept)} poses")


if __name__ == "__main__":
    main()
