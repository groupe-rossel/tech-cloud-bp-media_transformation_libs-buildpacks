#!/usr/bin/env bash
set -euo pipefail

LAYERS_DIR="${1:?CNB layers directory required as \$1}"
shift
LAYER_NAME="libvips-tools"
LAYER_PATH="${LAYERS_DIR}/${LAYER_NAME}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR="$(mktemp -d)"
HAS_LIBRSVG=0
HAS_POPPLER=0
trap 'rm -rf "${WORKDIR}"' EXIT

for option in "$@"; do
  case "${option}" in
    librsvg) HAS_LIBRSVG=1 ;;
    poppler) HAS_POPPLER=1 ;;
  esac
done

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/install-apt-layer.sh"
install_apt_layer "${LAYER_NAME}" "${LAYER_PATH}" "libvips-tools" "vips,vipsthumbnail" "${WORKDIR}"
link_vips_modules "${LAYER_PATH}"

export PATH="${LAYER_PATH}/bin${PATH:+:${PATH}}"
export LD_LIBRARY_PATH="${LAYER_PATH}/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export VIPSHOME="${LAYER_PATH}"

if ((HAS_LIBRSVG == 1 || HAS_POPPLER == 1)); then
  operations="$(vips -l foreign)"
  if ((HAS_LIBRSVG == 1)) && ! grep -Eiq 'svgload' <<< "${operations}"; then
    printf '%s\n' "${operations}" >&2
    echo "ERROR: The selected libvips package does not expose SVG loading via librsvg" >&2
    exit 1
  fi
  if ((HAS_POPPLER == 1)) && ! grep -Eiq 'pdfload' <<< "${operations}"; then
    printf '%s\n' "${operations}" >&2
    echo "ERROR: The selected libvips package does not expose PDF loading via poppler" >&2
    exit 1
  fi
fi

echo "-----> libvips-tools successfully installed"
