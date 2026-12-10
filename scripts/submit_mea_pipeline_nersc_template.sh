#!/bin/bash
#SBATCH --job-name=mea_ephys
#SBATCH --qos=regular
#SBATCH --cpus-per-task=4
#SBATCH --mem=128GB
#SBATCH --time=03:00:00
#SBATCH --output=%x_%j.out
#SBATCH --error=%x_%j.err

set -euo pipefail

REPO_DIR="${SLURM_SUBMIT_DIR}"
source "${REPO_DIR}/run_config.env"

STAGE="${1:-all}"
UNIT_ID="${2:-${UNIT_ID:-}}"
INPUT_PATH="${3:-}"

if [[ -z "$UNIT_ID" ]]; then
    echo "ERROR: Provide a unit ID."
    exit 1
fi

module load conda
source "$(conda info --base)/etc/profile.d/conda.sh"
conda activate "$CONDA_ENV"

NEXTFLOW_BIN="${REPO_DIR}/.tools/nextflow"
PARAMS_FILE="${REPO_DIR}/scripts/params_no_motion.json"

if [[ ! -x "$NEXTFLOW_BIN" ]]; then
    echo "Run bash scripts/setup_nersc.sh first."
    exit 1
fi

mkdir -p "$RESULTS_PATH" "$WORK_DIR" "$LOG_DIR" \
    "$TMPDIR" "$KACHERY_DIR" "$RESULTS_PATH/nextflow"

export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True

# Select the input required by each stage
case "$STAGE" in
    all|preprocessing)
        INPUT_PATH="${INPUT_PATH:-$DATA_DIR}"
        INPUT_ARGS=(--ecephys_path "$INPUT_PATH")
        ;;
    sorting)
        INPUT_PATH="${INPUT_PATH:-$RESULTS_PATH/preprocessing/bundles/${UNIT_ID}.prepared}"
        INPUT_ARGS=(--input_bundle "$INPUT_PATH")
        ;;
    analysis)
        INPUT_PATH="${INPUT_PATH:-$RESULTS_PATH/sorting/bundles/${UNIT_ID}.sorted}"
        INPUT_ARGS=(--input_bundle "$INPUT_PATH")
        ;;
    reporting)
        INPUT_PATH="${INPUT_PATH:-$RESULTS_PATH/analysis/bundles/${UNIT_ID}.analyzed}"
        INPUT_ARGS=(--input_bundle "$INPUT_PATH")
        ;;
    export)
        INPUT_PATH="${INPUT_PATH:-$RESULTS_PATH/reporting/bundles/${UNIT_ID}.reported}"
        INPUT_ARGS=(--input_bundle "$INPUT_PATH")
        ;;
    *)
        echo "ERROR: Invalid stage: $STAGE"
        exit 1
        ;;
esac

if [[ ! -d "$INPUT_PATH" ]]; then
    echo "ERROR: Input directory not found: $INPUT_PATH"
    exit 1
fi

# Scientific settings
EXTRA_ARGS=()

if [[ "$STAGE" == "all" || "$STAGE" == "preprocessing" ]]; then
    EXTRA_ARGS+=(--preprocessing_args="--motion skip --denoising cmr")
fi

if [[ "$STAGE" == "all" || "$STAGE" == "sorting" ]]; then
    EXTRA_ARGS+=(--params_file "$PARAMS_FILE")
    EXTRA_ARGS+=(--torch_device cuda)
fi

echo "Stage: $STAGE"
echo "Unit: $UNIT_ID"
echo "Input: $INPUT_PATH"
echo "Results: $RESULTS_PATH"

cd "$REPO_DIR/pipeline"

"$NEXTFLOW_BIN" -C nextflow_nersc_template.config \
    -log "$RESULTS_PATH/nextflow/${STAGE}_${UNIT_ID}.log" \
    run main_stages.nf \
    --stage "$STAGE" \
    --unit_id "$UNIT_ID" \
    "${INPUT_ARGS[@]}" \
    "${EXTRA_ARGS[@]}" \
    --n_jobs 1 \
    --results_path "$RESULTS_PATH" \
    -work-dir "$WORK_DIR" \
    -resume
