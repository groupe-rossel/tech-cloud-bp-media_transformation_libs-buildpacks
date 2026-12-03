#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
ORIGINAL_PATH="${PATH}"
trap 'rm -rf "${TMP_DIR}"' EXIT

tests_run=0

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_equal() {
  local actual="$1"
  local expected="$2"
  local context="$3"
  if [[ "${actual}" != "${expected}" ]]; then
    fail "${context}: expected '${expected}', got '${actual}'"
  fi
  tests_run=$((tests_run + 1))
}

assert_file_contains() {
  local file="$1"
  local expected="$2"
  if ! grep -Fq -- "${expected}" "${file}"; then
    fail "${file} does not contain '${expected}'"
  fi
  tests_run=$((tests_run + 1))
}

source "${ROOT}/scripts/resolve-options.sh"

unset BP_MTL_OPTIONS
mtl_resolve_options
assert_equal "${#MTL_SELECTED_OPTIONS[@]}" "0" "unset options"

BP_MTL_OPTIONS=""
mtl_resolve_options
assert_equal "${#MTL_SELECTED_OPTIONS[@]}" "0" "empty options"

BP_MTL_OPTIONS=" ; ; "
mtl_resolve_options
assert_equal "${#MTL_SELECTED_OPTIONS[@]}" "0" "whitespace and empty entries"

BP_MTL_OPTIONS="all"
mtl_resolve_options
assert_equal "${MTL_SELECTED_OPTIONS[*]}" "exiftool librsvg poppler libvips-tools ffmpeg" "all options"

BP_MTL_OPTIONS=" ffmpeg ; exiftool ; librsvg ; poppler ; libvips-tools "
mtl_resolve_options
assert_equal "${MTL_SELECTED_OPTIONS[*]}" "exiftool librsvg poppler libvips-tools ffmpeg" "canonical order"

BP_MTL_OPTIONS="ffmpeg;; poppler;ffmpeg; "
mtl_resolve_options
assert_equal "${MTL_SELECTED_OPTIONS[*]}" "poppler ffmpeg" "duplicates and empty entries"

BP_MTL_OPTIONS=$' \t librsvg \n ; poppler\t'
mtl_resolve_options
assert_equal "${MTL_SELECTED_OPTIONS[*]}" "librsvg poppler" "surrounding whitespace"

BP_MTL_OPTIONS="ExifTool"
if mtl_resolve_options >/dev/null 2>&1; then
  fail "case-sensitive unknown option was accepted"
fi
tests_run=$((tests_run + 1))

BP_MTL_OPTIONS="unknown"
if mtl_resolve_options >/dev/null 2>&1; then
  fail "unknown option was accepted"
fi
tests_run=$((tests_run + 1))

BP_MTL_OPTIONS="all;ffmpeg"
if mtl_resolve_options >/dev/null 2>&1; then
  fail "all combined with another option was accepted"
fi
tests_run=$((tests_run + 1))

PLAN_DIR="${TMP_DIR}/plans"
mkdir -p "${PLAN_DIR}"
if BP_MTL_OPTIONS="" "${ROOT}/bin/detect" "${TMP_DIR}" "${PLAN_DIR}/empty.toml" >/dev/null 2>&1; then
  detect_status=0
else
  detect_status=$?
fi
assert_equal "${detect_status}" "100" "empty detection"
if [[ -e "${PLAN_DIR}/empty.toml" ]]; then
  fail "empty detection wrote a build plan"
fi
tests_run=$((tests_run + 1))

if BP_MTL_OPTIONS="ffmpeg;exiftool" "${ROOT}/bin/detect" "${TMP_DIR}" "${PLAN_DIR}/selected.toml" >/dev/null 2>&1; then
  detect_status=0
else
  detect_status=$?
fi
assert_equal "${detect_status}" "0" "selected detection"
expected_plan="${TMP_DIR}/expected-plan.toml"
cat > "${expected_plan}" <<'PLAN'
[[provides]]
name = "exiftool"

