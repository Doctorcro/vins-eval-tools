#!/usr/bin/env python3
"""Accuracy + plots for one run: estimate vs ground truth (TUM files).

Usage: plot_results.py <gt.tum> <est.tum> <out_dir> [--title NAME] [--position-only]

Aligns the estimate to ground truth (SE3 Umeyama, positions only), computes
translation ATE, and saves:
  trajectory_xy.png   top view, ground truth vs estimate
  trajectory_3d.png   3D view, ground truth vs estimate
  trajectory_z.png    height over time
  ate_over_time.png   translation error per pose
  ate.txt             RMSE / mean / median / max, coverage
"""
import argparse
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from evo.core import sync
from evo.tools import file_interface


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("gt")
    ap.add_argument("est")
    ap.add_argument("out_dir")
    ap.add_argument("--title", default="")
    ap.add_argument("--position-only", action="store_true",
                    help="ground truth has no orientation (e.g. /leica/position)")
    a = ap.parse_args()
    os.makedirs(a.out_dir, exist_ok=True)

    gt = file_interface.read_tum_trajectory_file(a.gt)
    est = file_interface.read_tum_trajectory_file(a.est)
    gt_span = (gt.timestamps[0], gt.timestamps[-1])
    est_span = (est.timestamps[0], est.timestamps[-1])
    gt_s, est_s = sync.associate_trajectories(gt, est, max_diff=0.02)
    est_s.align(gt_s, correct_scale=False)

    err = np.linalg.norm(gt_s.positions_xyz - est_s.positions_xyz, axis=1)
    t = gt_s.timestamps - gt.timestamps[0]
    coverage = (est_span[1] - est_span[0]) / (gt_span[1] - gt_span[0])
    stats = {
        "ate_rmse_m": float(np.sqrt(np.mean(err ** 2))),
        "ate_mean_m": float(np.mean(err)),
        "ate_median_m": float(np.median(err)),
        "ate_max_m": float(np.max(err)),
        "matched_poses": int(len(err)),
        "est_poses": int(est.num_poses),
        "first_est_after_gt_start_s": float(est_span[0] - gt_span[0]),
        "coverage_of_gt_span": float(coverage),
        "path_length_gt_m": float(gt_s.path_length),
    }
    with open(os.path.join(a.out_dir, "ate.txt"), "w") as f:
        f.write(f"# {a.title}  (SE3 alignment, translation ATE"
                f"{', position-only GT' if a.position_only else ''})\n")
        for k, v in stats.items():
            f.write(f"{k}: {v:.4f}\n" if isinstance(v, float) else f"{k}: {v}\n")

    title = a.title or os.path.basename(a.est)

    fig, ax = plt.subplots(figsize=(7, 6))
    ax.plot(gt.positions_xyz[:, 0], gt.positions_xyz[:, 1], "k--", lw=1, label="ground truth")
    ax.plot(est_s.positions_xyz[:, 0], est_s.positions_xyz[:, 1], "C0", lw=1.2, label="OmniGlue-VINS (aligned)")
    ax.plot(*est_s.positions_xyz[0, :2], "go", label="start")
    ax.set_xlabel("x [m]"); ax.set_ylabel("y [m]"); ax.axis("equal"); ax.grid(alpha=.3)
    ax.set_title(f"{title} — top view, ATE RMSE {stats['ate_rmse_m']:.3f} m")
    ax.legend(); fig.tight_layout(); fig.savefig(os.path.join(a.out_dir, "trajectory_xy.png"), dpi=150)

    fig = plt.figure(figsize=(8, 7))
    ax = fig.add_subplot(projection="3d")
    g, e = gt.positions_xyz, est_s.positions_xyz
    ax.plot(g[:, 0], g[:, 1], g[:, 2], "k--", lw=1, label="ground truth")
    ax.plot(e[:, 0], e[:, 1], e[:, 2], "C0", lw=1.2, label="OmniGlue-VINS (aligned)")
    ax.scatter(*e[0], color="g", s=30, label="start")
    ax.scatter(*e[-1], color="r", s=30, label="end")
    both = np.vstack([g, e])
    mid, half = both.mean(axis=0), (both.max(axis=0) - both.min(axis=0)).max() / 2
    ax.set_xlim(mid[0] - half, mid[0] + half)
    ax.set_ylim(mid[1] - half, mid[1] + half)
    ax.set_zlim(mid[2] - half, mid[2] + half)
    ax.set_xlabel("x [m]"); ax.set_ylabel("y [m]"); ax.set_zlabel("z [m]")
    ax.set_title(f"{title} — 3D trajectory, ATE RMSE {stats['ate_rmse_m']:.3f} m")
    ax.legend(); fig.tight_layout()
    fig.savefig(os.path.join(a.out_dir, "trajectory_3d.png"), dpi=150)

    fig, ax = plt.subplots(figsize=(9, 3.5))
    ax.plot(gt.timestamps - gt.timestamps[0], gt.positions_xyz[:, 2], "k--", lw=1, label="ground truth")
    ax.plot(t, est_s.positions_xyz[:, 2], "C0", lw=1.2, label="OmniGlue-VINS")
    ax.set_xlabel("time [s]"); ax.set_ylabel("z [m]"); ax.grid(alpha=.3); ax.legend()
    ax.set_title(f"{title} — height"); fig.tight_layout()
    fig.savefig(os.path.join(a.out_dir, "trajectory_z.png"), dpi=150)

    fig, ax = plt.subplots(figsize=(9, 3.5))
    ax.plot(t, err, "C3", lw=1)
    ax.axhline(stats["ate_rmse_m"], color="k", ls=":", label=f"RMSE {stats['ate_rmse_m']:.3f} m")
    ax.set_xlabel("time [s]"); ax.set_ylabel("translation error [m]"); ax.grid(alpha=.3); ax.legend()
    ax.set_title(f"{title} — error over time"); fig.tight_layout()
    fig.savefig(os.path.join(a.out_dir, "ate_over_time.png"), dpi=150)

    for k, v in stats.items():
        print(f"{k}: {v}")


if __name__ == "__main__":
    main()
