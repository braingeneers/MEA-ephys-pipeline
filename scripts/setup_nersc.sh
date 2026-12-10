#!/bin/bash
set -euo pipefail

echo "Loading NERSC Miniforge..."
module load conda

source "$(conda info --base)/etc/profile.d/conda.sh"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOLS_DIR="${REPO_DIR}/.tools"

CONDA_ENV="${CONDA_ENV:-env_ephys}"

echo "Initializing required Git submodules..."
git -C "$REPO_DIR" submodule update --init --recursive

echo "Setting up ${CONDA_ENV}..."

if conda env list | awk '{print $1}' | grep -qx "$CONDA_ENV"; then
    conda env update \
        -n "$CONDA_ENV" \
        -f "$REPO_DIR/environment/nersc.yml"
else
    conda env create \
        -n "$CONDA_ENV" \
        -f "$REPO_DIR/environment/nersc.yml"
fi

conda activate "$CONDA_ENV"

# Install the required Nextflow versions
install_nextflow() {
    local version="$1"
    local directory="$2"
    local binary="${directory}/nextflow"

    mkdir -p "$directory"

    if [[ -x "$binary" ]]; then
        if NXF_VER="$version" "$binary" -version 2>&1 |
            grep -Fq "version ${version}"; then
            echo "Nextflow ${version} is already available."
            return
        fi
    fi

    echo "Installing Nextflow ${version}..."

    (
        cd "$directory"
        curl -fsSL https://get.nextflow.io |
            NXF_VER="$version" bash
    )

    chmod +x "$binary"
}

# Scientific NWB stages
install_nextflow "23.08.0-edge" "$TOOLS_DIR"

# Maxwell HDF5 conversion
install_nextflow "26.04.6" "$TOOLS_DIR/nextflow26"

# Configure Podman HPC for Maxwell conversion
echo "Creating NERSC Podman HPC wrapper..."

mkdir -p "$TOOLS_DIR/bin"

cat > "$TOOLS_DIR/bin/podman" <<'EOF'
#!/bin/bash
export PATH=/usr/bin:/bin
export PODMANHPC_PODMAN_BIN=/usr/bin/podman
exec /usr/bin/podman-hpc "$@"
EOF

chmod +x "$TOOLS_DIR/bin/podman"

# Verify installed software
echo
echo "Scientific pipeline Nextflow version:"
NXF_VER=23.08.0-edge "$TOOLS_DIR/nextflow" -version

echo
echo "Maxwell conversion Nextflow version:"
NXF_VER=26.04.6 "$TOOLS_DIR/nextflow26/nextflow" -version

echo
echo "Java version:"
java -version

echo
echo "NERSC setup complete."
echo "Conda environment: $CONDA_ENV"
echo "Next:"
echo "  cp run_config.example.env run_config.env"
echo "  edit run_config.env"
echo "  bash scripts/run_nersc.sh"

