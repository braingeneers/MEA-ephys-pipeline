#!/bin/bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${REPO_DIR}/run_config.env"

if [[ ! -f "$CONFIG" ]]; then
    echo "ERROR: run_config.env not found."
    echo "Run: cp run_config.example.env run_config.env"
    echo "Then edit run_config.env"
    exit 1
fi

source "$CONFIG"

STAGE="${1:-all}"
UNIT_ID="${2:-${UNIT_ID:-}}"
INPUT_PATH="${3:-}"

if [[ ! "$UNIT_ID" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,159}$ ]]; then
    echo "ERROR: Provide a valid UNIT_ID."
    exit 1
fi

# Select computing resources
case "$STAGE" in
    all|sorting)
        ACCOUNT="${NERSC_GPU_ACCOUNT:-${NERSC_ACCOUNT:-}}"
        RESOURCE_ARGS=(--constraint=gpu --gpus=1)
        ;;
    preprocessing|analysis|reporting|export)
        ACCOUNT="${NERSC_CPU_ACCOUNT:-${NERSC_ACCOUNT:-}}"
        RESOURCE_ARGS=(--constraint=cpu)
        ;;
    *)
        echo "ERROR: Unknown stage: $STAGE"
        echo "Available stages:"
        echo "all preprocessing sorting analysis reporting export"
        exit 1
        ;;
esac

if [[ -z "$ACCOUNT" || "$ACCOUNT" == *"<"* || "$ACCOUNT" == YOUR_* ]]; then
    echo "ERROR: Configure your NERSC allocation account."
    exit 1
fi

# Create required directories
mkdir -p "$DATA_DIR" "$RESULTS_PATH" "$WORK_DIR" \
    "$LOG_DIR" "$TMPDIR" "$KACHERY_DIR"

cd "$REPO_DIR"

# Resolve optional custom input directory
if [[ -n "$INPUT_PATH" ]]; then
    INPUT_PATH="$(realpath -e "$INPUT_PATH")"
fi

echo "Submitting MEA pipeline"
echo "Stage:   $STAGE"
echo "Unit:    $UNIT_ID"
echo "Account: $ACCOUNT"
echo "Project: $PROJECT_DIR"
echo "Results: $RESULTS_PATH"

sbatch \
    --account="$ACCOUNT" \
    "${RESOURCE_ARGS[@]}" \
    --job-name="mea_${STAGE}" \
    --qos="${NERSC_QOS:-regular}" \
    --nodes=1 \
    --ntasks=1 \
    --cpus-per-task="${NERSC_CPUS:-4}" \
    --mem="${NERSC_MEM:-128G}" \
    --time="${NERSC_TIME:-03:00:00}" \
    --output="$LOG_DIR/${STAGE}_${UNIT_ID}_%j.out" \
    --error="$LOG_DIR/${STAGE}_${UNIT_ID}_%j.err" \
    scripts/submit_mea_pipeline_nersc_template.sh \
    "$STAGE" "$UNIT_ID" "$INPUT_PATH"
