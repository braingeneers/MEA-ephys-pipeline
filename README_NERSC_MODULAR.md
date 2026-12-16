
# MEA Electrophysiology Pipeline on NERSC

This guide explains how to set up and run the modular MEA electrophysiology pipeline on NERSC Perlmutter.

Guide and validation notes contributed by [Varda Singhal](https://github.com/Varda006/MEA-ephys-pipeline_UCD/blob/705586f2a6ccb80f921e9a9e9952f305adbb1dbd/README_NERSC.md).
The commands below use the candidate launcher and conversion profile from her
pinned checkout in [Step 2](#step-2-clone-the-repository). A fresh-checkout
Perlmutter smoke test is pending for that launcher. The Braingeneers checkout
has its own [NERSC setup and launcher](README_NERSC.md).

## Choose your workflow

| Route | Starting input | Workflow |
|---|---|---|
| [Route 1](#route-1-run-the-complete-pipeline) | NWB | Run all scientific stages |
| [Route 2](#route-2-run-individual-stages) | NWB or previous stage output | Run individual stages |
| [Route 3](#route-3-maxwell-hdf5-conversion) | Maxwell HDF5 | Convert to NWB and run scientific stages |

Complete the initial setup below before selecting a workflow.

---

## 1. Prerequisites

You will need:

- An active NERSC account
- Access to Perlmutter
- A CPU and/or GPU project allocation
- Sufficient scratch storage for input data, intermediate files and results

No manual installation of Docker, Java, Nextflow or scientific Python packages is required.

The pipeline uses the following container runtimes and Nextflow versions:

| Workflow | Nextflow version | Container runtime |
|---|---|---|
| NWB scientific stages | 23.08.0-edge | Shifter |
| Maxwell HDF5 conversion | 26.04.6 | Podman HPC |

The required Nextflow versions and Podman HPC wrapper are installed automatically during setup.

---

## 2. Initial setup

This section only needs to be completed once per installation.

### Step 1: Connect to NERSC

```bash
ssh YOUR_USERNAME@perlmutter.nersc.gov
```

### Step 2: Clone the repository

```bash
cd "$SCRATCH"

git clone -b feature/modular-ks4 \
    https://github.com/Varda006/MEA-ephys-pipeline_UCD.git

cd MEA-ephys-pipeline_UCD
git checkout --detach 705586f2a6ccb80f921e9a9e9952f305adbb1dbd
```

### Step 3: Set up the environment

```bash
bash scripts/setup_nersc.sh
```

The setup script automatically:

- Loads the NERSC Conda module
- Initializes required Git submodules
- Creates or updates the Conda environment
- Installs Python 3.11 and Java 17
- Installs Nextflow 23.08.0-edge for scientific stages
- Installs Nextflow 26.04.6 for Maxwell conversion
- Creates the Podman HPC wrapper
- Verifies installed software versions

The default Conda environment is `env_ephys`.

To create a separate environment instead:

```bash
CONDA_ENV=env_ephys_custom bash scripts/setup_nersc.sh
```

If using a custom environment, update `CONDA_ENV` in `run_config.env` to match.

The installed workflow tools are organized as follows:

```text
.tools/
├── nextflow
├── nextflow26/
│   └── nextflow
└── bin/
    └── podman
```

### Step 4: Configure your project

```bash
cp run_config.example.env run_config.env

nano run_config.env
```

Update the following values:

```bash
export NERSC_CPU_ACCOUNT="YOUR_CPU_ACCOUNT"
export NERSC_GPU_ACCOUNT="YOUR_GPU_ACCOUNT"

export PROJECT_DIR="$SCRATCH/mea_pipeline_run"

export UNIT_ID="recording_01"
```

| Setting | Description |
|---|---|
| NERSC_CPU_ACCOUNT | Your CPU allocation |
| NERSC_GPU_ACCOUNT | Your GPU allocation |
| PROJECT_DIR | Directory containing data and results |
| UNIT_ID | Unique identifier for your recording |
| CONDA_ENV | Conda environment created during setup |

Only the allocation required for your selected workflow needs to be configured.

To check your available allocations:

```bash
sacctmgr show assoc user="$USER"
```

### Step 5: Configure computing resources

The following starting defaults are provided in `run_config.env`:

```bash
export NERSC_QOS=regular
export NERSC_CPUS=4
export NERSC_MEM=128G
export NERSC_TIME=03:00:00
```

Adjust these according to your recording size, processing requirements, selected CPU or GPU allocation and permitted NERSC resource limits.

The optimal resource settings for the modular workflow are still undergoing validation.

The Slurm CPU request and the packer's `CO_CPUS` worker count are separate.
The candidate Shifter profile does not set `CO_CPUS` from the Slurm allocation.
The packer defaults to one worker when its task environment does not set it.

### Step 6: Prepare your input data

For NWB input:

```bash
source run_config.env

mkdir -p "$DATA_DIR"

cp /path/to/your_recording.nwb "$DATA_DIR/"
```

For raw Maxwell HDF5 input, follow the data preparation instructions in Route 3.

Use a separate project or input directory for each independent recording session.

Your project directory will have the following structure:

```text
mea_pipeline_run/
├── data/
├── results/
├── nextflow_work/
├── logs/
└── tmp/
```

The remaining directories are created automatically when the scientific pipeline is submitted.

---

## Route 1: Run the complete pipeline

**Input:** NWB recording session

**Execution:**

```text
NWB
  ↓
Preprocessing
  ↓
Kilosort4 spike sorting
  ↓
Analysis
  ↓
Reporting
  ↓
Final NWB export
```

From the repository root, run:

```bash
bash scripts/run_nersc.sh all
```

The launcher submits the workflow using your GPU allocation.

All five scientific stages are executed in sequence, with intermediate outputs verified before being passed to subsequent stages.

Final output:

```text
$RESULTS_PATH/export/bundles/<UNIT_ID>.exported/
```

---

## Route 2: Run individual stages

Each scientific stage can be executed independently.

This is useful when you want to:

- Inspect intermediate results
- Run only the required stages
- Continue from a previously completed stage
- Use CPU and GPU allocations separately
- Troubleshoot a particular stage

### Quick command reference

| Stage | Command | Allocation |
|---|---|---|
| Preprocessing | `bash scripts/run_nersc.sh preprocessing` | CPU |
| Spike sorting | `bash scripts/run_nersc.sh sorting` | GPU |
| Analysis | `bash scripts/run_nersc.sh analysis` | CPU |
| Reporting | `bash scripts/run_nersc.sh reporting` | CPU |
| NWB export | `bash scripts/run_nersc.sh export` | CPU |

Wait for each required preceding stage to complete successfully before submitting the next stage.

### Stage 1: Preprocessing

Run:

```bash
bash scripts/run_nersc.sh preprocessing
```

Input:

```text
$DATA_DIR/
```

Performs:

- Recording identification
- Job dispatch
- Recording preprocessing
- Filtering and denoising
- Prepared recording verification

Output:

```text
$RESULTS_PATH/preprocessing/bundles/<UNIT_ID>.prepared/
```

### Stage 2: Kilosort4 spike sorting

Run:

```bash
bash scripts/run_nersc.sh sorting
```

Input:

```text
$RESULTS_PATH/preprocessing/bundles/<UNIT_ID>.prepared/
```

Performs Kilosort4 spike sorting using a GPU.

Output:

```text
$RESULTS_PATH/sorting/bundles/<UNIT_ID>.sorted/
```

### Stage 3: Analysis

Run:

```bash
bash scripts/run_nersc.sh analysis
```

Input:

```text
$RESULTS_PATH/sorting/bundles/<UNIT_ID>.sorted/
```

Performs:

- Postprocessing
- Quality metrics calculation
- Automated curation
- Visualization
- Results collection

Output:

```text
$RESULTS_PATH/analysis/bundles/<UNIT_ID>.analyzed/
```

### Stage 4: Reporting

Run:

```bash
bash scripts/run_nersc.sh reporting
```

Input:

```text
$RESULTS_PATH/analysis/bundles/<UNIT_ID>.analyzed/
```

Generates:

- Waveform plots
- Unit location plots
- Quality metrics
- Curation reports
- Spike times
- Burst detection results
- Network activity plots

Output:

```text
$RESULTS_PATH/reporting/bundles/<UNIT_ID>.reported/
```

### Stage 5: Final NWB export

Run:

```bash
bash scripts/run_nersc.sh export
```

Input:

```text
$RESULTS_PATH/reporting/bundles/<UNIT_ID>.reported/
```

Generates the final derived NWB outputs.

Output:

```text
$RESULTS_PATH/export/bundles/<UNIT_ID>.exported/
```

The original and derived NWB files are retained separately.

### Use an existing stage output

By default, the launcher automatically identifies the required input using your project directory and unit ID.

To provide an existing bundle from another project:

```bash
bash scripts/run_nersc.sh sorting \
    recording_01 \
    /absolute/path/to/recording_01.prepared
```

The general syntax is:

```bash
bash scripts/run_nersc.sh STAGE UNIT_ID INPUT_DIRECTORY
```

Keep the unit ID consistent with the input bundle.

Ensure the input directory is accessible inside the Shifter container when using a bundle outside the configured project directory.

For additional information, see:

- [Scientific stages](docs/SCIENTIFIC_STAGES.md)
- [Process settings](docs/MODULAR_PROCESSES.md)
- [Portable output bundles](docs/PORTABLE_BUNDLES.md)

### Run a stage interactively

For testing, debugging or monitoring a stage directly, you can use an interactive NERSC allocation instead of submitting a batch job.

From the repository root:

```bash
source run_config.env

salloc --account="$NERSC_CPU_ACCOUNT" \
    --constraint=cpu \
    --qos=shared_interactive \
    --nodes=1 \
    --cpus-per-task="$NERSC_CPUS" \
    --mem="$NERSC_MEM" \
    --time="$NERSC_TIME"
```

Once the compute node is allocated, run preprocessing:

```bash
SLURM_SUBMIT_DIR="$PWD" \
    bash scripts/submit_mea_pipeline_nersc_template.sh preprocessing
```

Replace `preprocessing` with `analysis`, `reporting` or `export` to run another CPU stage, provided its required input bundle is available.

For sorting or the complete pipeline, request a GPU allocation instead.

For example:

```bash
salloc --account="$NERSC_GPU_ACCOUNT" \
    --constraint=gpu \
    --gpus=1 \
    --qos=interactive \
    --nodes=1 \
    --cpus-per-task="$NERSC_CPUS" \
    --mem="$NERSC_MEM" \
    --time="$NERSC_TIME"
```

Adjust the GPU count, QOS, CPU count and memory according to the limits of your allocation. This modular GPU allocation example requires further validation.

Once allocated, run spike sorting:

```bash
SLURM_SUBMIT_DIR="$PWD" \
    bash scripts/submit_mea_pipeline_nersc_template.sh sorting
```

When finished, release the interactive allocation:

```bash
exit
```

---

## Route 3: Maxwell HDF5 conversion

**Input:** Raw Maxwell HDF5 recording

The Maxwell conversion workflow supports MaxOne and MaxTwo recordings.

```text
Raw Maxwell HDF5
  ↓
NWB conversion
  ↓
Verified converted recording
  ↓
Preprocessing
  ↓
Kilosort4 spike sorting
  ↓
Analysis
  ↓
Reporting
  ↓
Final NWB export
```

Users can perform conversion independently or continue with the scientific stages.

On NERSC, conversion uses Nextflow 26.04.6 and Podman HPC, while the downstream scientific stages use Nextflow 23.08.0-edge and Shifter.

Both Nextflow versions and the Podman HPC wrapper are installed automatically by `scripts/setup_nersc.sh`.

### Step 1: Prepare your project

From the repository root:

```bash
source run_config.env

export CONVERSION_DIR="$PROJECT_DIR/conversion"

mkdir -p "$DATA_DIR" "$TMPDIR" "$RESULTS_PATH" \
    "$WORK_DIR" "$RESULTS_PATH/nextflow" \
    "$CONVERSION_DIR/config" "$CONVERSION_DIR/results"

cp /path/to/data.raw.h5 "$DATA_DIR/"
```

The project directory will contain:

```text
mea_pipeline_run/
├── data/
│   └── data.raw.h5
├── conversion/
│   ├── config/
│   ├── results/
│   └── nextflow_work/
├── results/
├── nextflow_work/
├── logs/
└── tmp/
```

Conversion and scientific workflow directories are kept separate.

### Step 2: Prepare conversion configuration files

The existing Maxwell conversion interface supports three JSON configuration files:

| File | Purpose |
|---|---|
| recordings.json | Raw recording locations and Maxwell device types |
| unit-bindings.json | Recording or well selection and unique unit identifiers |
| conversion.json | Conversion settings and output locations |

For complete input definitions, refer to the maintained documentation:

- [Maxwell conversion](docs/MAXWELL_CONVERSION.md)
- [Converter source](docs/CONVERTER_SOURCE.md)

The following examples describe a single MaxOne recording.

Create the three JSON files inside:

```text
$CONVERSION_DIR/config/
```

Use your actual absolute paths and recording identifiers in the JSON files. Shell variables such as `$PROJECT_DIR` are not automatically expanded inside JSON.

#### recordings.json

Defines the location and format of the original recording.

```json
[
  {
    "input_uri": "file:///absolute/path/to/data.raw.h5",
    "data_format": "maxone"
  }
]
```

For MaxTwo recordings, use the appropriate `maxtwo` format and well selections described in the Maxwell conversion documentation.

#### unit-bindings.json

Defines which recording or well should be converted into a scientific unit.

```json
[
  {
    "input_uri": "file:///absolute/path/to/data.raw.h5",
    "unit_name": "recording",
    "metadata": {
      "unit_id": "recording_01"
    }
  }
]
```

For MaxOne recordings, use `recording` as the unit name.

For MaxTwo recordings, use the selected well name, such as `well002`.

The `input_uri` must match the corresponding entry in `recordings.json`.

Use a unique unit ID for each selected recording or well.

#### conversion.json

Defines the conversion request.

```json
{
  "recordings_file": "/absolute/path/to/conversion/config/recordings.json",
  "unit_bindings_file": "/absolute/path/to/conversion/config/unit-bindings.json",
  "settings": {},
  "output_uri": "/absolute/path/to/conversion/results",
  "run_id": "recording_01",
  "step_id": "convert"
}
```

For this single recording example, use the same identifier for `run_id` and `UNIT_ID`.

The output directory must already exist.

An empty `settings` object preserves the original converter's default behavior.

For multiple recordings, MaxTwo wells and advanced scientific settings, refer to:

[Maxwell conversion documentation](docs/MAXWELL_CONVERSION.md)

### Step 3: Request CPU resources

From the repository root:

```bash
source run_config.env

salloc --account="$NERSC_CPU_ACCOUNT" \
    --constraint=cpu \
    --qos=shared_interactive \
    --nodes=1 \
    --cpus-per-task="$NERSC_CPUS" \
    --mem="$NERSC_MEM" \
    --time="$NERSC_TIME"
```

Wait until the compute node is allocated before starting the conversion.

### Step 4: Run Maxwell conversion

Once the compute node is allocated, run from the repository root:

```bash
source run_config.env

export CONVERSION_DIR="$PROJECT_DIR/conversion"

module load conda
source "$(conda info --base)/etc/profile.d/conda.sh"
conda activate "$CONDA_ENV"

export PATH="$PWD/.tools/bin:$PATH"
```

Start the conversion workflow:

```bash
NXF_VER=26.04.6 NXF_SYNTAX_PARSER=v1 \
    .tools/nextflow26/nextflow \
    -C pipeline/nextflow_conversion_nersc.config \
    -log "$CONVERSION_DIR/conversion.log" \
    run pipeline/main_conversion.nf \
    -lib pipeline/components/maxwell-native/lib \
    -params-file "$CONVERSION_DIR/config/conversion.json" \
    -work-dir "$CONVERSION_DIR/nextflow_work" \
    -resume
```

The NERSC conversion configuration:

- Uses the local Nextflow executor
- Enables Podman HPC
- Retrieves pinned container images from Docker Hub
- Mounts the configured project directory
- Preserves the existing Maxwell conversion implementation

No manual container downloads or Podman wrapper creation are required after setup.

The workflow performs recording selection, discovery, preparation, native conversion, artifact publication and final unit materialization.

Depending on existing verified artifacts, the workflow may convert a new recording or reuse compatible conversion outputs.

### Step 5: Locate converted recordings

Monitor the workflow until all required conversion and verification tasks complete successfully.

The conversion outputs are published under:

```text
$CONVERSION_DIR/results/bridge/<RUN_ID>/convert/
```

For the single recording example:

```text
conversion/results/bridge/recording_01/convert/
├── units/
│   └── recording_01/
└── units.json
```

Each converted unit directory contains the recording and associated conversion artifacts.

The workflow also generates a completion record identified by the final `BRIDGE_COMPLETION` message.

The completion record provides the reference to the generated `units.json` manifest.

Preserve:

- Converted NWB files
- Companion artifacts
- Conversion metadata and provenance
- The complete converted unit directories
- The generated `units.json` manifest
- The conversion completion record

Do not move or remove individual files from a converted unit directory.

### Step 6: Continue with scientific preprocessing

After successful conversion and final verification, the generated `units.json` manifest can be passed directly to the scientific workflow.

This preserves the metadata and provenance associated with converted recordings.

From the repository root, within a suitable CPU allocation:

```bash
source run_config.env

export CONVERSION_DIR="$PROJECT_DIR/conversion"

module load conda
source "$(conda info --base)/etc/profile.d/conda.sh"
conda activate "$CONDA_ENV"

mkdir -p "$RESULTS_PATH/nextflow" "$WORK_DIR" "$TMPDIR"

cd pipeline
```

Run preprocessing:

```bash
NXF_VER=23.08.0-edge \
    ../.tools/nextflow \
    -C nextflow_nersc_template.config \
    -log "$RESULTS_PATH/nextflow/preprocessing_${UNIT_ID}.log" \
    run main_stages.nf \
    --stage preprocessing \
    --units_file "$CONVERSION_DIR/results/bridge/$UNIT_ID/convert/units.json" \
    --preprocessing_args="--motion skip --denoising cmr" \
    --n_jobs 1 \
    --results_path "$RESULTS_PATH" \
    -work-dir "$WORK_DIR" \
    -resume
```

The example assumes the conversion `run_id` matches `UNIT_ID`. If you used a different run ID, update the manifest path accordingly.

Expected preprocessing output:

```text
$RESULTS_PATH/preprocessing/bundles/<UNIT_ID>.prepared/
```

Once preprocessing completes successfully, continue with the independent scientific stages described in Route 2.

From the repository root:

```bash
bash scripts/run_nersc.sh sorting
```

After sorting completes:

```bash
bash scripts/run_nersc.sh analysis
```

After analysis completes:

```bash
bash scripts/run_nersc.sh reporting
```

After reporting completes:

```bash
bash scripts/run_nersc.sh export
```

For multiple converted recordings, specify the corresponding unit ID when submitting each downstream stage.

### Step 7: Run all scientific stages after conversion

Alternatively, the scientific workflow supports passing the converted `units.json` manifest directly to the complete five-stage workflow.

Within a suitable GPU allocation, from the repository root:

```bash
source run_config.env

export CONVERSION_DIR="$PROJECT_DIR/conversion"

module load conda
source "$(conda info --base)/etc/profile.d/conda.sh"
conda activate "$CONDA_ENV"

mkdir -p "$RESULTS_PATH/nextflow" "$WORK_DIR" "$TMPDIR"

export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True

cd pipeline
```

Run:

```bash
NXF_VER=23.08.0-edge \
    ../.tools/nextflow \
    -C nextflow_nersc_template.config \
    -log "$RESULTS_PATH/nextflow/all_${UNIT_ID}.log" \
    run main_stages.nf \
    --stage all \
    --units_file "$CONVERSION_DIR/results/bridge/$UNIT_ID/convert/units.json" \
    --preprocessing_args="--motion skip --denoising cmr" \
    --params_file "../scripts/params_no_motion.json" \
    --torch_device cuda \
    --n_jobs 1 \
    --results_path "$RESULTS_PATH" \
    -work-dir "$WORK_DIR" \
    -resume
```

Expected final output:

```text
$RESULTS_PATH/export/bundles/<UNIT_ID>.exported/
```

The separate NERSC conversion and downstream scientific workflow is undergoing end-to-end validation.

The full raw-capable workflow described in the main pipeline documentation has not yet been validated as a single invocation on NERSC.

See also:

- [Maxwell conversion](docs/MAXWELL_CONVERSION.md)
- [Scientific stages](docs/SCIENTIFIC_STAGES.md)
- [Full workflow](docs/FULL_WORKFLOW.md)

---

## 3. Monitor your pipeline

### Check submitted jobs

```bash
squeue -u "$USER"
```

### Check job status and resource usage

```bash
sacct -j JOB_ID
```

For a running job:

```bash
sstat -a -j JOB_ID \
    --format=JobID,AveCPU,AveRSS,MaxRSS
```

### Monitor scientific workflow progress

For example, to monitor preprocessing:

```bash
source run_config.env

tail -f \
    "$RESULTS_PATH/nextflow/preprocessing_${UNIT_ID}.log"
```

For the complete scientific pipeline:

```bash
tail -f \
    "$RESULTS_PATH/nextflow/all_${UNIT_ID}.log"
```

Replace the stage name to monitor another stage.

The log becomes available after the job starts.

### Monitor Maxwell conversion

```bash
source run_config.env

tail -f "$PROJECT_DIR/conversion/conversion.log"
```

### SLURM logs

SLURM output and error files from the scientific batch launcher are stored in:

```text
$PROJECT_DIR/logs/
```

### Cancel a job

```bash
scancel JOB_ID
```

---

## 4. Locate your results

```bash
source run_config.env

ls "$RESULTS_PATH"
```

Results are organized by scientific stage:

```text
results/
├── preprocessing/
│   ├── artifacts/
│   └── bundles/
├── sorting/
│   ├── artifacts/
│   └── bundles/
├── analysis/
│   ├── artifacts/
│   └── bundles/
├── reporting/
│   ├── artifacts/
│   └── bundles/
├── export/
│   ├── artifacts/
│   └── bundles/
└── nextflow/
```

Each completed bundle contains the required data, metadata and provenance for the next stage.

Do not delete individual files from a bundle.

Nextflow also generates scientific workflow execution summaries:

```text
nextflow/dag.html
nextflow/report.html
nextflow/timeline.html
nextflow/trace.txt
```

These summary files are overwritten by subsequent scientific runs. Stage-specific Nextflow logs are stored separately.

### Maxwell conversion results

Maxwell conversion results are kept separately under:

```text
$PROJECT_DIR/conversion/results/
```

The conversion work directory is:

```text
$PROJECT_DIR/conversion/nextflow_work/
```

Avoid running multiple workflows concurrently within the same project directory.

---

## 5. Resume an interrupted run

The scientific launcher automatically enables Nextflow resume functionality.

To resume preprocessing, run the same command again:

```bash
bash scripts/run_nersc.sh preprocessing
```

To resume the complete pipeline:

```bash
bash scripts/run_nersc.sh all
```

To resume Maxwell conversion, repeat the conversion command from Route 3 using the same configuration files, run ID and work directory.

Nextflow can reuse successfully cached tasks when their inputs, configuration and cached outputs remain unchanged.

Keep the Nextflow work directories and the repository's Nextflow cache intact.

Do not delete partially completed work directories if you intend to resume the workflow.

---

## 6. Scientific configuration

The NERSC scientific launcher currently uses:

- Common median reference denoising
- Preprocessing without motion correction
- Kilosort4 without motion correction
- GPU execution for spike sorting
- SpikeInterface 0.103.2

Kilosort4 settings are stored in:

```text
scripts/params_no_motion.json
```

Review these settings before processing your experimental recordings.

The Maxwell conversion workflow uses the settings provided in `conversion.json`.

An empty `settings` object retains the converter's original defaults.

For advanced scientific configuration, refer to:

- [Process settings](docs/MODULAR_PROCESSES.md)
- [Scientific stages](docs/SCIENTIFIC_STAGES.md)
- [Maxwell conversion](docs/MAXWELL_CONVERSION.md)
- [Runtime container images](containers/README.md)

---

## 7. Troubleshooting

### Conda module not found

Load the currently available NERSC Conda module:

```bash
module load conda
```

If required, check the available versions:

```bash
module spider conda
```

### Conda environment not found

Run the setup script again:

```bash
bash scripts/setup_nersc.sh
```

If using a custom environment, ensure its name matches `CONDA_ENV` in `run_config.env`.

### Nextflow not found

Run:

```bash
bash scripts/setup_nersc.sh
```

The setup script installs both required versions.

Do not replace the pinned versions with an arbitrary newer version.

### Job remains pending

Check the SLURM queue:

```bash
squeue -u "$USER"
```

A pending job may be waiting for computing resources or scheduling priority.

Verify that your project account, QOS and requested resources are compatible.

### Container image is being pulled

The scientific workflow requests the required Shifter images automatically.

The Maxwell conversion workflow uses Podman HPC to retrieve its pinned image from Docker Hub.

Manual container downloads are not normally required.

### Podman execution fails

Ensure the setup script completed successfully.

For Maxwell conversion, add the repository's Podman HPC wrapper to your PATH:

```bash
export PATH="$PWD/.tools/bin:$PATH"
```

Check the selected executable:

```bash
command -v podman
```

The executable should resolve to the repository's `.tools/bin/podman` wrapper.

From a suitable compute allocation, check:

```bash
podman version
```

The Maxwell conversion configuration explicitly uses Docker Hub as its container registry.

### Maxwell conversion library not found

Ensure the conversion command includes the native component library:

```bash
-lib pipeline/components/maxwell-native/lib
```

Use the library path shown in the NERSC conversion command.

### Maxwell input not found

Check that:

- The original HDF5 file exists
- The JSON files contain absolute paths
- The recording URI matches across the input configuration files
- The requested Maxwell device format is correct
- The requested recording or well exists
- All required paths are accessible inside the container

### Input bundle not found

Verify that the preceding stage completed successfully and that the correct unit ID and project directory are configured.

For Maxwell conversion outputs, preserve the complete converted unit directory and use the generated `units.json` manifest.

### Packaging and verification take longer than expected

The modular workflow packages intermediate scientific outputs into portable bundles.

Packaging may involve:

- Copying large recording files
- Calculating checksums
- Validating scientific data
- Verifying recording and artifact consistency
- Publishing verified output bundles

Packaging can take longer than the scientific processing step itself.

Check the Nextflow log and SLURM resource usage before concluding that a process has stalled.

Packaging performance and CPU utilization on NERSC are currently undergoing benchmarking.

### Insufficient memory or runtime

Adjust the resource settings in `run_config.env` and resubmit the stage.

For interactive execution, request a new allocation with appropriate resources.

### Storage

Intermediate bundles retain original recordings and scientific outputs.

Ensure sufficient scratch storage is available.

Back up important results before deleting temporary data or before scratch data is purged.

---

## 8. Validation status

The original NERSC pipeline was validated on Perlmutter using Nextflow 23.08.0-edge, Java 17 and Kilosort4 GPU execution.

The modular NERSC workflow is undergoing validation.

| Component | Validation status |
|---|---|
| NERSC Conda module | Tested |
| Nextflow 23.08.0-edge | Tested |
| Nextflow 26.04.6 | Tested |
| Shifter scientific container execution | Tested |
| Podman HPC wrapper | Tested |
| Docker Hub container retrieval | Tested |
| NWB scientific preprocessing | Successfully executed |
| Final preprocessing bundle verification | Validation in progress |
| MaxOne recording discovery and preparation | Tested |
| MaxOne HDF5 to NWB conversion | Successfully executed |
| Native Maxwell artifact publication | Tested |
| Final converted unit materialization and verification | Validation in progress |
| MaxTwo conversion on NERSC | Pending validation |
| Combined automatic setup from a fresh checkout | Pending validation |
| Independent modular sorting, analysis, reporting and export | Pending complete validation |
| Complete modular NWB workflow | Pending end-to-end validation |
| Complete Maxwell conversion and downstream scientific workflow | Pending end-to-end validation |
| Packaging CPU optimization | Pending benchmarking |

Individual installation steps and runtime configurations have been tested on Perlmutter.

The combined setup script, automated batch launcher, resource defaults and complete workflow require further validation before production use.

---

## Additional documentation

- [Main pipeline README](README.md)
- [Scientific stages](docs/SCIENTIFIC_STAGES.md)
- [Maxwell conversion](docs/MAXWELL_CONVERSION.md)
- [Converter source](docs/CONVERTER_SOURCE.md)
- [Full workflow](docs/FULL_WORKFLOW.md)
- [Process settings](docs/MODULAR_PROCESSES.md)
- [Portable bundles](docs/PORTABLE_BUNDLES.md)
- [Container images](containers/README.md)