[[requires]]
name = "exiftool"

[[provides]]
name = "ffmpeg"

[[requires]]
name = "ffmpeg"

PLAN
if ! diff -u "${expected_plan}" "${PLAN_DIR}/selected.toml"; then
  fail "detect wrote unexpected entries to the build plan"
fi
tests_run=$((tests_run + 1))

if BP_MTL_OPTIONS="all;ffmpeg" "${ROOT}/bin/detect" "${TMP_DIR}" "${PLAN_DIR}/invalid.toml" >/dev/null 2>&1; then
  detect_status=0
else
  detect_status=$?
fi
assert_equal "${detect_status}" "1" "invalid detection"
if [[ -e "${PLAN_DIR}/invalid.toml" ]]; then
  fail "invalid detection wrote a build plan"
fi
tests_run=$((tests_run + 1))

BUILD_FIXTURE="${TMP_DIR}/build-fixture"
mkdir -p "${BUILD_FIXTURE}/bin" "${BUILD_FIXTURE}/scripts"
cp "${ROOT}/bin/build" "${BUILD_FIXTURE}/bin/build"
cp "${ROOT}/scripts/resolve-options.sh" "${BUILD_FIXTURE}/scripts/resolve-options.sh"
for option in exiftool librsvg poppler libvips-tools ffmpeg; do
  cat > "${BUILD_FIXTURE}/scripts/install-${option}.sh" <<'INSTALLER'
#!/usr/bin/env bash
set -euo pipefail
installer_name="${0##*/}"
printf '%s\n' "${installer_name}" >> "${INSTALL_LOG}"
if [[ "${FAIL_INSTALLER:-}" == "${installer_name}" ]]; then
  exit 1
fi
layer_name="${installer_name#install-}"
layer_name="${layer_name%.sh}"
mkdir -p "$1/${layer_name}/bin" "$1/${layer_name}/lib"
INSTALLER
  chmod +x "${BUILD_FIXTURE}/scripts/install-${option}.sh"
done

INSTALL_LOG="${TMP_DIR}/installer.log"
export INSTALL_LOG
if BP_MTL_OPTIONS="ffmpeg;exiftool;librsvg;poppler;libvips-tools" \
  BP_EXIFTOOL_MAJOR_VERSION="not-an-integer" \
  "${BUILD_FIXTURE}/bin/build" "${TMP_DIR}/build-layers" >/dev/null 2>&1; then
  build_status=0
else
  build_status=$?
fi
assert_equal "${build_status}" "0" "build orchestration"
expected_installers="${TMP_DIR}/expected-installers"
printf '%s\n' \
  install-exiftool.sh \
  install-librsvg.sh \
  install-poppler.sh \
  install-libvips-tools.sh \
  install-ffmpeg.sh > "${expected_installers}"
if ! diff -u "${expected_installers}" "${INSTALL_LOG}"; then
  fail "build called installers in the wrong order"
fi
tests_run=$((tests_run + 1))

: > "${INSTALL_LOG}"
if BP_MTL_OPTIONS="all;ffmpeg" "${BUILD_FIXTURE}/bin/build" "${TMP_DIR}/invalid-layers" >/dev/null 2>&1; then
  build_status=0
else
  build_status=$?
fi
assert_equal "${build_status}" "1" "invalid build selection"
assert_equal "$(wc -l < "${INSTALL_LOG}")" "0" "invalid selection installer calls"
if [[ -e "${TMP_DIR}/invalid-layers" ]]; then
  fail "invalid build selection created layers"
fi
tests_run=$((tests_run + 1))

: > "${INSTALL_LOG}"
if BP_MTL_OPTIONS="" "${BUILD_FIXTURE}/bin/build" "${TMP_DIR}/empty-layers" >/dev/null 2>&1; then
  build_status=0
else
  build_status=$?
