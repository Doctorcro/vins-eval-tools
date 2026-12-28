# Real-world (wr_exp) run

The same commands work for every dataset: only the setup line and the run name change.
Other datasets, or data in another folder: see `datasets/TEMPLATE.conf`.

Data: `~/Documents/wr_exp/bag/caseN.bag` (N = 1..9), ground truth `~/Documents/wr_exp/groundtruth/groundtruth_caseN_raw.csv` (RTK GPS).
Bags are 6–8 min long, so at ~0.45× real-time expect 15+ min per run.

## Setup (once, any terminal)
```bash
~/omniglue_ws_test/scripts/setup_run.sh
```
It asks for the dataset (`wr`), a run name (`WR_case1_val`) and the sequence (`case1`, from a list).
Use exactly the same run name, including capital letters, in the commands below.
Without questions: `setup_run.sh wr WR_case1_val case1`.

All checks must show `[OK]`. For wr, `gt_info.txt` in the run folder shows the GPS quality (RTK fixed / float).

## Terminal 1: roscore
```bash
source /opt/ros/noetic/setup.bash && roscore
```

## Terminal 2: OmniGlue-VINS
```bash
source ~/omniglue_ws_test/results/WR_case1_val/run.env
source ~/omniglue_ws_test/devel/setup.bash
rospack find vins
rosrun vins vins_node $CFG 2>&1 | tee $R/logs/vins.log
```
`rospack find vins` must show /home/chi/omniglue_ws_test/... ; then wait for all ONNX models ready.

## Terminal 3 (optional): rviz
```bash
source ~/omniglue_ws_test/devel/setup.bash && roslaunch vins vins_rviz.launch
```

## Terminal 5: recorder — start before Terminal 4
```bash
source ~/omniglue_ws_test/results/WR_case1_val/run.env
source /opt/ros/noetic/setup.bash
rosbag record -O $R/logs/timing.bag /vins_estimator/odometry $IMU_TOPIC
```

## Terminal 4: play the bag
```bash
source ~/omniglue_ws_test/results/WR_case1_val/run.env
source /opt/ros/noetic/setup.bash
date +%s.%N > $R/logs/play_start && rosbag play "$BAG" && date +%s.%N > $R/logs/play_end
```
To stop: wait until `logs/vins.log` stops growing (VINS still catching up after the bag ends),
then Ctrl+C in Terminal 5 first, then Terminals 2 and 1.

## Validation
```bash
source ~/omniglue_ws_test/results/WR_case1_val/run.env
cd $R
source /opt/ros/noetic/setup.bash
S=~/omniglue_ws_test/scripts

grep -a -c "ONNX model" logs/vins.log
python3 $S/to_tum.py vio vio.csv est.tum
python3 $S/plot_results.py gt.tum est.tum plots --title "$NAME" $PLOT_FLAGS
evo_ape tum gt.tum est.tum -a $EVO_FLAGS
python3 $S/latency_wr.py logs/timing.bag plots --title "$NAME" --imu $IMU_TOPIC
```

## Reading the results
- **Real-time factor / latency:** same meaning as EuRoC (does not use ground truth).
- **ATE RMSE:** position only, against RTK GPS (~1–2 cm when fixed, worse when float/DGPS — see `gt_info.txt`).
  Paths are 1–2 km, so compare cases with each other and with `wr_exp/csv/outdoor`, not with EuRoC numbers.
