#!/usr/bin/env bash

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "${script_dir}/.." && pwd)

sample_path="${repo_root}/data/eval/demo/smoke.json"

if [[ ! -f "$sample_path" ]]; then
  echo "smoke.sh: smoke sample not found at $sample_path" >&2
  exit 1
fi

"${repo_root}/scripts/run_bench.sh" --run-id smoke --sample "$sample_path"
