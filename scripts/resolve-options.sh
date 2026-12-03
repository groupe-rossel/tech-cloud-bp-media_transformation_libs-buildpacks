#!/usr/bin/env bash

MTL_CANONICAL_OPTIONS=(
  exiftool
  librsvg
  poppler
  libvips-tools
  ffmpeg
)

mtl_resolve_options() {
  local raw_options="${BP_MTL_OPTIONS:-}"
  local remaining="${raw_options}"
  local token
  local all_selected=0
  local nonempty_count=0
  local -A selected=()
  MTL_SELECTED_OPTIONS=()

  if [[ -z "${raw_options}" ]]; then
    return 0
  fi

  while :; do
    if [[ "${remaining}" == *";"* ]]; then
      token="${remaining%%;*}"
      remaining="${remaining#*;}"
      local has_more=1
    else
      token="${remaining}"
      local has_more=0
    fi

    token="${token#"${token%%[![:space:]]*}"}"
    token="${token%"${token##*[![:space:]]}"}"

    if [[ -n "${token}" ]]; then
      nonempty_count=$((nonempty_count + 1))
      case "${token}" in
        all)
          all_selected=1
          ;;
        exiftool|librsvg|poppler|libvips-tools|ffmpeg)
          selected["${token}"]=1
          ;;
        *)
          echo "ERROR: Unknown library '${token}' in BP_MTL_OPTIONS='${raw_options}'" >&2
          return 1
          ;;
      esac
    fi

    if ((has_more == 0)); then
      break
    fi
  done

  if ((all_selected == 1)); then
    if ((nonempty_count != 1)); then
      echo "ERROR: 'all' must be the only non-empty entry in BP_MTL_OPTIONS='${raw_options}'" >&2
      return 1
    fi
    MTL_SELECTED_OPTIONS=("${MTL_CANONICAL_OPTIONS[@]}")
    return 0
  fi

  local option
  for option in "${MTL_CANONICAL_OPTIONS[@]}"; do
    if [[ -n "${selected[${option}]+x}" ]]; then
      MTL_SELECTED_OPTIONS+=("${option}")
    fi
  done
}
