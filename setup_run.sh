#!/usr/bin/env bash
# One-command run-folder setup (handbook §1.2 Step 1) + official ground truth.
#
# Usage:  setup_run.sh                 # asks for run name and dataset
#         setup_run.sh NAME [NUMBER]   # same, without questions
#
# Creates results/NAME/{config,logs,plots}, copies the EuRoC mono+IMU config,
# sets output_path, applies scripts/setup_run.overrides (if present),
# extracts gt.tum from the dataset .zip and writes results/NAME/run.env.
set -u

DATA_ROOT="$HOME/Documents/euroc/EuRoC_Mav_dtset"
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
WS="$(dirname "$SCRIPTS")"

fail() { echo "ERROR: $*" >&2; exit 1; }

# 1) config folder of this workspace (works for any src/<repo>/config/euroc)
CFG=$(ls "$WS"/src/*/config/euroc/euroc_mono_imu_config.yaml 2>/dev/null | head -1)
[ -n "$CFG" ] || fail "no src/*/config/euroc/euroc_mono_imu_config.yaml in $WS"
C=$(dirname "$CFG")

# 2) run name
NAME="${1:-}"
[ -n "$NAME" ] || read -rp "Run name (letters, digits, _ - only): " NAME
[[ "$NAME" =~ ^[A-Za-z0-9_-]+$ ]] || fail "bad name '$NAME' (use only letters, digits, _ and -)"
R="$WS/results/$NAME"
[ -e "$R" ] && fail "$R already exists - choose another name (earlier runs are never overwritten)"

# 3) dataset: every <SEQ>.bag that has a matching <SEQ>.zip, sorted by name
# (calibration_datasets have no ground truth, so they are not listed)
mapfile -t BAGS < <(find "$DATA_ROOT" -name '*.bag' -not -path '*/calibration_datasets/*' 2>/dev/null | while read -r b; do
    [ -f "${b%.bag}.zip" ] && printf '%s\t%s\n' "$(basename "$b")" "$b"; done | sort | cut -f2)
[ ${#BAGS[@]} -gt 0 ] || fail "no .bag + .zip datasets found under $DATA_ROOT"
CHOICE="${2:-}"
if [ -z "$CHOICE" ]; then
    echo "Datasets found:"
    for i in "${!BAGS[@]}"; do printf "  %2d) %s\n" $((i+1)) "$(basename "${BAGS[$i]}" .bag)"; done
    read -rp "Choose dataset number: " CHOICE
fi
[[ "$CHOICE" =~ ^[0-9]+$ ]] && [ "$CHOICE" -ge 1 ] && [ "$CHOICE" -le ${#BAGS[@]} ] \
    || fail "'$CHOICE' is not a number between 1 and ${#BAGS[@]}"
BAG="${BAGS[$((CHOICE-1))]}"
ZIP="${BAG%.bag}.zip"
SEQ=$(basename "$BAG" .bag)

# 4) folders + config copy
mkdir -p "$R/config" "$R/logs" "$R/plots"
cp "$C/euroc_mono_imu_config.yaml" "$C/cam0_mei.yaml" "$C/cam1_mei.yaml" "$R/config/"
F="$R/config/euroc_mono_imu_config.yaml"

# 5) output_path (absolute, existing, ends with /)
sed -i "s#^output_path:.*#output_path: \"$R/\"#" "$F"

# 6) optional overrides (scripts/setup_run.overrides, or the file in $SETUP_OVERRIDES) ("key: value" per line, # starts a comment)
OV="${SETUP_OVERRIDES:-$SCRIPTS/setup_run.overrides}"   # SETUP_OVERRIDES=<file> picks another set
[ -n "${SETUP_OVERRIDES:-}" ] && [ ! -f "$OV" ] && fail "SETUP_OVERRIDES file not found: $OV"
OV_KEYS=()
if [ -f "$OV" ]; then
    while IFS= read -r line; do
        line="${line%%#*}"
        [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*):[[:space:]]*([^[:space:]]+) ]] || continue
        k="${BASH_REMATCH[1]}"; v="${BASH_REMATCH[2]}"
        sed -i "s#^$k:.*#$k: $v            \# setup_run.overrides#" "$F"
        OV_KEYS+=("$k=$v")
    done < "$OV"
fi

# 7) official ground truth, read straight from the zip (no full unzip needed)
GT_OK=0
if unzip -p "$ZIP" mav0/state_groundtruth_estimate0/data.csv > "$R/gt_data.csv" 2>/dev/null && [ -s "$R/gt_data.csv" ]; then
    python3 "$SCRIPTS/to_tum.py" gt "$R/gt_data.csv" "$R/gt.tum" >/dev/null && GT_OK=1
fi

# 8) run.env: later terminals only need  source $R/run.env
cat > "$R/run.env" <<EOF
NAME=$NAME
R=$R
BAG=$BAG
SEQ=$SEQ
WS=$WS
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
[ "$GT_OK" = 1 ] && [ "$N" -gt 0 ] && ok "gt.tum: $N poses (official ground truth)" || bad "gt.tum not created from $ZIP"
[ -f "$BAG" ] && ok "bag: $BAG" || bad "bag missing: $BAG"
echo
if [ "$FAILED" = 0 ]; then
    echo "Setup done. Run folder: $R"
    echo "In every terminal for Steps 2-3, first type:"
    echo "  source $R/run.env"
    echo "This sets \$NAME, \$R and \$BAG for the handbook commands."
else
    echo "Setup has FAILED checks - do not start the run; show this output to Claude."
    exit 1
fi
