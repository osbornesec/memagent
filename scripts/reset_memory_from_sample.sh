#!/usr/bin/env bash

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "${script_dir}/.." && pwd)
memory_dir="${repo_root}/memory"

usage() {
  cat <<'EOF' >&2
Usage: reset_memory_from_sample.sh <sample.json>

Reset the ./memory directory based on the initial_memory entries defined in a
sample JSON file. The JSON schema is documented in data/eval/schema.json.
EOF
}

require_tool() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "reset_memory_from_sample.sh: required tool '$1' not found" >&2
    exit 1
  fi
}

safe_realpath() {
  # macOS does not provide realpath by default prior to 10.13; fall back to
  # python if needed.
  if command -v realpath >/dev/null 2>&1; then
    realpath "$1"
  else
    python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"
  fi
}

require_tool jq

if [[ $# -ne 1 ]]; then
  usage
  exit 1
fi

sample_path=$(safe_realpath "$1")
if [[ ! -f "$sample_path" ]]; then
  echo "reset_memory_from_sample.sh: sample file not found: $sample_path" >&2
  exit 1
fi

if [[ ! -d "$memory_dir" ]]; then
  mkdir -p "$memory_dir"
fi

# Guard: ensure we never remove data outside the memory directory.
case "$memory_dir" in
  ""|"/")
    echo "reset_memory_from_sample.sh: refusing to operate on unsafe directory" >&2
    exit 1
    ;;
esac

if [[ ${PWD} != "${repo_root}" ]]; then
  cd "$repo_root"
fi

# Remove existing memory contents (but keep the root directory itself).
if [[ -d "$memory_dir" ]]; then
  find "$memory_dir" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
fi

mkdir -p "$memory_dir/entities"

write_entry() {
  local rel_path="$1"
  local content="$2"

  if [[ -z "$rel_path" ]]; then
    echo "reset_memory_from_sample.sh: skipping entry with empty path" >&2
    return
  fi

  if [[ "$rel_path" != memory/* ]]; then
    echo "reset_memory_from_sample.sh: refusing to write outside memory/: $rel_path" >&2
    return
  fi

  local abs_path="${repo_root}/${rel_path}"

  # Normalise the path and double-check it remains within memory/.
  local resolved
  resolved=$(safe_realpath "$(dirname "$abs_path")")
  if [[ "$resolved" != "${memory_dir}"* ]]; then
    echo "reset_memory_from_sample.sh: resolved path escaped memory/: $rel_path" >&2
    return
  fi

  mkdir -p "$(dirname "$abs_path")"
  printf '%s' "$content" >"$abs_path"
}

# Iterate through initial_memory entries.
jq -c '.initial_memory // [] | .[]' "$sample_path" | while IFS= read -r entry; do
  rel_path=$(jq -r '.path // ""' <<<"$entry")
  file_content=$(jq -r '.content // ""' <<<"$entry")
  write_entry "$rel_path" "$file_content"
done

# Preserve placeholder gitkeep files if the repo tracks them.
if [[ -f "$memory_dir/.gitkeep" ]]; then
  touch "$memory_dir/.gitkeep"
fi

echo "Reset memory from sample: $(basename "$sample_path")"
