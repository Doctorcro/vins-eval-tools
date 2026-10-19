#!/usr/bin/env python3
"""latency.py for the real-world ZED2i bags (wr_exp): same arguments and outputs,
but reads the IMU arrival times from /zed2i/zed_node/imu/data instead of /imu0.

Usage:
  latency_wr.py <timing.bag> <out_dir> [--title NAME] [--imu TOPIC]
"""
import sys

import latency

topic = "/zed2i/zed_node/imu/data"
if "--imu" in sys.argv:
    i = sys.argv.index("--imu")
    topic = sys.argv[i + 1]
    del sys.argv[i:i + 2]
latency.IMU = topic
latency.main()
