#!/usr/bin/env bash
# One-command run-folder setup for the real-world ZED2i bags (wr_exp), same idea as setup_run.sh.
#
# Usage:  setup_run_wr.sh                 # asks for run name and case
#         setup_run_wr.sh NAME [CASE]     # same, without questions (CASE = 1..9)
#
# Creates results/NAME/{config,logs,plots}, copies the ZED2i mono+IMU config,
# sets output_path, applies $SETUP_OVERRIDES (if given),
# converts the RTK GPS ground truth to gt.tum and writes results/NAME/run.env.
set -u

DATA_ROOT="$HOME/Documents/wr_exp"
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
WS="$(dirname "$SCRIPTS")"

fail() { echo "ERROR: $*" >&2; exit 1; }

# 1) config folder of this workspace
CFG_SRC=$(ls "$WS"/src/*/config/zed2i/zed2i_mono_imu_left.yaml 2>/dev/null | head -1)
[ -n "$CFG_SRC" ] || fail "no src/*/config/zed2i/zed2i_mono_imu_left.yaml in $WS"
C=$(dirname "$CFG_SRC")

# 2) run name
NAME="${1:-}"
[ -n "$NAME" ] || read -rp "Run name (letters, digits, _ - only): " NAME
[[ "$NAME" =~ ^[A-Za-z0-9_-]+$ ]] || fail "bad name '$NAME' (use only letters, digits, _ and -)"
R="$WS/results/$NAME"
[ -e "$R" ] && fail "$R already exists - choose another name (earlier runs are never overwritten)"

# 3) dataset: every caseN.bag that has a matching groundtruth_caseN_raw.csv
mapfile -t CASES < <(ls "$DATA_ROOT"/bag/case*.bag 2>/dev/null | while read -r b; do
    n=$(basename "$b" .bag); n=${n#case}
    [ -f "$DATA_ROOT/groundtruth/groundtruth_case${n}_raw.csv" ] && echo "$n"; done | sort -n)
[ ${#CASES[@]} -gt 0 ] || fail "no caseN.bag + groundtruth_caseN_raw.csv found under $DATA_ROOT"
CHOICE="${2:-}"
if [ -z "$CHOICE" ]; then
    echo "Cases found: ${CASES[*]}"
    read -rp "Choose case number: " CHOICE
fi
[[ " ${CASES[*]} " == *" $CHOICE "* ]] || fail "'$CHOICE' is not one of: ${CASES[*]}"
SEQ="case$CHOICE"
BAG="$DATA_ROOT/bag/$SEQ.bag"
GTCSV="$DATA_ROOT/groundtruth/groundtruth_${SEQ}_raw.csv"

# 4) folders + config copy
mkdir -p "$R/config" "$R/logs" "$R/plots"
cp "$C/zed2i_mono_imu_left.yaml" "$C/left.yaml" "$C/right.yaml" "$R/config/"
F="$R/config/zed2i_mono_imu_left.yaml"

# 5) output_path (absolute, existing, ends with /)
sed -i "s#^output_path:.*#output_path: \"$R/\"#" "$F"

# 6) optional overrides ($SETUP_OVERRIDES=<file>, "key: value" per line, # starts a comment)
OV="${SETUP_OVERRIDES:-}"
[ -n "$OV" ] && [ ! -f "$OV" ] && fail "SETUP_OVERRIDES file not found: $OV"
OV_KEYS=()
if [ -n "$OV" ]; then
    while IFS= read -r line; do
        line="${line%%#*}"
        [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*):[[:space:]]*([^[:space:]]+) ]] || continue
        k="${BASH_REMATCH[1]}"; v="${BASH_REMATCH[2]}"
        sed -i "s#^$k:.*#$k: $v            \# setup_run.overrides#" "$F"
        OV_KEYS+=("$k=$v")
    done < "$OV"
fi

# 7) RTK GPS ground truth -> gt.tum (position only) + gt_info.txt
GT_OK=0
python3 "$SCRIPTS/gps_to_tum.py" "$GTCSV" "$R/gt.tum" >/dev/null && GT_OK=1

# 8) run.env: later terminals only need  source $R/run.env
cat > "$R/run.env" <<EOF
NAME=$NAME
R=$R
BAG=$BAG
SEQ=$SEQ
WS=$WS
CFG=$F
IMU_TOPIC=/zed2i/zed_node/imu/data
EOF

# 9) checks
FAILED=0
ok()  { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; FAILED=1; }
echo
echo "Checks for $NAME ($SEQ):"
OP=$(grep '^output_path' "$F" | cut -d'"' -f2)
[ "$OP" = "$R/" ] && ok "output_path = $OP" || bad "output_path line is '$OP'"
[ -d "$OP" ] && ok "output folder exists" || bad "output folder missing"
for kv in "${OV_KEYS[@]}"; do
    k="${kv%%=*}"; v="${kv#*=}"
    grep -q "^$k: $v " "$F" && ok "override $k: $v" || bad "override $k not applied (key missing in config?)"
done
N=0; [ -f "$R/gt.tum" ] && N=$(wc -l < "$R/gt.tum")
[ "$GT_OK" = 1 ] && [ "$N" -gt 0 ] && ok "gt.tum: $N poses (RTK GPS, position only; see gt_info.txt)" \
    || bad "gt.tum not created from $GTCSV"
[ -f "$BAG" ] && ok "bag: $BAG" || bad "bag missing: $BAG"
echo
if [ "$FAILED" = 0 ]; then
    echo "Setup done. Run folder: $R"
    echo "In every terminal, first type:"
    echo "  source $R/run.env"
    echo "This sets \$NAME, \$R, \$BAG, \$CFG and \$IMU_TOPIC for the WR_RUN.md commands."
else
    echo "Setup has FAILED checks - do not start the run; show this output to Claude."
    exit 1
fi
