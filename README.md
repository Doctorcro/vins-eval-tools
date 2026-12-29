# vins-eval-tools

Scripts to set up, run and evaluate VINS-Fusion style projects (mono + IMU, ROS Noetic).
One setup command for every dataset; EuRoC and outdoor ZED2i + RTK GPS bags are included.

## Download
The folder must be called `scripts` and sit next to the `src/` folder of your project:
```bash
cd ~/your_vins_workspace
git clone https://github.com/Doctorcro/vins-eval-tools.git scripts
```
Update later:
```bash
cd ~/your_vins_workspace/scripts && git pull
```
If your project already links this repo as a submodule (like `omniglue-vins`), follow the README of that project instead.

## What the project needs
```
your_vins_workspace/
├── src/<repo>/config/     VINS config files, e.g. euroc/euroc_mono_imu_config.yaml
├── scripts/               this repo
└── results/               created by setup_run.sh, one folder per run
```
- VINS must write `vio.csv` or publish `/vins_estimator/odometry`.
- Also needed: `unzip`, Python 3, `evo`, and ROS Noetic for reading bags.

## Use
```bash
scripts/setup_run.sh       # asks for the dataset, a run name and the sequence
```
Without questions: `scripts/setup_run.sh wr WR_case3_val case3`. Then follow [WR_RUN.md](WR_RUN.md) to run and evaluate.
Its commands use the folder `~/omniglue_ws_test`; replace it with your own workspace.

- **Data in another folder, or a new dataset:** see [datasets/TEMPLATE.conf](datasets/TEMPLATE.conf).
- **Other VINS values:** `SETUP_OVERRIDES=<file> scripts/setup_run.sh ...`, with one `key: value` per line.

| File | Purpose |
|---|---|
| `setup_run.sh` | Creates a run folder: config, ground truth, `run.env` |
| `datasets/*.conf` | Settings of each dataset |
| `to_tum.py`, `gps_to_tum.py` | Convert trajectories and ground truth to TUM format |
| `plot_results.py` | ATE and trajectory plots |
| `latency.py`, `latency_wr.py` | Real-time factor and latency (`latency_wr.py --imu TOPIC` works for any dataset) |
| `*.overrides` | Ready-made sets of VINS values |
