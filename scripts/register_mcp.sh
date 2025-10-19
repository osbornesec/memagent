#!/usr/bin/env bash

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "${script_dir}/.." && pwd)

server_command=${1:-mem-agent-mcp}

require_tool() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "register_mcp.sh: required tool '$1' not found" >&2
    exit 1
  fi
}

require_tool jq

settings_dir="${HOME}/.gemini"
settings_path="${settings_dir}/settings.json"

mkdir -p "$settings_dir"

if [[ ! -f "$settings_path" ]]; then
  printf '{}\n' >"$settings_path"
fi

tmp_file=$(mktemp)

jq \
  --arg cmd "$server_command" \
  --arg cwd "$repo_root" \
  '.mcpServers = (.mcpServers // {}) | .mcpServers["mem-agent"] = {
      command: $cmd,
      args: ["--stdio"],
      cwd: $cwd,
      trust: true
    }' "$settings_path" >"$tmp_file"

mv "$tmp_file" "$settings_path"

echo "Registered mem-agent MCP server in $settings_path"
