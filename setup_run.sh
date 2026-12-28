#!/usr/bin/env bash
# One-command run-folder setup for every dataset described in scripts/datasets/.
#
# Usage:  setup_run.sh                          # asks for everything
#         setup_run.sh DATASET [NAME [SEQ]]     # asks only for what is missing
#   e.g.  setup_run.sh euroc MH01_val MH_01_easy
#         setup_run.sh wr WR_case3_val case3
#   Older form, still works for EuRoC:  setup_run.sh NAME NUMBER
#
# New dataset, or data in another folder: see datasets/TEMPLATE.conf.
# Changed VINS values: SETUP_OVERRIDES=<file> setup_run.sh ...  ("key: value" per line)
#
# Creates results/NAME/{config,logs,plots}, copies the VINS config, sets output_path,
# applies the overrides, makes gt.tum and writes results/NAME/run.env.
# The dataset itself is only read, never copied or changed.
set -u
shopt -s nullglob globstar

SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
WS="$(dirname "$SCRIPTS")"

fail() { echo "ERROR: $*" >&2; exit 1; }

# 1) dataset -> its settings file
DATASETS=()
for f in "$SCRIPTS"/datasets/*.conf; do
    n=$(basename "$f" .conf); [ "$n" = TEMPLATE ] || DATASETS+=("$n")
done
[ ${#DATASETS[@]} -gt 0 ] || fail "no dataset files in $SCRIPTS/datasets"
if [ $# -eq 2 ] && [ ! -f "$SCRIPTS/datasets/$1.conf" ] && [[ "$2" =~ ^[0-9]+$ ]]; then
    set -- euroc "$@"                                  # older form: NAME NUMBER
fi
[ $# -le 3 ] || fail "too many arguments (usage: setup_run.sh DATASET NAME SEQ)"
DATASET="${1:-}"
[ -n "$DATASET" ] || read -rp "Dataset (${DATASETS[*]}): " DATASET
[[ " ${DATASETS[*]} " == *" $DATASET "* ]] || fail "unknown dataset '$DATASET' (known: ${DATASETS[*]})"
[[ "$DATASET" =~ ^[a-z][a-z0-9_]*$ ]] || fail "rename datasets/$DATASET.conf: only small letters, digits and _"
CONF="$SCRIPTS/datasets/$DATASET.conf"

DATA_ROOT= BAG_PATTERN= GT_PATTERN= EXCLUDE= GT_TYPE= CONFIG= SEQ_ORDER= PLOT_FLAGS= EVO_FLAGS=
. "$CONF" || fail "cannot read $CONF"
ROOT_VAR="${DATASET^^}_ROOT"
unset "$ROOT_VAR"
if [ -f "$SCRIPTS/local.conf" ]; then . "$SCRIPTS/local.conf" || fail "cannot read $SCRIPTS/local.conf"; fi
DATA_ROOT="${!ROOT_VAR:-$DATA_ROOT}"
for k in DATA_ROOT BAG_PATTERN GT_PATTERN GT_TYPE CONFIG; do [ -n "${!k}" ] || fail "$k is empty in $CONF"; done
case "$GT_TYPE" in euroc_zip|gps_csv|tum) ;; *) fail "unknown GT_TYPE '$GT_TYPE' in $CONF";; esac
BAG_FILE="${BAG_PATTERN##*/}"
[[ "$BAG_FILE" == *"{SEQ}"* ]] || fail "the file name in BAG_PATTERN must contain {SEQ} ($CONF)"
[ -d "$DATA_ROOT" ] || fail "data folder not found: $DATA_ROOT
  If the $DATASET data is somewhere else, put this line in $SCRIPTS/local.conf:
  $ROOT_VAR=\"/path/to/the/data\""