fi
assert_equal "${build_status}" "0" "empty build selection"
assert_equal "$(wc -l < "${INSTALL_LOG}")" "0" "empty selection installer calls"
if [[ -e "${TMP_DIR}/empty-layers" ]]; then
  fail "empty build selection created layers"
fi
tests_run=$((tests_run + 1))

: > "${INSTALL_LOG}"
if BP_MTL_OPTIONS="ffmpeg;poppler;libvips-tools" \
  FAIL_INSTALLER="install-poppler.sh" \
  "${BUILD_FIXTURE}/bin/build" "${TMP_DIR}/failed-layers" >/dev/null 2>&1; then
  build_status=0
else
  build_status=$?
fi
assert_equal "${build_status}" "1" "installer error propagation"
if ! diff -u <(printf '%s\n' install-poppler.sh) "${INSTALL_LOG}"; then
  fail "build did not stop after the failing installer or preserved the wrong order"
fi
tests_run=$((tests_run + 1))

mkdir -p "${TMP_DIR}/exiftool-layers"
if BP_EXIFTOOL_MAJOR_VERSION="not-an-integer" \
  "${ROOT}/scripts/install-exiftool.sh" "${TMP_DIR}/exiftool-layers" >/dev/null 2>&1; then
  fail "invalid BP_EXIFTOOL_MAJOR_VERSION was accepted by the ExifTool installer"
else
  exiftool_status=$?
fi
assert_equal "${exiftool_status}" "1" "ExifTool version validation"

MOCK_BIN="${TMP_DIR}/mock-bin"
mkdir -p "${MOCK_BIN}"
cat > "${MOCK_BIN}/apt-get" <<'APT'
#!/usr/bin/env bash
set -euo pipefail
archives_dir=""
action=""
collect_packages=0
packages=()
for argument in "$@"; do
  case "${argument}" in
    Dir::Cache::archives=*) archives_dir="${argument#*=}" ;;
    update) action="update" ;;
    install) action="install"; collect_packages=1; continue ;;
    *)
      if ((collect_packages == 1)); then
        packages+=("${argument}")
      fi
      ;;
  esac
done
printf '%s\n' "$@" >> "${MOCK_APT_LOG}"
if [[ "${action}" == "update" ]]; then
  exit 0
fi
if [[ "${action}" != "install" || -z "${archives_dir}" ]]; then
  exit 2
fi
mkdir -p "${archives_dir}"
packages+=(${MOCK_APT_EXTRA_PACKAGES:-})
for package in "${packages[@]}"; do
  : > "${archives_dir}/${package}_mock_amd64.deb"
done
APT
cat > "${MOCK_BIN}/dpkg-deb" <<'DPKG'
#!/usr/bin/env bash
set -euo pipefail
operation="$1"
archive="$2"
filename="${archive##*/}"
package="${filename%%_mock_amd64.deb}"
if [[ "${operation}" == "--field" ]]; then
  printf '%s\n' "${package}"
  exit 0
fi
if [[ "${operation}" != "--extract" ]]; then
  exit 2
fi
destination="$3"
printf '%s\n' "${package}" >> "${MOCK_EXTRACT_LOG}"
mkdir -p "${destination}/usr/bin" "${destination}/usr/lib/x86_64-linux-gnu"
create_tool() {
  local tool="$1"
  cat > "${destination}/usr/bin/${tool}" <<'TOOL'
#!/usr/bin/env bash
printf '%s\n' "${VIPS_TEST_CAPABILITIES:-stub}"
TOOL
  chmod +x "${destination}/usr/bin/${tool}"
}
case "${package}" in
  libc6)
    ;;
  librsvg2-bin)
    create_tool rsvg-convert
    ;;
  poppler-utils)
    for tool in pdfinfo pdftocairo pdftoppm pdftotext pdfimages pdftohtml pdftops pdfseparate pdfunite; do
      create_tool "${tool}"
    done
    ;;
  libvips-tools)
    create_tool vips
    create_tool vipsthumbnail
    mkdir -p "${destination}/usr/lib/x86_64-linux-gnu/vips-modules-8.14"
    : > "${destination}/usr/lib/x86_64-linux-gnu/vips-modules-8.14/vips-rsvg.so"
    : > "${destination}/usr/lib/x86_64-linux-gnu/vips-modules-8.14/vips-poppler.so"
    ;;
  ffmpeg)
    create_tool ffmpeg
    create_tool ffprobe
    ;;
