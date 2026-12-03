#!/usr/bin/env bash

install_apt_layer() {
  local layer_name="$1"
  local layer_path="$2"
  local packages_csv="$3"
  local binaries_csv="$4"
  local workdir="$5"
  local apt_root="${workdir}/apt"
  local cache_dir="${apt_root}/cache"
  local archives_dir="${cache_dir}/archives"
  local lists_dir="${apt_root}/lists"
  local status_file="${apt_root}/status"
  local extended_states_file="${apt_root}/extended_states"
  local apt_config="${apt_root}/apt.conf"
  local rootfs="${layer_path}/rootfs"
  local -a packages=()
  local -a binaries=()
  local -a debs=()
  local apt_options=(
    -c "${apt_config}"
    -o Debug::NoLocking=1
    -o APT::Architecture=amd64
    -o APT::Install-Recommends=false
    -o "Dir::State::status=${status_file}"
    -o "Dir::State::extended_states=${extended_states_file}"
    -o "Dir::State::lists=${lists_dir}"
    -o "Dir::Cache=${cache_dir}"
    -o "Dir::Cache::archives=${archives_dir}"
  )

  if ! command -v apt-get >/dev/null 2>&1 || ! command -v dpkg-deb >/dev/null 2>&1; then
    echo "ERROR: '${layer_name}' requires apt-get and dpkg-deb" >&2
    return 1
  fi

  IFS=',' read -r -a packages <<< "${packages_csv}"
  IFS=',' read -r -a binaries <<< "${binaries_csv}"

  mkdir -p \
    "${archives_dir}/partial" \
    "${lists_dir}/partial" \
    "${rootfs}" \
    "${layer_path}/bin" \
    "${layer_path}/lib"
  : > "${status_file}"
  cat > "${apt_config}" <<'APT_CONFIG'
#clear APT::Update::Pre-Invoke;
#clear APT::Update::Post-Invoke;
#clear APT::Update::Post-Invoke-Success;
#clear DPkg::Pre-Invoke;
#clear DPkg::Post-Invoke;
APT_CONFIG

  cat > "${layer_path}.toml" <<EOF
[types]
build = true
cache = true
launch = true
EOF

  echo "-----> Updating APT package indexes for ${layer_name}"
  apt-get "${apt_options[@]}" update

  echo "-----> Downloading ${packages[*]} and their dependencies"
  apt-get "${apt_options[@]}" --yes --download-only --no-install-recommends --reinstall install "${packages[@]}"

  shopt -s nullglob
  debs=("${archives_dir}"/*.deb)
  shopt -u nullglob
  if ((${#debs[@]} == 0)); then
    echo "ERROR: APT did not download any packages for '${layer_name}'" >&2
    return 1
  fi

  local deb package
  for deb in "${debs[@]}"; do
    package="$(dpkg-deb --field "${deb}" Package)"
    if [[ "${package}" == "libc6" ]]; then
      continue
    fi
    dpkg-deb --extract "${deb}" "${rootfs}"
  done

  local binary
  for binary in "${binaries[@]}"; do
    if [[ ! -x "${rootfs}/usr/bin/${binary}" ]]; then
      echo "ERROR: Expected executable '${binary}' was not found in '${layer_name}' packages" >&2
      return 1
    fi
    ln -sfn "../rootfs/usr/bin/${binary}" "${layer_path}/bin/${binary}"
  done

  local library resolved target
  while IFS= read -r -d '' library; do
    resolved="$(readlink -f "${library}")" || continue
    [[ -f "${resolved}" ]] || continue
    target="$(realpath --relative-to="${layer_path}/lib" "${resolved}")"
    ln -sfn "${target}" "${layer_path}/lib/$(basename "${library}")"
  done < <(
    find "${rootfs}/usr/lib" "${rootfs}/lib" \
      \( -type f -o -type l \) \
      -name '*.so*' \
      -print0 2>/dev/null
  )

  rm -rf \
    "${rootfs}/usr/share/doc" \
    "${rootfs}/usr/share/man" \
    "${rootfs}/usr/share/info"
}

link_vips_modules() {
  local layer_path="$1"
  local rootfs="${layer_path}/rootfs"
  local module_dir relative_module_dir target target_dir
  local found=0

  mkdir -p "${layer_path}"
  while IFS= read -r -d '' module_dir; do
    case "${module_dir}" in
      "${rootfs}"/usr/lib/*)
        relative_module_dir="${module_dir#"${rootfs}"/usr/lib/}"
        ;;
      "${rootfs}"/usr/lib64/*)
        relative_module_dir="lib64/${module_dir#"${rootfs}"/usr/lib64/}"
        ;;
      "${rootfs}"/lib/*)
        relative_module_dir="lib/${module_dir#"${rootfs}"/lib/}"
        ;;
      "${rootfs}"/lib64/*)
        relative_module_dir="lib64/${module_dir#"${rootfs}"/lib64/}"
        ;;
      *)
        echo "ERROR: Cannot map libvips module directory '${module_dir}' into its layer" >&2
        return 1
        ;;
    esac

    target_dir="${layer_path}/$(dirname "${relative_module_dir}")"
    mkdir -p "${target_dir}"
    target="$(realpath --relative-to="${target_dir}" "${module_dir}")"
    ln -sfn "${target}" "${target_dir}/$(basename "${relative_module_dir}")"
    found=1
  done < <(
    find "${rootfs}/usr/lib" "${rootfs}/usr/lib64" "${rootfs}/lib" "${rootfs}/lib64" \
      -type d \( -name 'vips-modules-*' -o -name 'vips-plugins-*' \) \
      -print0 2>/dev/null
  )

  if ((found == 0)); then
    echo "ERROR: No libvips module directory was found in the downloaded packages" >&2
    return 1
  fi

  mkdir -p "${layer_path}/env.build" "${layer_path}/env.launch"
  printf '%s' "${layer_path}" > "${layer_path}/env.build/VIPSHOME"
  printf '%s' "${layer_path}" > "${layer_path}/env.launch/VIPSHOME"
}
