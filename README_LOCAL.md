# MEA Electrophysiology Pipeline: General Execution Guide

Use this guide on a laptop, workstation, Linux server or HPC cluster. The scientific workflow is the same in each environment; only the container runtime, executor and resources change. No changes to pipeline source code or repository configuration files are required.

Guide and validation notes contributed by [Varda Singhal](https://github.com/Varda006/MEA-ephys-pipeline_UCD/blob/705586f2a6ccb80f921e9a9e9952f305adbb1dbd/README_LOCAL.md).

## Choose your setup

| Your environment | Container runtime | Nextflow executor | Setup |
|---|---|---|---|
| macOS, Linux or Windows WSL2 workstation | Docker | local | [Docker setup](#docker-setup) |
| Linux server with Apptainer | Apptainer | local | [Apptainer setup](#apptainer-setup) |
| Slurm HPC cluster | Apptainer | slurm | [Apptainer setup](#apptainer-setup) and [Slurm submission](#step-7-slurm-submission) |
| Linux server or Slurm cluster | SingularityCE | local or slurm | [SingularityCE adaptation](#singularityce-adaptation) |

See [validation status](#7-validation-status) for the tested environments and completed stages. Site-specific permissions, scheduler rules and supported runtimes still apply.

## Choose your workflow

| Route | Starting input | Workflow |
|---|---|---|
| [Route 1](#route-1-run-the-complete-pipeline) | NWB | All five scientific stages |
| [Route 2](#route-2-run-individual-stages) | NWB or previous stage bundle | One scientific stage at a time |
| [Route 3](#route-3-maxwell-hdf5-conversion) | Maxwell HDF5 | Convert to NWB, then run any or all scientific stages |

The container/executor setup below applies to the **named scientific stages** (Routes 1 and 2 and the scientific part of Route 3). Native Maxwell conversion has its own configuration and images; see Route 3 for its current support. Start with the [small preprocessing test](#3-validated-preprocessing-test) before running experimental data.

## 1. Prerequisites

| Tool | Requirement |
|---|---|
| Git | Clone repository and submodules |
| Java | 17 or 21 |
| Nextflow | 26.04.6 for this guide |
| Containers | Docker, Apptainer (tested with 1.5.5), or SingularityCE (alternative, not yet validated) |
| Slurm | Only for Slurm execution; obtain a permitted account/partition from your site |
| Python | Optional for the scientific workflow; needed for the synthetic fixture and the image pre-pull helper and optional HDF5 inspection. Python 3.9 and 3.12 were tested for fixture generation |

Use a Bash-compatible shell (zsh is also suitable for the Docker instructions on macOS). Windows users should run the commands in WSL2 with Docker integration, not native PowerShell or Command Prompt. The pinned scientific images target Linux AMD64; ARM64 Docker users need emulation. Native ARM64 Apptainer is not validated.

Check what is available before installing anything:

```bash
uname -sm
git --version
for cmd in java nextflow docker apptainer singularity sbatch python3; do
    command -v "$cmd" || echo "$cmd not on PATH"
done
df -h .
```

On Linux, `nproc` and `free -h` show CPU and memory on the current machine. On HPC, login-node resources do not establish your job limits. Check the available modules (`module spider java`, `module spider nextflow` where supported), permitted partitions, account and storage quota. Use the site's approved software and installation methods.

Installation references: [Nextflow](https://www.nextflow.io/docs/latest/install.html), [Docker](https://docs.docker.com/desktop/), [WSL integration](https://docs.docker.com/desktop/features/wsl/), [Apptainer](https://apptainer.org/docs/user/latest/). Follow your organization's software licensing and usage rules.

### Computing resources and storage

The base scientific deployment configuration defaults to 2 CPUs, 8 GB memory and 60 minutes per task. These defaults are not suitable for every recording. The small fixture below uses less memory. See [resource configuration](#5-configure-computing-resources) before launching experimental data.

The five pinned scientific images in `pipeline/container_images.json` occupied approximately 28 GB in the tested Apptainer environment. Native Maxwell conversion requires an additional worker image. Container cache, temporary extraction, intermediate work and cumulative bundles require more space. Use shared project or scratch storage with adequate quota on HPC, and local temporary storage for image extraction when permitted. Keep data and work paths visible to every execution node.

## 2. Initial setup

### Step 1: Choose a workspace

Choose a writable location outside the repository for tools, data, environment settings and deployment overlays. The following example uses your home directory. On HPC, replace `MEA_ROOT` with your approved shared project or scratch directory if home storage is limited. Do not place the repository, work directory or shared cache on node-local temporary disk when using multiple nodes.

```bash
export MEA_ROOT="$HOME/mea_local_test"
mkdir -p "$MEA_ROOT"
export MEA_REPO="$MEA_ROOT/MEA-ephys-pipeline"
```

### Step 2: Prepare Java and Nextflow

If Java is already available, check `java -version`. On a cluster, prefer the site's Java module if one exists. Otherwise, the following optional user-space installation was tested on Linux x86_64; it needs internet access and does not require administrator privileges. Do not use this Linux archive on macOS or other architectures.

```bash
mkdir -p "$MEA_ROOT/tools/java21"
curl -fsSL -o "$MEA_ROOT/tools/jdk21.tar.gz" \
  'https://api.adoptium.net/v3/binary/latest/21/ga/linux/x64/jdk/hotspot/normal/eclipse'
tar -xzf "$MEA_ROOT/tools/jdk21.tar.gz" \
  -C "$MEA_ROOT/tools/java21" --strip-components=1
export JAVA_HOME="$MEA_ROOT/tools/java21"
export PATH="$JAVA_HOME/bin:$PATH"
java -version
```

Use a fresh empty `java21` directory for the extraction. If site policies restrict external downloads, obtain Java through the supported software service instead. Record the exact installed Java version for reproducibility.

Set the runtime before installing Nextflow to avoid downloading it into two different directories:

```bash
export NXF_VER=26.04.6
export NXF_SYNTAX_PARSER=v1
export NXF_HOME="$MEA_ROOT/.nextflow-home"
mkdir -p "$NXF_HOME"
```

If Nextflow is not already available:

```bash
mkdir -p "$MEA_ROOT/tools/bin"
cd "$MEA_ROOT/tools/bin"
curl -fsSL https://get.nextflow.io | bash
export PATH="$MEA_ROOT/tools/bin:$PATH"
```

Verify `nextflow -version` on an internet-enabled node before using offline compute nodes. Keep the pinned version.

### Step 3: Clone the repository

```bash
cd "$MEA_ROOT"
git clone -b feature/modular-ks4 --recurse-submodules \
  https://github.com/braingeneers/MEA-ephys-pipeline.git
cd "$MEA_REPO"
git rev-parse HEAD
git submodule status --recursive
```

If you already have the repository, initialize the submodules with `git submodule update --init --recursive`. Record the Git commit used for each run. Use one repository checkout per independent run, especially concurrent runs, and retain that checkout for `-resume`. Python cache files (`__pycache__` and `.pyc`) written into the repository can change the code fingerprint and invalidate previously completed tasks. The scientific runtime overlays below disable Python bytecode generation. The containers provide the scientific Python dependencies; do not install SpikeInterface or Kilosort4 separately on the host.

### Step 4: Select the execution configuration

Follow only the setup that matches your environment. All subsequent scientific commands use `MEA_STAGE_CONFIG`.

#### Docker setup

```bash
docker version
docker info --format 'CPUs: {{.NCPU}} | Memory bytes: {{.MemTotal}}'
export MEA_EXECUTOR=local
export MEA_STAGE_CONFIG="$MEA_ROOT/mea_docker.config"
cat > "$MEA_STAGE_CONFIG" <<'GROOVY'
includeConfig "${System.getenv('MEA_REPO')}/pipeline/nextflow_stage_docker.config"
docker.runOptions = '--user 1000:1000 -e HOME=/tmp -e MPLBACKEND=Agg --env PYTHONDONTWRITEBYTECODE=1'
docker.envWhitelist = ['CO_CPUS','N_JOBS_EXT','OMP_NUM_THREADS','OPENBLAS_NUM_THREADS','MKL_NUM_THREADS','NUMBA_NUM_THREADS','PYTORCH_CUDA_ALLOC_CONF']
GROOVY
```

The overlay preserves the original Docker settings. The bytecode-prevention and CUDA environment additions require separate Docker execution testing. CUDA needs a supported NVIDIA GPU, drivers and NVIDIA container runtime; see the GPU setup below. Docker must report Client and Server information. If Docker Desktop is installed on macOS but its CLI is not found, use `export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"` for the current terminal or configure the CLI through Docker Desktop.

Apple Silicon users must enable AMD64 emulation:

```bash
docker run --rm --platform linux/amd64 alpine uname -m
export DOCKER_DEFAULT_PLATFORM=linux/amd64
```

Expected result: `x86_64`. Emulation can be slower. Use CPU mode on macOS; CUDA is not available through this setup. Docker normally retrieves pinned images as needed when it has network access.

#### Apptainer setup

Confirm availability:

```bash
apptainer --version
export NXF_APPTAINER_CACHEDIR="$MEA_ROOT/containers"
export APPTAINER_CACHEDIR="$MEA_ROOT/containers/.cache"
mkdir -p "$NXF_APPTAINER_CACHEDIR" "$APPTAINER_CACHEDIR"
```

The Nextflow image directory must be shared across compute nodes. Apptainer's own download cache can add substantially to disk usage. Use a site-approved local temporary directory on the machine that performs image pulls; confirm free space first.

```bash
export APPTAINER_TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/mea-apptainer.XXXXXX")"
df -h "$APPTAINER_TMPDIR" "$NXF_APPTAINER_CACHEDIR"
```

If `TMPDIR` is on network storage, choose a permitted node-local directory instead. Temporary disk must have room for extracted image layers; check the actual space rather than treating a fixed allowance as a guarantee.

**Compute nodes without internet:** prepare images on an approved internet-enabled login, transfer or build node before submission. If compute nodes have internet and the site allows pulling images in tasks, Nextflow can retrieve them automatically using the shared cache. Ask your site if connectivity is uncertain. An HTTP authentication response from the registry can still indicate that network access works.

To pre-pull the scientific images using the cache naming convention observed on Nextflow 26.04.6:

```bash
python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1])).values()))' \
  "$MEA_REPO/pipeline/container_images.json" > "$MEA_ROOT/scientific-images.txt"
```

If you will run native Maxwell conversion, append its pinned worker image:

```bash
python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["pinned_reference"])' \
  "$MEA_REPO/pipeline/components/maxwell-native/image.json" >> "$MEA_ROOT/scientific-images.txt"
```

Pull the selected images:

```bash
while IFS= read -r ref; do
    name="$(printf '%s' "$ref" | sed 's#[:/]#-#g').img"
    image="$NXF_APPTAINER_CACHEDIR/$name"
    if [ -s "$image" ]; then
        apptainer inspect "$image" >/dev/null || { echo "Invalid cached image: $image"; break; }
    else
        apptainer pull --disable-cache "$image" "docker://$ref" || break
    fi
done < "$MEA_ROOT/scientific-images.txt"
```

Confirm every requested image exists and passes `apptainer inspect`. `--disable-cache` avoids retaining duplicate download caches; it does not delete existing cache files. For a small CPU preprocessing test only the base scientific image is required. If Nextflow reports a different expected cache filename, inspect its log and use the filename it requests rather than changing the digest. Do not reuse a partial image.

Create a user-owned overlay outside the repository. It includes the existing scientific configuration, disables Docker, replaces Docker-only task flags and selects the local or Slurm executor. The Slurm Apptainer path has been tested through CUDA sorting, analysis and reporting.

```bash
export MEA_EXECUTOR=local  # use slurm on a Slurm cluster
export MEA_STAGE_CONFIG="$MEA_ROOT/mea_hpc.config"
cat > "$MEA_STAGE_CONFIG" <<'GROOVY'
includeConfig "${System.getenv('MEA_REPO')}/pipeline/nextflow_stage_docker.config"

def e = { String k, String d = null -> System.getenv(k) ?: d }
def ex = e('MEA_EXECUTOR', 'local')
params.executor = ex

docker.enabled = false
apptainer {
    enabled = true
    autoMounts = true
    pullTimeout = '3 h'
    cacheDir = e('NXF_APPTAINER_CACHEDIR')
    runOptions = "--no-home --home /tmp --env MPLBACKEND=Agg,PYTHONDONTWRITEBYTECODE=1"
    envWhitelist = ['CO_CPUS','N_JOBS_EXT','OMP_NUM_THREADS','OPENBLAS_NUM_THREADS','MKL_NUM_THREADS','NUMBA_NUM_THREADS','PYTORCH_CUDA_ALLOC_CONF']
}
process {
    executor = ex
    containerOptions = { (task.process.endsWith('spikesort_kilosort4') && task_settings.torch_device == 'cuda') ? '--nv' : '' }
    if (ex == 'slurm') {
        queue = { (task.process.endsWith('spikesort_kilosort4') && task_settings.torch_device == 'cuda' && e('MEA_GPU_PARTITION')) ? e('MEA_GPU_PARTITION') : e('MEA_CPU_PARTITION') }
        clusterOptions = {
            def o = []
            if (e('MEA_SLURM_ACCOUNT')) o << "--account=${e('MEA_SLURM_ACCOUNT')}"
            if (task.process.endsWith('spikesort_kilosort4') && task_settings.torch_device == 'cuda') o << "--gres=${e('MEA_GPU_GRES','gpu:1')}"
            o.join(' ')
        }
    }
}
trace {
    fields = 'task_id,hash,name,status,exit,submit,start,complete,duration,realtime,cpus,memory,time,%cpu,peak_rss,rchar,wchar,native_id'
    overwrite = true
}
report.overwrite = true
timeline.overwrite = true
GROOVY
```

The HOME mount is necessary for visualization: Apptainer ignores `--env HOME=...`, and an inaccessible home directory can cause read-only filesystem failures. `PYTHONDONTWRITEBYTECODE=1` prevents Python cache files from changing the code fingerprint. GPU requests must match local scheduler conventions. Some sites may need different GPU flags or adjustment to avoid duplicate accelerator requests. For local Apptainer, use an appropriately allocated machine.

Do not use this scientific overlay for native Maxwell conversion, which has its own deployment interface in Route 3.

#### SingularityCE adaptation

If your site provides SingularityCE instead, replace `apptainer` with `singularity` in the image preparation commands and use `NXF_SINGULARITY_CACHEDIR`, `SINGULARITY_CACHEDIR` and `SINGULARITY_TMPDIR` in place of their Apptainer equivalents. Create the shared cache directories and local temporary directory as above. Confirm your version supports the image pull flags and expected Nextflow cache filenames.

In the scientific overlay replace the Docker/Apptainer engine settings with:

```groovy
docker.enabled = false
apptainer.enabled = false
singularity {
    enabled = true
    autoMounts = true
    pullTimeout = '3 h'
    cacheDir = e('NXF_SINGULARITY_CACHEDIR')
    runOptions = "--no-home --home /tmp --env MPLBACKEND=Agg,PYTHONDONTWRITEBYTECODE=1"
    envWhitelist = ['CO_CPUS','N_JOBS_EXT','OMP_NUM_THREADS','OPENBLAS_NUM_THREADS','MKL_NUM_THREADS','NUMBA_NUM_THREADS','PYTORCH_CUDA_ALLOC_CONF']
}
```

Keep the executor, process and trace settings. SingularityCE execution requires separate validation.

### Step 5: Set site and GPU options

For CUDA on a supported NVIDIA system, set the allocator before saving the environment:

```bash
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
```

This helps reduce GPU memory fragmentation; it does not increase physical GPU memory. Use `--torch_device cuda` in the sorting or complete workflow command only when the appropriate GPU and container access are available. CPU execution is the default example below.

On Slurm, set your site's actual account and partition values (omit if not required):

```bash
export MEA_EXECUTOR=slurm
export MEA_SLURM_ACCOUNT='YOUR_ACCOUNT'
export MEA_CPU_PARTITION='YOUR_CPU_PARTITION'
# For CUDA, set the appropriate GPU partition and request:
# export MEA_GPU_PARTITION='YOUR_GPU_PARTITION'
# export MEA_GPU_GRES='gpu:1'
```

If compute nodes have no internet, prepare Nextflow, images and any required plugins first. For Route 3, install the pinned plugin on an internet-enabled node with the same `NXF_HOME`:

```bash
NXF_OFFLINE=false nextflow plugin install nf-k8s@1.5.4
```

The native conversion configuration requires this plugin even with the local executor. Once all required assets are available, offline clusters can use:

```bash
export NXF_OFFLINE=true
```

### Step 6: Save the environment for future sessions

Save the variables for your selected setup outside the repository. This avoids having to reconstruct PATH, Java and cache settings every time you open a terminal. If using a site Java module, load it in this file using the actual module name instead of the private Java path. The block below captures values from the current shell; do not run it before the earlier setup steps.

```bash
{
    printf 'export MEA_ROOT=%q\n' "$MEA_ROOT"
    printf 'export MEA_REPO=%q\n' "$MEA_REPO"
    printf 'export MEA_STAGE_CONFIG=%q\n' "$MEA_STAGE_CONFIG"
    printf 'export PATH=%q\n' "$PATH"
    for key in JAVA_HOME NXF_HOME NXF_VER NXF_SYNTAX_PARSER \
        DOCKER_DEFAULT_PLATFORM MEA_EXECUTOR NXF_APPTAINER_CACHEDIR APPTAINER_CACHEDIR \
        NXF_SINGULARITY_CACHEDIR SINGULARITY_CACHEDIR \
        MEA_SLURM_ACCOUNT MEA_CPU_PARTITION MEA_GPU_PARTITION MEA_GPU_GRES \
        NXF_OFFLINE PYTORCH_CUDA_ALLOC_CONF; do
        if [[ -n "${!key:-}" ]]; then
            printf 'export %s=%q\n' "$key" "${!key}"
        fi
    done
} > "$MEA_ROOT/mea_env.sh"
source "$MEA_ROOT/mea_env.sh"
cd "$MEA_REPO"
```

This block uses Bash. Use `bash` first if your interactive shell is zsh. The saved file is specific to your workspace; review it rather than copying someone else's absolute paths. Do not save secrets in it. `APPTAINER_TMPDIR` is deliberately not persisted because it is local to the machine doing the image build. In future sessions, source the environment file using its actual absolute path.

### Step 7: Slurm submission

Skip this step for local execution. Use an approved controller job instead of running a lengthy workflow on the login node. The scientific controller submits tasks as separate Slurm jobs; confirm that your site allows submissions from compute nodes. Create the launcher with the real absolute environment-file path embedded when the script is written:

```bash
{
    printf '#!/usr/bin/env bash\nset -e\n'
    printf 'source %q\n' "$MEA_ROOT/mea_env.sh"
    cat <<'BASH'
cd "$MEA_REPO"
PROJECT_DIR="${PROJECT_DIR:-$MEA_ROOT}"
mkdir -p "$PROJECT_DIR"
exec nextflow -log "$PROJECT_DIR/nextflow.log" "$@"
BASH
} > "$MEA_ROOT/launch_scientific.sh"
```

Before submitting, export `PROJECT_DIR` and create that directory. In **any scientific command below**, replace the initial `nextflow` with:

```bash
sbatch --cpus-per-task=2 --mem=8G --time=4-00:00:00 \
    --account="$MEA_SLURM_ACCOUNT" --partition="$MEA_CPU_PARTITION" \
    --export=ALL --output="$PROJECT_DIR/nextflow-%j.log" \
    "$MEA_ROOT/launch_scientific.sh"
```

Keep the remaining arguments (`-C`, `run`, scientific options) unchanged. Add `-ansi-log false` after `run pipeline/main_stages.nf` for readable batch logs. Omit account/partition flags if unnecessary. The controller time limit is illustrative; choose one that covers all tasks and queue waits within site limits. For the small fixture a shorter allocation is sufficient. Monitor with `squeue -u "$USER"`. A submitted job is not a completed workflow.

For local execution, run the scientific commands directly. Optionally put `-log "$PROJECT_DIR/nextflow.log"` immediately after `nextflow` to keep logs in the project; the Slurm launcher already does this. Use unique project or log names for concurrent runs. Always launch scientific stages from the repository root:

```bash
cd "$MEA_REPO"
```

## 3. Validated preprocessing test

This optional test validates installation using a small synthetic NWB file. Varda reported a verified preprocessing bundle on Apple Silicon Docker and Linux Apptainer with Slurm. It does not require experimental data.

From the repository root (the Python environment also provides `h5py` for Route 3):

```bash
export PROJECT_DIR="$MEA_ROOT"
python3 -m venv "$MEA_ROOT/venv"
source "$MEA_ROOT/venv/bin/activate"
python -m pip install numpy pynwb
mkdir -p "$MEA_ROOT/data"
python tests/create_identity_nwb.py "$MEA_ROOT/data/identity.nwb"
```

Expected output: `VALIDATED_IDENTITY_FIXTURE .../identity.nwb (131251, 16)` (approximately 961 KB on the Mac test). Python 3.9 with NumPy 2.0.2 and PyNWB 3.1.3 also passed on the Linux cluster; this does not establish a minimum supported version. The generator expects a new output file. If it already exists, reuse it or select a fresh test directory. The expected validated recording contains 16 channels, 131,251 samples per channel, a 10 kHz sampling rate and a duration of 13.13 seconds.

Create a local deployment resource file outside the repository:

```bash
cat > "$MEA_ROOT/resources.json" <<'JSON'
{
  "process_resources": {
    "job_dispatch": {"cpus": 1, "memory": "3 GB"},
    "preprocessing": {"cpus": 1, "memory": "3 GB"},
    "bundle_stage": {"cpus": 1, "memory": "3 GB"}
  }
}
JSON
```

Run preprocessing:

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  -params-file "$MEA_ROOT/resources.json" \
  --stage preprocessing \
  --unit_id local_test \
  --ecephys_path "$MEA_ROOT/data" \
  --results_path "$MEA_ROOT/results" \
  --preprocessing_args="--motion skip --denoising cmr --min-duration-for-preprocessing 5 --no-remove-bad-channels --no-remove-out-channels" \
  --n_jobs 1 \
  -work-dir "$MEA_ROOT/work"
```

For Slurm, the equivalent fixture command is:

```bash
sbatch --cpus-per-task=2 --mem=8G --time=02:00:00 \
  --account="$MEA_SLURM_ACCOUNT" --partition="$MEA_CPU_PARTITION" \
  --export=ALL --output="$PROJECT_DIR/nextflow-%j.log" \
  "$MEA_ROOT/launch_scientific.sh" \
  -C "$MEA_STAGE_CONFIG" run pipeline/main_stages.nf -ansi-log false \
  -params-file "$MEA_ROOT/resources.json" \
  --stage preprocessing --unit_id local_test \
  --ecephys_path "$MEA_ROOT/data" --results_path "$MEA_ROOT/results" \
  --preprocessing_args="--motion skip --denoising cmr --min-duration-for-preprocessing 5 --no-remove-bad-channels --no-remove-out-channels" \
  --n_jobs 1 -work-dir "$MEA_ROOT/work"
```

The 3 GB values are task resource requests, not a guarantee of maximum RAM consumption. The minimum duration is reduced from the normal 120 seconds to 5 seconds, and motion correction and channel removal are disabled specifically for this short synthetic input. Do not automatically apply these scientific settings to experimental recordings.

Expected successful processes:

```text
MEA_PREPROCESSING:job_dispatch
MEA_PREPROCESSING:PACK_DISPATCH
MEA_PREPROCESSING:preprocessing
MEA_PREPROCESSING:PACK_PREPARED
Verified preprocessing unit local_test: .../bundle
```

Check the published output:

```bash
ls -lh "$MEA_ROOT/results/preprocessing/bundles/local_test.prepared/"
```

The directory should contain `bundle.json` and `data/`. Preserve the complete directory, not just its manifest. The test fixture validates NWB reading, workflow execution and prepared bundle publication; it is not a realistic spike sorting ground truth dataset.

## 4. Prepare experimental data

Use a separate project directory so the synthetic recording and experimental data never mix. From the repository root:

```bash
export PROJECT_DIR="$MEA_ROOT/experiments/recording_01"
export UNIT_ID="recording_01"
mkdir -p "$PROJECT_DIR/data" "$PROJECT_DIR/results" "$PROJECT_DIR/work"
```

Copy your NWB session into the data directory. Replace the example path with the actual source. For a session with companion files, retain the complete session directory and its required files.

```bash
cp /absolute/path/to/recording.nwb "$PROJECT_DIR/data/"
```

Keep each independent session in a separate input directory and assign stable, distinct unit IDs. For multiple units, see the `--units_file` interface in [Scientific stages](docs/SCIENTIFIC_STAGES.md).

The routes below share the same scientific arguments. Use `MEA_STAGE_CONFIG` from your selected setup and the Slurm submission method above when applicable. Select experimental resources using Section 5, not the small fixture settings. See Section 7 for the current validation status.

## Route 1: Run the complete pipeline

```text
NWB -> Preprocessing -> Kilosort4 -> Analysis -> Reporting -> Final NWB export
```

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  --stage all \
  --preprocessing_args="--motion skip --denoising cmr" \
  --unit_id "$UNIT_ID" \
  --ecephys_path "$PROJECT_DIR/data" \
  --results_path "$PROJECT_DIR/results" \
  --torch_device cpu \
  --params_file scripts/params_no_motion.json \
  -work-dir "$PROJECT_DIR/work"
```

`params_no_motion.json` changes Kilosort4 settings only; `--motion skip` disables motion estimation during preprocessing. These are explicit example scientific settings, not changes to pipeline defaults. Review them for your experiment. CUDA execution uses the environment and GPU configuration in Section 2. The final bundle is published to `results/export/bundles/<UNIT_ID>.exported/`.

## Route 2: Run individual stages

Run a stage, inspect its results and continue only once its output is verified. Add the experimental `-params-file` described in Section 5 to each command where needed. These examples assume the same project and stable unit ID throughout. A complete previous-stage bundle is the input to each later stage. Every downstream stage verifies its input before scientific processing (for example, `MEA_KILOSORT4:VERIFY_PREPARED`). Preprocessing starts from the original NWB session, not a prior stage bundle.

### Stage 1: Preprocessing

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  --stage preprocessing --unit_id "$UNIT_ID" \
  --preprocessing_args="--motion skip --denoising cmr" \
  --ecephys_path "$PROJECT_DIR/data" \
  --results_path "$PROJECT_DIR/results" \
  -work-dir "$PROJECT_DIR/work"
```

Output: `results/preprocessing/bundles/<UNIT_ID>.prepared/`.

### Stage 2: Kilosort4 spike sorting

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  --stage sorting --unit_id "$UNIT_ID" \
  --input_bundle "$PROJECT_DIR/results/preprocessing/bundles/$UNIT_ID.prepared" \
  --results_path "$PROJECT_DIR/results" \
  --torch_device cpu \
  --params_file scripts/params_no_motion.json \
  -work-dir "$PROJECT_DIR/work"
```

Output: `results/sorting/bundles/<UNIT_ID>.sorted/`.

### Stage 3: Analysis

Postprocessing, quality metrics, curation, visualization and results collection.

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  --stage analysis --unit_id "$UNIT_ID" \
  --input_bundle "$PROJECT_DIR/results/sorting/bundles/$UNIT_ID.sorted" \
  --results_path "$PROJECT_DIR/results" \
  -work-dir "$PROJECT_DIR/work"
```

Output: `results/analysis/bundles/<UNIT_ID>.analyzed/`.

### Stage 4: Reporting

Report generation and burst detection.

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  --stage reporting --unit_id "$UNIT_ID" \
  --input_bundle "$PROJECT_DIR/results/analysis/bundles/$UNIT_ID.analyzed" \
  --results_path "$PROJECT_DIR/results" \
  -work-dir "$PROJECT_DIR/work"
```

Output: `results/reporting/bundles/<UNIT_ID>.reported/`.

### Stage 5: Final NWB export

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  --stage export --unit_id "$UNIT_ID" \
  --input_bundle "$PROJECT_DIR/results/reporting/bundles/$UNIT_ID.reported" \
  --results_path "$PROJECT_DIR/results" \
  -work-dir "$PROJECT_DIR/work"
```

Output: `results/export/bundles/<UNIT_ID>.exported/`. Original NWBs remain in `data/ecephys_session/` within the bundle; derived NWBs are in `data/derived-nwb/`.

### Quick reference

| Stage | Required input | Output bundle |
|---|---|---|
| Preprocessing | NWB session | `.prepared` |
| Sorting | Prepared bundle | `.sorted` |
| Analysis | Sorted bundle | `.analyzed` |
| Reporting | Analyzed bundle | `.reported` |
| Export | Reported bundle | `.exported` |

Keep unit IDs consistent and preserve the complete input bundle.

## Route 3: Maxwell HDF5 conversion

```text
Maxwell HDF5 -> Native conversion -> Verified NWB units -> Scientific stages
```

The native converter supports MaxOne and MaxTwo and requires Nextflow 26.04.6. It uses its own image, deployment configuration and resource policy. Docker and Apptainer are supported; Apptainer conversion with the local executor inside a Slurm allocation has passed validation. For NERSC see the [modular Perlmutter guide](README_NERSC_MODULAR.md). Native conversion through SingularityCE has not been tested here.

### Step 1: Prepare the project

```bash
export PROJECT_DIR="$MEA_ROOT/experiments/maxwell_01"
export CONVERSION_DIR="$PROJECT_DIR/conversion"
export CONVERSION_RUN_ID="recording_01"
mkdir -p "$PROJECT_DIR/data" "$PROJECT_DIR/results" \
  "$CONVERSION_DIR/config" "$CONVERSION_DIR/results"
cp /absolute/path/to/data.raw.h5 "$PROJECT_DIR/data/"
```

### Step 2: Create the conversion JSON files

Create these three files under `$CONVERSION_DIR/config/`. Replace example paths with actual absolute paths. Shell variables do not expand inside JSON. Use the same input URI in the recording and binding files.

**recordings.json (MaxOne)**

```json
[
  {
    "input_uri": "file:///absolute/path/to/maxwell_01/data/data.raw.h5",
    "data_format": "maxone"
  }
]
```

**recordings.json (MaxTwo alternative)**

```json
[
  {
    "input_uri": "file:///absolute/path/to/maxwell_01/data/data.raw.h5",
    "data_format": "maxtwo",
    "wells": ["well000", "well001", "well002", "well003", "well004", "well005"],
    "well_filter": ["well002"]
  }
]
```

`wells` lists the actual available wells; `well_filter` specifies which ones to convert. Do not assume the example inventory matches your file. To inspect it, use the Section 3 Python environment (or another environment with h5py):

```bash
source "$MEA_ROOT/venv/bin/activate"
python3 -c 'import h5py,sys; print(list(h5py.File(sys.argv[1])["wells"]))' \
  "$PROJECT_DIR/data/data.raw.h5"
```

Selecting wells with `well_filter` is sufficient for this workflow; a separate `max2-splitter` step is not needed. If processing a multi-well file without explicit well selection, use the appropriate separate splitting workflow first.

**unit-bindings.json (MaxOne)**

```json
[
  {
    "input_uri": "file:///absolute/path/to/maxwell_01/data/data.raw.h5",
    "unit_name": "recording",
    "metadata": {"unit_id": "recording_01"}
  }
]
```

**unit-bindings.json (MaxTwo alternative)**

```json
[
  {
    "input_uri": "file:///absolute/path/to/maxwell_01/data/data.raw.h5",
    "unit_name": "well002",
    "metadata": {"unit_id": "recording_01_well002"}
  }
]
```

Every selected well in `well_filter` must have a matching binding and a unique unit ID. Add one binding per selected well. MaxOne uses `recording`; MaxTwo uses the actual selected well name.

**conversion.json (both formats)**

```json
{
  "recordings_file": "/absolute/path/to/maxwell_01/conversion/config/recordings.json",
  "unit_bindings_file": "/absolute/path/to/maxwell_01/conversion/config/unit-bindings.json",
  "settings": {},
  "output_uri": "/absolute/path/to/maxwell_01/conversion/results",
  "run_id": "recording_01",
  "step_id": "convert"
}
```

An empty `settings` object preserves converter defaults. The output directory must exist. Set `CONVERSION_RUN_ID` to match `run_id`; it identifies the run, not each well. See [Maxwell conversion](docs/MAXWELL_CONVERSION.md) and [converter source](docs/CONVERTER_SOURCE.md) for advanced settings.

### Step 3: Run conversion

Always launch conversion from `$CONVERSION_DIR`, not the repository. It writes `report.html`, `timeline.html`, `trace.txt` and `task-reports/` to the current directory. Use absolute repository paths for the workflow, config and library. The current library path is `pipeline/components/maxwell-native/lib`; older examples may use an outdated path.

#### Docker conversion

```bash
cd "$CONVERSION_DIR"
nextflow -log "$CONVERSION_DIR/nextflow.log" \
  -C "$MEA_REPO/pipeline/nextflow_conversion.config" \
  run "$MEA_REPO/pipeline/main_conversion.nf" \
  -lib "$MEA_REPO/pipeline/components/maxwell-native/lib" \
  -profile docker \
  -params-file "$CONVERSION_DIR/config/conversion.json" \
  -work-dir "$CONVERSION_DIR/work"
```

#### Apptainer conversion

Prepare the worker image and, for offline compute nodes, the plugin as described in Section 2. Create a separate user-owned conversion overlay:

```bash
export MEA_CONVERSION_CONFIG="$MEA_ROOT/conversion_apptainer.config"
cat > "$MEA_CONVERSION_CONFIG" <<'GROOVY'
includeConfig "${System.getenv('MEA_REPO')}/pipeline/nextflow_conversion.config"
process.executor = 'local'
docker.enabled = false
apptainer {
    enabled = true
    autoMounts = true
    cacheDir = System.getenv('NXF_APPTAINER_CACHEDIR')
    envWhitelist = ["AWS_EC2_METADATA_DISABLED"]
}
GROOVY
```

Run the following on a standalone Linux server or inside an allocated Slurm compute job:

```bash
export AWS_EC2_METADATA_DISABLED=true
cd "$CONVERSION_DIR"
nextflow -log "$CONVERSION_DIR/nextflow.log" \
  -C "$MEA_CONVERSION_CONFIG" \
  run "$MEA_REPO/pipeline/main_conversion.nf" \
  -lib "$MEA_REPO/pipeline/components/maxwell-native/lib" \
  -params-file "$CONVERSION_DIR/config/conversion.json" \
  -work-dir "$CONVERSION_DIR/work"
```

Do not include `-profile docker` with the Apptainer overlay. Conversion runs with the local executor within one allocation, not as separate Slurm tasks. On offline clusters, enable `NXF_OFFLINE=true` only after preparing the plugin and images.

**Slurm interactive option**

The tested allocation used 16 CPUs and 96 GB RAM. These are example requests, not minimum requirements. Adjust according to the native resource policy and site limits.

```bash
salloc --cpus-per-task=16 --mem=96G --time=06:00:00 \
  --account="$MEA_SLURM_ACCOUNT" --partition="$MEA_CPU_PARTITION"
```

If required by the site, enter the allocated node with `srun --pty bash`. Verify that you are on the allocated compute node, restore the environment and project variables if necessary, and run the Apptainer conversion command above.

**Slurm batch option**

For sites without interactive jobs, create a batch script. This variant embeds the environment-file path, retains project paths from the submitting shell and honors the saved offline setting rather than forcing offline execution at every site:

```bash
{
    cat <<'SBATCH'
#!/bin/bash
#SBATCH --cpus-per-task=16
#SBATCH --mem=96G
#SBATCH --time=06:00:00
set -e
SBATCH
    printf 'source %q\n' "$MEA_ROOT/mea_env.sh"
    cat <<'BASH'
export AWS_EC2_METADATA_DISABLED=true
export MEA_CONVERSION_CONFIG="$MEA_ROOT/conversion_apptainer.config"
cd "$CONVERSION_DIR"
nextflow -log "$CONVERSION_DIR/nextflow.log" \
  -C "$MEA_CONVERSION_CONFIG" \
  run "$MEA_REPO/pipeline/main_conversion.nf" \
  -lib "$MEA_REPO/pipeline/components/maxwell-native/lib" \
  -params-file "$CONVERSION_DIR/config/conversion.json" \
  -work-dir "$CONVERSION_DIR/work"
BASH
} > "$CONVERSION_DIR/run_conversion.sbatch"

sbatch --account="$MEA_SLURM_ACCOUNT" --partition="$MEA_CPU_PARTITION" \
  --export=ALL --output="$CONVERSION_DIR/conversion-%j.log" \
  "$CONVERSION_DIR/run_conversion.sbatch"
```

Omit account or partition flags if your facility does not require them. Make sure `CONVERSION_DIR` is exported before submitting. For offline clusters, ensure `NXF_OFFLINE=true` is saved in `mea_env.sh` before submission. The batch job performs conversion only; use the scientific stage launcher separately for later stages.

### Step 4: Verify the conversion

Successful conversion emits `LOCAL_UNIT`, `NATIVE_ARTIFACTS` and `BRIDGE_COMPLETION`. Check the output unit directories and the generated unit list:

```bash
ls -lh "$CONVERSION_DIR/results/bridge/$CONVERSION_RUN_ID/convert/units/"
cat "$CONVERSION_DIR/results/bridge/$CONVERSION_RUN_ID/convert/units.json"
```

Preserve the NWB, companion files, validation information and conversion receipts together. Review NWB validation findings before scientific processing.

### Step 5: Continue from converted data

Use `units.json` rather than copying only the NWB; this preserves conversion provenance and unit metadata. Return to the repository root for scientific processing:

```bash
cd "$MEA_REPO"
```

Run preprocessing only:

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  --stage preprocessing \
  --units_file "$CONVERSION_DIR/results/bridge/$CONVERSION_RUN_ID/convert/units.json" \
  --preprocessing_args="--motion skip --denoising cmr" \
  --results_path "$PROJECT_DIR/results" \
  -work-dir "$PROJECT_DIR/work"
```

Continue using Route 2, setting `UNIT_ID` to the actual unit ID for each converted well. Alternatively, run all scientific stages:

```bash
nextflow -C "$MEA_STAGE_CONFIG" \
  run pipeline/main_stages.nf \
  --stage all \
  --units_file "$CONVERSION_DIR/results/bridge/$CONVERSION_RUN_ID/convert/units.json" \
  --preprocessing_args="--motion skip --denoising cmr" \
  --results_path "$PROJECT_DIR/results" \
  --torch_device cpu \
  --params_file scripts/params_no_motion.json \
  -work-dir "$PROJECT_DIR/work"
```

Use the resources in Section 5 and the scientific Slurm launcher if applicable. The motion and CUDA options are explained in Route 1; the same settings apply here. For conversion and scientific processing in a single Nextflow graph, see [Full workflow](docs/FULL_WORKFLOW.md). That combined entry requires separate end-to-end validation.

## 5. Configure computing resources

Set deployment resources in a JSON file outside the repository. The existing scientific configuration reads per-process requests and exports `CO_CPUS` and thread settings from `task.cpus`. Do not change the scientific capsule parameters to fix infrastructure or packaging problems.

Example HPC resource configuration for experimental recordings (not minimum requirements):

```json
{
  "process_resources": {
    "job_dispatch": {"cpus": 4, "memory": "32 GB", "time": "2 h"},
    "preprocessing": {"cpus": 16, "memory": "96 GB", "time": "6 h"},
    "spikesort_kilosort4": {"cpus": 16, "memory": "128 GB", "time": "12 h"},
    "postprocessing": {"cpus": 16, "memory": "96 GB", "time": "6 h"},
    "curation": {"cpus": 4, "memory": "32 GB", "time": "2 h"},
    "visualization": {"cpus": 8, "memory": "64 GB", "time": "4 h"},
    "results_collector": {"cpus": 4, "memory": "32 GB", "time": "2 h"},
    "burst_detection": {"cpus": 4, "memory": "32 GB", "time": "2 h"},
    "report_generation": {"cpus": 4, "memory": "32 GB", "time": "2 h"},
    "nwb_ecephys": {"cpus": 8, "memory": "64 GB", "time": "6 h"},
    "nwb_units": {"cpus": 4, "memory": "32 GB", "time": "2 h"},
    "bundle_stage": {"cpus": 16, "memory": "96 GB", "time": "24 h"},
    "verify_stage": {"cpus": 16, "memory": "96 GB", "time": "24 h"}
  }
}
```

Save as `$PROJECT_DIR/resources.json` and add `-params-file "$PROJECT_DIR/resources.json"` after `run pipeline/main_stages.nf` in each experimental scientific command. Adjust to the recording, actual machine or Docker limits, and scheduler policy. Use the smaller fixture resource file for Section 3. `bundle_stage` and `verify_stage` may need extended time limits for large recordings; the scheduler can terminate them if their limit is exceeded. The resource settings above are illustrative, not a guarantee of successful execution.

| Option | Purpose |
|---|---|
| `-params-file` | Nextflow deployment/resource parameters |
| `--params_file` | Scientific capsule parameters |

The named stage configuration defaults to `params.n_jobs = 2`. For local execution, set `--n_jobs` according to the CPU allocation. In the tested Slurm setup both the Nextflow process executor and `params.executor` are `slurm`; merely passing `--executor slurm` does not configure the scheduler. `CO_CPUS` controls the parallel fingerprint worker limit; some individual operations use one core. More CPUs do not guarantee proportional improvements.

Allow storage for inputs, work directories and cumulative bundles, which retain dependencies from earlier stages. See [Process settings](docs/MODULAR_PROCESSES.md) for more options.

## 6. Troubleshooting

| Problem or message | Meaning / action |
|---|---|
| `java` or `nextflow` not found | Source `mea_env.sh` using its absolute path or load the required site module; check versions. |
| Docker command missing on macOS | Add `/Applications/Docker.app/Contents/Resources/bin` to PATH. |
| Docker daemon unavailable | Start Docker Desktop or Engine; verify `docker version` reports Client and Server. |
| Container architecture mismatch | On Apple Silicon, enable AMD64 emulation as described in Section 2. |
| Container pull or data download fails on compute node | Prepare images and data on an approved internet-enabled node; check shared cache paths and site network policy. |
| Native conversion plugin missing | Install `nf-k8s@1.5.4` using the same `NXF_HOME` on an internet-enabled node before offline execution. |
| Conversion library not found | Use `pipeline/components/maxwell-native/lib` and initialize the Git submodules. |
| MaxTwo requires selected uploaded wells | Include the actual `wells` list and `well_filter` in `recordings.json`, with matching unit bindings. |
| Insufficient disk space | Check `df -h`, project quota, work and container directories. Docker users can check `docker system df`. Do not delete active work or required bundles. |
| Insufficient memory or runtime | Inspect scheduler accounting and adjust deployment resources; do not weaken scientific checks. |
| CUDA out of memory | Follow the CUDA recovery steps below. |
| `OSError: [Errno 30] Read-only file system: '/home/...'` during visualization, or an Apptainer HOME override warning | HOME is not set or mounted correctly. Use the `--home /tmp` runtime option in the scientific overlay from Section 2. The HOME warning is not harmless. |
| Recording too short | The normal minimum preprocessing duration is 120 seconds. The synthetic test uses 5 seconds only for fixture validation. |
| `More than 50.0% bad channels ... Skipping`, then `Scientific stage boundary error: Preprocessing incomplete` in `PACK_PREPARED` | The recording or well was rejected because over half its electrodes were flagged dead or noisy. Inspect preprocessing `.command.log`. Conversion is not the cause of this rejection; check recording quality or choose a suitable well from the same plate. Do not bypass the channel quality check. |
| `terminated for an unknown reason -- Likely it has been terminated by the external system` with no `.command.log` | Slurm or another external system may have stopped the task before execution. Inspect scheduler state/accounting for cancellation, timeout, node or resource issues, then resolve the cause and resubmit with `-resume`. Valid completed tasks are reused. |

### CUDA out of memory during Kilosort4

Set the allocator as in Section 2:

```bash
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
```

Make sure it is saved in `mea_env.sh` and passed through the container `envWhitelist`. Re-run the original workflow with `-resume` after addressing the failure. If the error persists, request a GPU with more available memory using the appropriate site-specific `MEA_GPU_GRES` and `MEA_GPU_PARTITION`, update the saved environment, and retry. Do not change scientific sorting parameters merely to work around infrastructure limitations.

### Common runtime warnings

| Message | Explanation |
|---|---|
| `ImportError: sys.meta_path is None, Python is likely shutting down` | May occur during Python interpreter shutdown after preprocessing. |
| `Failed to load GPU Faiss: name 'GpuIndexIVFFlat' is not defined` | GPU Faiss functionality is unavailable; this does not necessarily prevent Kilosort4 execution. |
| `GPU usage: conda install pynvml for GPU usage` | Optional GPU usage monitoring is unavailable. |
| `Error deleting sorter output folder: [Errno 39] Directory not empty` | Sorter intermediate folder cleanup did not complete. |

Treat these messages as harmless only if the process exits successfully and expected outputs are verified. Inspect logs when a task fails or its outputs are missing.

### Packaging and verification

Scientific processing and packaging are separate tasks. `PACK_*` creates portable bundles and calculates file checksums and scientific fingerprints of recording representations. It compares original and packaged data; lazy recording views can recompute filters when read. A downstream `VERIFY_*` task checks the input bundle before the scientific process runs. These tasks may require substantial CPU, memory and time.

For Slurm, identify the actual task job ID in the controller log and check:

```bash
squeue -u "$USER"
sacct -j JOB_ID --format=JobID,JobName,State,Elapsed,ExitCode
sstat -j JOB_ID.batch --format=AveCPU,MaxDiskRead,MaxRSS
```

Replace `JOB_ID` with the numeric task ID. Some metrics may not be available on every cluster. CPU activity alone does not show how close a task is to completion.

The `Verified ... unit ...` message may show a work-directory path. The complete published bundle is under `results/<stage>/bundles/<UNIT_ID>.<bundle_kind>/` (see Route 2). A scientific task completing does not guarantee publication is complete. Verify the workflow status and the complete published bundle before starting a dependent independent stage.

### Resume and inspect failures

The default scientific error strategy stops the workflow on task failure. Resolve the cause and repeat the same command with `-resume`. Nextflow reuses successfully completed tasks when their cache identities and required outputs remain valid; failed, interrupted or invalidated tasks run again. Preserve the original launch directory, repository checkout, work directory, Nextflow cache, inputs and published bundles. Avoid changing code or scientific parameters during a run.

Inspect `$PROJECT_DIR/nextflow.log` for the scientific Slurm launcher, `$CONVERSION_DIR/nextflow.log` for conversion, or `.nextflow.log` for a local run without a custom log path. Inspect `.command.log`, `.command.err`, `.command.out` and `.command.run` in the corresponding task work directory.

### Execution reports

For scientific stages, add the following options after `run pipeline/main_stages.nf`:

```bash
-with-trace "$PROJECT_DIR/trace.txt" \
-with-report "$PROJECT_DIR/report.html" \
-with-timeline "$PROJECT_DIR/timeline.html"
```

The HPC overlay includes `%cpu`, `peak_rss`, `rchar`, `wchar` and `native_id` for CPU utilization, resident memory, logical I/O and scheduler IDs. `rchar` and `wchar` do not necessarily represent physical disk traffic. Availability depends on the executor and environment.

When report overwrite is enabled (as in the HPC overlay and native converter), each new invocation, including `-resume`, can overwrite `trace.txt`, `report.html` and `timeline.html`. Copy existing reports before resuming or use unique report names. For conversion, the reports are in `$CONVERSION_DIR`.

## 7. Validation status

The following reflects Varda's reported tests as of December 10, 2026. A successful component test does not establish full workflow compatibility or spike sorting accuracy.

| Environment | Docker workstation | Linux HPC |
|---|---|---|
| OS / architecture | macOS Apple Silicon, AMD64 emulation | Rocky Linux 9, x86_64 |
| Container runtime | Docker Desktop 4.102.0 | Apptainer 1.5.5 |
| Scientific executor | Local | Slurm |
| Conversion executor | Not tested on this workstation | Local inside Slurm allocation |
| Java | 21 | Temurin 21 |
| Nextflow | 26.04.6 | 26.04.6 |
| Fixture Python | 3.12.0 | 3.9 |
| Fixture NumPy / PyNWB | 2.5.5 / 4.2.0 | 2.0.2 / 3.1.3 |
| Synthetic NWB generation and verified preprocessing bundle | Passed | Passed |
| Native Maxwell conversion | Not tested | Passed |
| CUDA Kilosort4 | Not tested | Passed |
| Apptainer local executor | Not applicable | Passed for native conversion |

### Scientific route validation on Linux HPC

| Component | Route 1: NWB complete workflow | Route 2: Independent stages | Route 3: MaxTwo 6-well conversion + science |
|---|---|---|---|
| Native conversion | Not applicable | Not applicable | Passed |
| Preprocessing | Passed | Full route not yet confirmed | Passed for selected well |
| Kilosort4 sorting (CUDA) | Passed | Full route not yet confirmed | Passed |
| Analysis | Passed | Full route not yet confirmed | Passed |
| Reporting | Passed | Full route not yet confirmed | Passed |
| Final export and verified publication | Not yet confirmed | Not yet confirmed | Not yet confirmed |
| End-to-end route | Pending final confirmation | Pending final confirmation | Pending final confirmation |

Route 1 used a 300-second, 1,002-channel Maxwell NWB. Route 3 passed through reporting for `well001` on a 6-well plate. Other wells, including the tested 24-well recordings, encountered the preprocessing bad-channel quality threshold; successful conversion does not establish scientific suitability of every well. Final export publication and independent-stage end-to-end completion were not explicitly confirmed in the supplied results. On NERSC, Varda separately reported MaxOne conversion and native artifact publication, with final unit materialization and verification in progress. Standalone local scientific execution with Apptainer, SingularityCE, Docker CUDA and the revised Docker overlay require further testing.

## 8. Adding custom analysis blocks

Researchers can define new analysis capsules, inputs, outputs and resource settings and connect them to the workflow. See [Adding a custom analysis block](docs/ADDING_CUSTOM_BLOCK.md) and [Example custom capsule](capsules/example_custom_block/). The current integration guide describes the original workflow; integration instructions for the named scientific stages require further extension.

## Additional documentation

- [Main repository README](README.md)
- [Named scientific stages](docs/SCIENTIFIC_STAGES.md)
- [Complete Maxwell or NWB workflow](docs/FULL_WORKFLOW.md)
- [Maxwell conversion](docs/MAXWELL_CONVERSION.md)
- [Converter source](docs/CONVERTER_SOURCE.md)
- [Process settings and resources](docs/MODULAR_PROCESSES.md)
- [Portable dependency bundles](docs/PORTABLE_BUNDLES.md)
- [Adding a custom block](docs/ADDING_CUSTOM_BLOCK.md) (original workflow integration guide)
- [Runtime images](containers/README.md)
- [NERSC execution](README_NERSC.md)
- [NRP execution](README_NRP.md)
