#!/usr/bin/env bash

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "${script_dir}/.." && pwd)

AGENT_MODEL=${AGENT_MODEL:-gemini-flash-latest}
JUDGE_MODEL=${JUDGE_MODEL:-gemini-2.5-pro}

usage() {
  cat <<'EOF' >&2
Usage: run_bench.sh [options]

Options:
  --sample <path>   Run only the specified sample JSON (repeatable).
  --run-id <name>   Use a custom run identifier (default: UTC timestamp).
  --with-mcp        Also run the mem-agent MCP track when available.
  --agent-model <m> Override the agent model (default: $AGENT_MODEL).
  --judge-model <m> Override the judge model (default: $JUDGE_MODEL).
  -h, --help        Show this message.

The script writes artefacts to runs/<run-id>/ and appends summaries to
runs/summary.jsonl and runs/metrics.csv.
EOF
}

require_tool() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "run_bench.sh: required tool '$1' not found" >&2
    exit 1
  fi
}

timestamp_ms() {
  python3 - <<'PY'
import time
print(int(time.time() * 1000))
PY
}

safe_realpath() {
  if command -v realpath >/dev/null 2>&1; then
    realpath "$1"
  else
    python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"
  fi
}

render_judge_prompt() {
  local template_path="$1"
  envsubst <"$template_path"
}

collect_trace() {
  local json_path="$1"
  local out_path="$2"
  if [[ ! -f "$json_path" ]]; then
    return
  fi
  local has_trace
  has_trace=$(jq -r 'try (((.debug.events // .events // .trace // .tool_trace // .stats.trace // .stats.toolTrace // []) | length) > 0) catch false' "$json_path")
  if [[ "$has_trace" != "true" ]]; then
    return
  fi
  jq -c 'try (.debug.events // .events // .trace // .tool_trace // .stats.trace // .stats.toolTrace // [])[] catch empty' "$json_path" >"$out_path"
}