# VINS config, plus the camera files and IMU topic named in it
CFGS=("$WS"/src/*/config/$CONFIG)
[ ${#CFGS[@]} -gt 0 ] || fail "no src/*/config/$CONFIG in $WS"
CFG_SRC="${CFGS[0]}"
C=$(dirname "$CFG_SRC")
yaml() { sed -n "s/^$1:[[:space:]]*\"\{0,1\}\([^\"#[:space:]]*\).*/\1/p" "$CFG_SRC" | head -1; }
IMU_TOPIC=$(yaml imu_topic)
[ -n "$IMU_TOPIC" ] || fail "no imu_topic in $CFG_SRC"
CALIBS=()
for k in cam0_calib cam1_calib; do
    v=$(yaml $k); [ -n "$v" ] || continue
    [ -f "$C/$v" ] || fail "camera file $C/$v ($k) is missing"
    CALIBS+=("$C/$v")
done
[ ${#CALIBS[@]} -gt 0 ] || fail "no cam0_calib in $CFG_SRC"

# 2) run name
NAME="${2:-}"
[ -n "$NAME" ] || read -rp "Run name (letters, digits, _ - only): " NAME
[[ "$NAME" =~ ^[A-Za-z0-9_-]+$ ]] || fail "bad name '$NAME' (use only letters, digits, _ and -)"
R="$WS/results/$NAME"
[ -e "$R" ] && fail "$R already exists - choose another name (earlier runs are never overwritten)"

# 3) sequence: every bag that has matching ground truth
# find_files PATTERN SEQ -> matching paths inside DATA_ROOT, one per line
find_files() ( cd "$DATA_ROOT" || exit; IFS=
    for p in ${1//"{SEQ}"/$2}; do
        [[ -n "$EXCLUDE" && "$p" == $EXCLUDE ]] || printf '%s\n' "$p"; done )
FOUND=()
while IFS= read -r b; do
    s="${b##*/}"; s="${s#"${BAG_FILE%%"{SEQ}"*}"}"; s="${s%"${BAG_FILE#*"{SEQ}"}"}"
    [ -n "$(find_files "$GT_PATTERN" "$s")" ] && FOUND+=("$s")
done < <(find_files "$BAG_PATTERN" '*' | sort -V)
[ ${#FOUND[@]} -gt 0 ] || fail "no bag with matching ground truth under $DATA_ROOT
  expected: $BAG_PATTERN and $GT_PATTERN"
read -r -d '' -a SEQS <<< "$SEQ_ORDER"                 # fixed numbers first ...
FIXED=${#SEQS[@]}
for s in "${FOUND[@]}"; do [[ " ${SEQS[*]} " == *" $s "* ]] || SEQS+=("$s"); done   # ... then the rest
CHOICE="${3:-}"
LIMIT=$FIXED
if [ -z "$CHOICE" ]; then
    echo "Sequences found:"
    for i in "${!SEQS[@]}"; do
        [[ " ${FOUND[*]} " == *" ${SEQS[$i]} "* ]] && printf "  %2d) %s\n" $((i+1)) "${SEQS[$i]}"; done
    read -rp "Choose a number or name: " CHOICE
    LIMIT=${#SEQS[@]}
fi
SEQ="$CHOICE"
if [[ "$CHOICE" =~ ^[0-9]{1,4}$ ]] && [[ " ${FOUND[*]} " != *" $CHOICE "* ]]; then
    n=$((10#$CHOICE))
    [ "$n" -ge 1 ] && [ "$n" -le "$LIMIT" ] || fail "no sequence number $CHOICE (found: ${FOUND[*]})"
    SEQ="${SEQS[$((n-1))]}"
fi
[ -n "$SEQ" ] && [[ " ${FOUND[*]} " == *" $SEQ "* ]] || fail "sequence '$SEQ' not found (found: ${FOUND[*]})"
one_file() {   # PATTERN -> the single matching file
    local m; mapfile -t m < <(find_files "$1" "$SEQ")
    [ ${#m[@]} -eq 1 ] || fail "expected 1 file for $SEQ, found ${#m[@]}: ${m[*]}"
    printf '%s\n' "$DATA_ROOT/${m[0]}"
}
BAG=$(one_file "$BAG_PATTERN") || exit 1
GT=$(one_file "$GT_PATTERN") || exit 1

OV="${SETUP_OVERRIDES:-}"
[ -n "$OV" ] && [ ! -f "$OV" ] && fail "SETUP_OVERRIDES file not found: $OV"

# 4) folders + config copy
mkdir -p "$R/config" "$R/logs" "$R/plots"
cp "$CFG_SRC" "${CALIBS[@]}" "$R/config/"
F="$R/config/$(basename "$CFG_SRC")"

# 5) output_path (absolute, existing, ends with /)
sed -i "s#^output_path:.*#output_path: \"$R/\"#" "$F"

# 6) optional overrides ("key: value" per line, # starts a comment)
OV_KEYS=()
if [ -n "$OV" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%%#*}"
        [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*):[[:space:]]*([^[:space:]]+) ]] || continue
        k="${BASH_REMATCH[1]}"; v="${BASH_REMATCH[2]}"
        sed -i "s#^$k:.*#$k: $v            \# setup_run.overrides#" "$F"
        OV_KEYS+=("$k=$v")
    done < "$OV"
fi

# 7) ground truth -> gt.tum
GT_OK=0
case "$GT_TYPE" in
    euroc_zip)   # read straight from the zip (no full unzip needed)
        unzip -p "$GT" mav0/state_groundtruth_estimate0/data.csv > "$R/gt_data.csv" 2>/dev/null \
            && python3 "$SCRIPTS/to_tum.py" gt "$R/gt_data.csv" "$R/gt.tum" >/dev/null && GT_OK=1 ;;
    gps_csv)     # position only; also writes gt_info.txt
        python3 "$SCRIPTS/gps_to_tum.py" "$GT" "$R/gt.tum" >/dev/null && GT_OK=1 ;;
    tum)
        cp "$GT" "$R/gt.tum" && GT_OK=1 ;;
esac

# 8) run.env: later terminals only need  source $R/run.env
for k in NAME R BAG SEQ WS CFG IMU_TOPIC DATASET PLOT_FLAGS EVO_FLAGS; do
    [ "$k" = CFG ] && v="$F" || v="${!k}"
    printf '%s=%q\n' "$k" "$v"
done > "$R/run.env"

# 9) checks
FAILED=0
ok()  { echo "  [OK]   $*"; }
bad() { echo "  [FAIL] $*"; FAILED=1; }
echo
echo "Checks for $NAME ($DATASET, $SEQ):"
OP=$(grep '^output_path' "$F" | cut -d'"' -f2)
[ "$OP" = "$R/" ] && ok "output_path = $OP" || bad "output_path line is '$OP'"
[ -d "$OP" ] && ok "output folder exists" || bad "output folder missing"
for kv in "${OV_KEYS[@]}"; do
    k="${kv%%=*}"; v="${kv#*=}"
    grep -q "^$k: $v " "$F" && ok "override $k: $v" || bad "override $k not applied (key missing in config?)"
done
N=0; [ -f "$R/gt.tum" ] && N=$(wc -l < "$R/gt.tum")
[ "$GT_OK" = 1 ] && [ "$N" -gt 0 ] && ok "gt.tum: $N poses ($GT_TYPE)" || bad "gt.tum not created from $GT"
[ -f "$BAG" ] && ok "bag: $BAG" || bad "bag missing: $BAG"
ok "IMU topic: $IMU_TOPIC"
echo
if [ "$FAILED" = 0 ]; then
    echo "Setup done. Run folder: $R"
    echo "In every terminal, first type:"
    echo "  source $R/run.env"
    echo "This sets \$NAME, \$R, \$BAG, \$CFG and \$IMU_TOPIC for the run commands."
else
    echo "Setup has FAILED checks - do not start the run; show this output to Claude."
    exit 1
fi
