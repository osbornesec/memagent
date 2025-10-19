#!/usr/bin/env bash

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "${script_dir}/.." && pwd)
memory_dir="${repo_root}/memory"

usage() {
  cat <<'EOF' >&2
Usage: dump_memory.sh <command> [args]

Commands:
  tree                 Print a sorted tree listing of memory/ to stdout.
  snapshot <filepath>  Create a canonical textual snapshot of memory/ and
                       write it to <filepath>.
EOF
}

require_memory() {
  if [[ ! -d "$memory_dir" ]]; then
    echo "dump_memory.sh: memory directory not found: $memory_dir" >&2
    exit 1
  fi
}

hash_file() {
  local target="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$target" | awk '{print $1}'
  else
    shasum -a 256 "$target" | awk '{print $1}'
  fi
}

dump_tree() {
  require_memory
  (
    cd "$memory_dir"
    find . -print | sed 's#^\.\/?##' | sort
  )
}

make_snapshot() {
  require_memory
  local outfile="$1"
  mkdir -p "$(dirname "$outfile")"
  : >"$outfile"
  {
    printf '# memory snapshot\n'
    printf '# generated: %s\n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')"
    printf '# root: %s\n' "$memory_dir"

    while IFS= read -r -d '' file; do
      local rel="${file#${memory_dir}/}"
      local hash
      hash=$(hash_file "$file")
      printf '\n## %s\n' "$rel"
      printf 'sha256: %s\n' "$hash"
      printf '```markdown\n'
      cat "$file"
      printf '\n```\n'
    done < <(find "$memory_dir" -type f -print0 | sort -z)
  } >"$outfile"
}

if [[ $# -lt 1 ]]; then
  usage
  exit 1
fi

case "$1" in
  tree)
    dump_tree
    ;;
  snapshot)
    if [[ $# -ne 2 ]]; then
      usage
      exit 1
    fi
    make_snapshot "$2"
    ;;
  *)
    usage
    exit 1
    ;;
esac