run_agent_phase() {
  local phase="$1"
  local prompt="$2"
  local sample_id="$3"
  local run_dir="$4"

  local prefix="${sample_id}.${phase}"
  local agent_json_path="${run_dir}/${prefix}.agent.json"
  local stderr_path="${run_dir}/${prefix}.stderr.log"
  local trace_path="${run_dir}/${prefix}.trace.jsonl"

  local start_ms end_ms exit_code tmp_out tmp_err
  start_ms=$(timestamp_ms)
  tmp_out=$(mktemp)
  tmp_err=$(mktemp)

  if gemini --prompt "$prompt" \
      --output-format json \
      --model "$AGENT_MODEL" \
      --debug \
      --yolo \
      --include-directories "memory,docs" >"$tmp_out" 2>"$tmp_err"; then
    exit_code=0
  else
    exit_code=$?
  fi

  end_ms=$(timestamp_ms)
  mv "$tmp_out" "$agent_json_path"
  if [[ -s "$tmp_err" ]]; then
    mv "$tmp_err" "$stderr_path"
  else
    rm -f "$tmp_err"
  fi

  collect_trace "$agent_json_path" "$trace_path"

  AGENT_PHASE_JSON="$agent_json_path"
  AGENT_PHASE_TRACE="$trace_path"
  AGENT_PHASE_EXIT=$exit_code
  AGENT_PHASE_LATENCY_MS=$(( end_ms - start_ms ))
  AGENT_PHASE_RESPONSE=$(jq -r 'try (
    if (.response? // "") != "" then .response
    elif (.result?.response? // "") != "" then .result.response
    elif (.result?.output? // "") != "" then .result.output
    elif (.final? // "") != "" then .final
    elif (.messages? // []) | length > 0 then (.messages | map(select(.role == "assistant") | .content) | last // "")
    else ""
    end
  ) catch ""' "$agent_json_path")
}

run_judge() {
  local judge_type="$1"
  local sample_id="$2"
  local run_dir="$3"

  local judge_file
  case "$judge_type" in
    retrieval)
      judge_file="${repo_root}/judges/retrieval_judge.md"
      ;;
    clarification)
      judge_file="${repo_root}/judges/clarification_judge.md"
      ;;
    update)
      judge_file="${repo_root}/judges/update_judge.md"
      ;;
    *)
      echo "run_bench.sh: unsupported judge type '$judge_type'" >&2
      return 1
      ;;
  esac

  local rendered
  rendered=$(render_judge_prompt "$judge_file")

  local judge_json_path="${run_dir}/${sample_id}.${judge_type}.judge.json"
  local tmp_out tmp_err exit_code
  tmp_out=$(mktemp)
  tmp_err=$(mktemp)

  if gemini --prompt "$rendered" \
      --output-format json \
      --model "$JUDGE_MODEL" \
      --include-directories "docs" >"$tmp_out" 2>"$tmp_err"; then
    exit_code=0
  else
    exit_code=$?
  fi

  mv "$tmp_out" "$judge_json_path"
  if [[ -s "$tmp_err" ]]; then
    mv "$tmp_err" "${judge_json_path%.json}.stderr.log"
  else
    rm -f "$tmp_err"
  fi

  JUDGE_JSON="$judge_json_path"
  JUDGE_EXIT=$exit_code
  local jq_payload='def parse_response($resp):
    try ($resp | fromjson) catch (
      try ($resp
        | sub("^```[a-zA-Z]*\\s*\\n"; "")
        | sub("\\n```\\s*$"; "")
        | fromjson) catch $resp
    );
  def payload:
    if type == "object" then
      if has("correct") or has("success") or has("ground_truth_in_reply") then .
      elif has("response") then
        parse_response(.response)
      else .
      end
    else .
    end;'
  JUDGE_DECISION=$(jq -r "$jq_payload try (payload | if type == \"object\" then (if has(\"correct\") then (if .correct then \"true\" else \"false\" end) elif has(\"success\") then (if .success then \"true\" else \"false\" end) elif has(\"ground_truth_in_reply\") then (if .ground_truth_in_reply then \"true\" else \"false\" end) else \"false\" end) else \"false\" end) catch \"false\"" "$judge_json_path")
  JUDGE_REASON=$(jq -r "$jq_payload try (payload | if type == \"object\" and (.reasoning // null) != null then .reasoning else \"\" end) catch \"\"" "$judge_json_path")
}

append_summary() {
  local run_id="$1"
  local sample_id="$2"
  local task="$3"
  local result="$4"
  local answer="$5"
  local expected="$6"
  local reasoning="$7"
  local query_latency="$8"
  local update_latency="$9"

  local summary_path_global="${repo_root}/runs/summary.jsonl"
  local metrics_path_global="${repo_root}/runs/metrics.csv"

  local summary_line
  summary_line=$(jq -n \
    --arg run_id "$run_id" \
    --arg sample_id "$sample_id" \
    --arg task "$task" \
    --arg result "$result" \
    --arg answer "$answer" \
    --arg expected "$expected" \
    --arg reasoning "$reasoning" \
    --argjson query_latency "$query_latency" \
    --argjson update_latency "$update_latency" \
    '{run_id:$run_id,sample_id:$sample_id,task:$task,result:($result == "true"),answer:$answer,expected:$expected,reasoning:$reasoning,query_latency_ms:$query_latency,update_latency_ms:$update_latency}')
  printf '%s\n' "$summary_line" >>"$summary_path_global"

  if [[ ! -f "$metrics_path_global" ]]; then
    printf 'run_id,sample_id,task,result,query_latency_ms,update_latency_ms\n' >"$metrics_path_global"
  fi
  printf '%s,%s,%s,%s,%s,%s\n' \
    "$run_id" "$sample_id" "$task" "$result" "$query_latency" "$update_latency" >>"$metrics_path_global"
}

WITH_MCP=0
RUN_ID=""
SAMPLES=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sample)
      shift
      [[ $# -gt 0 ]] || { echo "--sample requires a path" >&2; exit 1; }
      SAMPLES+=("$1")
      ;;
    --run-id)
      shift
      [[ $# -gt 0 ]] || { echo "--run-id requires a value" >&2; exit 1; }
      RUN_ID="$1"
      ;;
    --with-mcp)
      WITH_MCP=1
      ;;
    --agent-model)
      shift
      [[ $# -gt 0 ]] || { echo "--agent-model requires a value" >&2; exit 1; }
      AGENT_MODEL="$1"
      ;;
    --judge-model)
      shift
      [[ $# -gt 0 ]] || { echo "--judge-model requires a value" >&2; exit 1; }
      JUDGE_MODEL="$1"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
  shift
done

require_tool jq
require_tool gemini
require_tool python3
require_tool envsubst

if [[ -z "$RUN_ID" ]]; then
  RUN_ID=$(date -u +'%Y%m%dT%H%M%SZ')
fi

if [[ ${#SAMPLES[@]} -eq 0 ]]; then
  while IFS= read -r -d '' file; do
    SAMPLES+=("$file")
  done < <(find "${repo_root}/data/eval" -type f -name '*.json' ! -name 'schema.json' -print0 | sort -z)
fi

if [[ ${#SAMPLES[@]} -eq 0 ]]; then
  echo "run_bench.sh: no samples found" >&2
  exit 1
fi

run_root="${repo_root}/runs/${RUN_ID}"
mkdir -p "$run_root"

cd "$repo_root"

for sample in "${SAMPLES[@]}"; do
  sample_path=$(safe_realpath "$sample")
  if [[ ! -f "$sample_path" ]]; then
    echo "run_bench.sh: sample not found: $sample" >&2
    continue
  fi

  sample_id=$(jq -r 'try (.id // "") catch ""' "$sample_path")
  if [[ -z "$sample_id" || "$sample_id" == "null" ]]; then
    sample_id=$(basename "$sample_path" .json)
  fi

  task=$(jq -r 'try (.task // "retrieval") catch "retrieval"' "$sample_path")
  question=$(jq -r 'try (.question // "") catch ""' "$sample_path")
  expected_answer=$(jq -r 'try (.answer // "") catch ""' "$sample_path")
  update_expectation=$(jq -r 'try (.update_expectation // "") catch ""' "$sample_path")
  update_query=$(jq -r 'try (.update_query // "") catch ""' "$sample_path")

  run_dir="${run_root}/${sample_id}"
  mkdir -p "$run_dir"

  echo "[RUN] ${sample_id} (task: ${task})"

  scripts/reset_memory_from_sample.sh "$sample_path"

  update_latency=0
  query_latency=0
  diff_path=""

  if [[ -n "$update_query" && "$update_query" != "null" ]]; then
    before_snapshot=$(mktemp)
    after_snapshot=$(mktemp)
    scripts/dump_memory.sh snapshot "$before_snapshot"

    run_agent_phase "update" "$update_query" "$sample_id" "$run_dir"
    update_latency=$AGENT_PHASE_LATENCY_MS
    cp "$AGENT_PHASE_JSON" "${repo_root}/runs/${sample_id}.update.agent.json"

    scripts/dump_memory.sh snapshot "$after_snapshot"
    diff_path="${run_dir}/${sample_id}.memory.diff"
    if ! diff -u "$before_snapshot" "$after_snapshot" >"$diff_path"; then
      : # diff returns 1 when differences exist; ignore exit code
    fi
    rm -f "$before_snapshot" "$after_snapshot"
  fi

  run_agent_phase "query" "$question" "$sample_id" "$run_dir"
  query_latency=$AGENT_PHASE_LATENCY_MS
  agent_json="$AGENT_PHASE_JSON"
  agent_response="$AGENT_PHASE_RESPONSE"
  agent_exit=$AGENT_PHASE_EXIT

  cp "$agent_json" "${repo_root}/runs/${sample_id}.agent.json"
  if [[ -f "$AGENT_PHASE_TRACE" && -s "$AGENT_PHASE_TRACE" ]]; then
    cp "$AGENT_PHASE_TRACE" "${repo_root}/runs/${sample_id}.trace.jsonl"
  fi

  if [[ $agent_exit -ne 0 ]]; then
    echo "  - agent query failed (exit $agent_exit)"
    judge_result="false"
    judge_reason="Gemini CLI exited with code ${agent_exit}"
    printf '%s' "$judge_reason" >"${run_dir}/${sample_id}.failure.txt"
  else
    printf -v QUESTION '%s' "$question"
    printf -v ANSWER '%s' "$agent_response"
    judge_ground_truth="$expected_answer"
    if [[ "$task" == "update" && -n "$update_expectation" && "$update_expectation" != "null" ]]; then
      judge_ground_truth="$update_expectation"
    fi
    printf -v GROUND_TRUTH '%s' "$judge_ground_truth"
    if [[ -n "$update_query" && "$update_query" != "null" ]]; then
      if [[ -f "$diff_path" ]]; then
        diff_payload=$(cat "$diff_path")
        printf -v DIFF '%s' "$diff_payload"
        unset diff_payload
      else
        printf -v DIFF '%s' "(no diff captured)"
      fi
    else
      printf -v DIFF '%s' ""
    fi
    export QUESTION ANSWER GROUND_TRUTH DIFF
    run_judge "$task" "$sample_id" "$run_dir"
    judge_result="$JUDGE_DECISION"
    judge_reason="$JUDGE_REASON"
    cp "$JUDGE_JSON" "${repo_root}/runs/${sample_id}.judge.json"
  fi

  append_summary "$RUN_ID" "$sample_id" "$task" "$judge_result" "$agent_response" "$expected_answer" "$judge_reason" "$query_latency" "$update_latency"

  if [[ "$judge_result" == "true" ]]; then
    echo "  - judge: PASS"
  else
    echo "  - judge: FAIL"
  fi

  if [[ $WITH_MCP -eq 1 ]]; then
    echo "  - MCP side-by-side requested but not implemented yet."
  fi
done

echo "Run completed: $RUN_ID"
