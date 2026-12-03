#!/usr/bin/env bash
set -euo pipefail

LAYERS_DIR="${1:?CNB layers directory required as \$1}"
LAYER_NAME="librsvg"
LAYER_PATH="${LAYERS_DIR}/${LAYER_NAME}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR="$(mktemp -d)"
trap 'rm -rf "${WORKDIR}"' EXIT

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/install-apt-layer.sh"
install_apt_layer "${LAYER_NAME}" "${LAYER_PATH}" "librsvg2-bin" "rsvg-convert" "${WORKDIR}"

echo "-----> librsvg successfully installed"
