#!/usr/bin/env python3
"""Convert VINS output and EuRoC ground truth to TUM format.

TUM line: timestamp[s] tx ty tz qx qy qz qw

Usage:
  to_tum.py vio  <vio.csv> <out.tum>            # VINS vio.csv: ts_ns,px,py,pz,qw,qx,qy,qz,...
  to_tum.py leica <euroc.bag> <out.tum>         # /leica/position (position only, identity rotation)
  to_tum.py gt   <state_groundtruth_estimate0/data.csv> <out.tum>   # EuRoC ASL ground truth
  to_tum.py odom <timing.bag> <out.tum>         # /vins_estimator/odometry recorded by rosbag record
"""
import sys


def vio_to_tum(src, dst):
    n = 0
    with open(src) as f, open(dst, "w") as out:
        for line in f:
            v = [x for x in line.strip().split(",") if x != ""]
            if len(v) < 8:
                continue
            t = float(v[0]) * 1e-9
            px, py, pz, qw, qx, qy, qz = map(float, v[1:8])
            out.write(f"{t:.9f} {px} {py} {pz} {qx} {qy} {qz} {qw}\n")
            n += 1
    return n


def leica_to_tum(bag_path, dst, topic="/leica/position"):
    import rosbag
    n = 0
    with rosbag.Bag(bag_path) as bag, open(dst, "w") as out:
        for _, msg, _ in bag.read_messages(topics=[topic]):
            p = msg.point
            out.write(f"{msg.header.stamp.to_sec():.9f} {p.x} {p.y} {p.z} 0 0 0 1\n")
            n += 1
    return n


def odom_to_tum(bag_path, dst, topic="/vins_estimator/odometry"):
    # Same poses VINS writes to vio.csv; use when vio.csv is missing.
    import rosbag
    n, last = 0, None
    with rosbag.Bag(bag_path) as bag, open(dst, "w") as out:
        for _, msg, _ in bag.read_messages(topics=[topic]):
            t = msg.header.stamp.to_sec()
            if last is not None and t <= last:
                continue
            last = t
            p, q = msg.pose.pose.position, msg.pose.pose.orientation
            out.write(f"{t:.9f} {p.x} {p.y} {p.z} {q.x} {q.y} {q.z} {q.w}\n")
            n += 1
    return n


def gt_to_tum(src, dst):
    # #timestamp[ns], p_x, p_y, p_z, q_w, q_x, q_y, q_z, ...
    n = 0
    with open(src) as f, open(dst, "w") as out:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            v = line.strip().split(",")
            t = float(v[0]) * 1e-9
            px, py, pz, qw, qx, qy, qz = map(float, v[1:8])
            out.write(f"{t:.9f} {px} {py} {pz} {qx} {qy} {qz} {qw}\n")
            n += 1
    return n


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("vio", "leica", "gt", "odom"):
        sys.exit(__doc__)
    fn = {"vio": vio_to_tum, "leica": leica_to_tum, "gt": gt_to_tum, "odom": odom_to_tum}[sys.argv[1]]
    print(f"{sys.argv[3]}: {fn(sys.argv[2], sys.argv[3])} poses")