esac
printf 'stub-library\n' > "${destination}/usr/lib/x86_64-linux-gnu/lib${package}.so.1.0"
ln -sfn "lib${package}.so.1.0" "${destination}/usr/lib/x86_64-linux-gnu/lib${package}.so.1"
DPKG
chmod +x "${MOCK_BIN}/apt-get" "${MOCK_BIN}/dpkg-deb"
export PATH="${MOCK_BIN}:${ORIGINAL_PATH}"
export MOCK_APT_LOG="${TMP_DIR}/apt.log"
export MOCK_EXTRACT_LOG="${TMP_DIR}/extract.log"

MOCK_APT_EXTRA_PACKAGES="libc6" \
  "${ROOT}/scripts/install-librsvg.sh" "${TMP_DIR}/native-layers"
assert_file_contains "${MOCK_APT_LOG}" "--download-only"
assert_file_contains "${MOCK_APT_LOG}" "Dir::State::status="
assert_file_contains "${MOCK_EXTRACT_LOG}" "librsvg2-bin"
if grep -Fxq "libc6" "${MOCK_EXTRACT_LOG}"; then
  fail "libc6 was extracted into the native layer"
fi
tests_run=$((tests_run + 1))
if [[ ! -x "${TMP_DIR}/native-layers/librsvg/bin/rsvg-convert" ]]; then
  fail "librsvg executable was not linked into the layer bin directory"
fi
assert_file_contains "${TMP_DIR}/native-layers/librsvg.toml" "launch = true"

MOCK_APT_EXTRA_PACKAGES="libc6" \
  "${ROOT}/scripts/install-poppler.sh" "${TMP_DIR}/native-layers"
if [[ ! -x "${TMP_DIR}/native-layers/poppler/bin/pdftocairo" ]]; then
  fail "Poppler executable was not linked into the layer bin directory"
fi
tests_run=$((tests_run + 1))

MOCK_APT_EXTRA_PACKAGES="libc6" \
  "${ROOT}/scripts/install-ffmpeg.sh" "${TMP_DIR}/native-layers"
if [[ ! -x "${TMP_DIR}/native-layers/ffmpeg/bin/ffprobe" ]]; then
  fail "FFmpeg executable was not linked into the layer bin directory"
fi
tests_run=$((tests_run + 1))

MOCK_APT_EXTRA_PACKAGES="libc6" \
  VIPS_TEST_CAPABILITIES="svgload pdfload" \
  "${ROOT}/scripts/install-libvips-tools.sh" \
  "${TMP_DIR}/native-layers" librsvg poppler
assert_equal "$(< "${TMP_DIR}/native-layers/libvips-tools/env.launch/VIPSHOME")" \
  "${TMP_DIR}/native-layers/libvips-tools" "libvips launch prefix"
if [[ ! -L "${TMP_DIR}/native-layers/libvips-tools/x86_64-linux-gnu/vips-modules-8.14" ]]; then
  fail "libvips module directory was not linked into the layer"
fi
tests_run=$((tests_run + 1))

if MOCK_APT_EXTRA_PACKAGES="libc6" \
  VIPS_TEST_CAPABILITIES="pdfload" \
  "${ROOT}/scripts/install-libvips-tools.sh" \
  "${TMP_DIR}/missing-svg-layers" librsvg >/dev/null 2>&1; then
  fail "libvips without SVG support was accepted when librsvg was selected"
else
  vips_status=$?
fi
assert_equal "${vips_status}" "1" "libvips SVG capability validation"

printf 'PASS: %s assertions\n' "${tests_run}"
