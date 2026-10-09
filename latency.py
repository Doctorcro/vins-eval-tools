#!/usr/bin/env python3
"""Processing-latency validation: set (data) time vs actual output time.

Record during the run (5th terminal, start before `rosbag play`):
  rosbag record -O $R/logs/timing.bag /vins_estimator/odometry /imu0

Usage:
  latency.py <timing.bag> <out_dir> [--title NAME]
  # fallback for runs recorded without /imu0 (approximate):
  latency.py <out.bag> <out_dir> --play-start logs/play_start --source-bag <dataset.bag> [--delay 2]

Set time   = wall-clock moment the data at a pose's timestamp was played
             (interpolated from the arrival times of /imu0, or estimated from
             play_start + delay in fallback mode).
Actual time = wall-clock arrival time of the pose on /vins_estimator/odometry.
Latency    = actual - set.  Processing interval = wall time between poses.

Outputs: latency.txt, latency_over_time.png, set_vs_actual_time.png,
         processing_interval.png
"""
import argparse
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import rosbag

ODOM = "/vins_estimator/odometry"
IMU = "/imu0"
BUDGET = 0.1  # s per pose: output is 10 Hz (every 2nd image of a 20 Hz camera)


def read_topic(bag, topic):
    stamp, recv = [], []
    for _, msg, t in bag.read_messages(topics=[topic]):
        stamp.append(msg.header.stamp.to_sec())
        recv.append(t.to_sec())
    return np.array(stamp), np.array(recv)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("bag")
    ap.add_argument("out_dir")
    ap.add_argument("--title", default="")
    ap.add_argument("--play-start", help="file with wall time written before rosbag play (fallback mode)")
    ap.add_argument("--source-bag", help="dataset bag that was played (fallback mode)")
    ap.add_argument("--delay", type=float, default=0.0, help="rosbag play -d value (fallback mode)")
    a = ap.parse_args()
    os.makedirs(a.out_dir, exist_ok=True)

    with rosbag.Bag(a.bag) as bag:
        o_stamp, o_recv = read_topic(bag, ODOM)
        i_stamp, i_recv = read_topic(bag, IMU)
    if len(o_stamp) < 2:
        raise SystemExit(f"no {ODOM} messages in {a.bag}")

    # keep only newly produced poses (odometry is republished per frame; ignore duplicates)
    keep = np.concatenate([[True], np.diff(o_stamp) > 0])
    o_stamp, o_recv = o_stamp[keep], o_recv[keep]

    if len(i_stamp) > 100:
        mode = "precise (/imu0 arrival times)"
        order = np.argsort(i_stamp)
        set_wall = np.interp(o_stamp, i_stamp[order], i_recv[order])
    elif a.play_start and a.source_bag:
        mode = f"APPROXIMATE (play_start + {a.delay:g} s delay)"
        with open(a.play_start) as f:
            play_start = float(f.read().strip())
        with rosbag.Bag(a.source_bag) as src:
            bag_start = src.get_start_time()
        set_wall = play_start + a.delay + (o_stamp - bag_start)
    else:
        raise SystemExit(f"{a.bag} has no {IMU}; give --play-start and --source-bag for fallback mode")

    latency = o_recv - set_wall
    t_data = o_stamp - o_stamp[0]
    interval = np.diff(o_recv)
    data_dur = o_stamp[-1] - o_stamp[0]
    proc_dur = o_recv[-1] - o_recv[0]
    rt_factor = data_dur / proc_dur
    growth = np.polyfit(t_data, latency, 1)[0]
    within = float(np.mean(interval <= BUDGET * 1.05))

    if latency.max() < 0.3 and growth < 0.01:
        verdict = "PASS (real-time: latency < 0.3 s and not growing)"
    elif latency.max() < 1.0:
        verdict = "WARN (latency < 1 s)"
    else:
        verdict = "FAIL (latency grows without bound -> not real-time)"

    stats = [
        ("mode", mode),
        ("poses", len(o_stamp)),
        ("data_duration_s", data_dur),
        ("processing_duration_s", proc_dur),
        ("real_time_factor", rt_factor),
        ("latency_first_s", latency[0]),
        ("latency_median_s", float(np.median(latency))),
        ("latency_p95_s", float(np.percentile(latency, 95))),
        ("latency_max_s", float(latency.max())),
        ("latency_last_s", latency[-1]),
        ("latency_growth_s_per_s", growth),
        ("interval_median_s", float(np.median(interval))),
        ("interval_mean_s", float(np.mean(interval))),
        ("share_within_100ms_budget", within),
        ("verdict_proposed", verdict),
    ]
    with open(os.path.join(a.out_dir, "latency.txt"), "w") as f:
        f.write(f"# {a.title}  processing latency (thresholds are proposals)\n")
        for k, v in stats:
            line = f"{k}: {v:.4f}" if isinstance(v, float) else f"{k}: {v}"
            f.write(line + "\n")
            print(line)

    title = a.title or os.path.basename(a.bag)
    note = "" if mode.startswith("precise") else "  [approximate]"

    fig, ax = plt.subplots(figsize=(9, 4))
    ax.plot(t_data, latency, "C3", lw=1.2, label="latency (actual − set)")
    ax.axhline(0, color="k", ls="--", lw=1, label="real-time (no delay)")
    ax.set_xlabel("data time [s]"); ax.set_ylabel("latency [s]"); ax.grid(alpha=.3); ax.legend()
    ax.set_title(f"{title} — latency, real-time factor {rt_factor:.2f}×{note}")
    fig.tight_layout(); fig.savefig(os.path.join(a.out_dir, "latency_over_time.png"), dpi=150)

    t0 = set_wall[0]
    fig, ax = plt.subplots(figsize=(6.5, 6))
    ax.plot(set_wall - t0, o_recv - t0, "C0", lw=1.5, label="actual output time")
    lim = set_wall[-1] - t0
    ax.plot([0, lim], [0, lim], "k--", lw=1, label="ideal (real-time)")
    ax.set_xlabel("set time: data played [s]"); ax.set_ylabel("actual time: pose produced [s]")
    ax.grid(alpha=.3); ax.legend()
    ax.set_title(f"{title} — set vs actual time{note}")
    fig.tight_layout(); fig.savefig(os.path.join(a.out_dir, "set_vs_actual_time.png"), dpi=150)

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(11, 4), gridspec_kw={"width_ratios": [3, 1]})
    ax1.plot(t_data[1:], interval * 1000, "C0", lw=0.6)
    ax1.axhline(BUDGET * 1000, color="C2", ls="--", label="real-time budget 100 ms")
    ax1.set_xlabel("data time [s]"); ax1.set_ylabel("time per pose [ms]"); ax1.grid(alpha=.3); ax1.legend()
    ax1.set_ylim(0, np.percentile(interval, 99.5) * 1000 * 1.2)
    ax1.set_title(f"{title} — processing interval")
    ax2.hist(interval * 1000, bins=60, range=(0, np.percentile(interval, 99.5) * 1000 * 1.2), color="C0")
    ax2.axvline(BUDGET * 1000, color="C2", ls="--")
    ax2.set_xlabel("time per pose [ms]"); ax2.set_ylabel("count")
    fig.tight_layout(); fig.savefig(os.path.join(a.out_dir, "processing_interval.png"), dpi=150)


if __name__ == "__main__":
    main()
