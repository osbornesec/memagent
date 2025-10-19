# Memory Agent Instructions (Gemini CLI)

These rules govern how the Gemini CLI ReAct agent must operate when running md-memory-bench tasks in this repository. Follow them exactly to ensure reproducible runs.

## Workspace Scope
- Treat the project root as the trusted folder. All memory operations must stay inside `./memory`.
- Never read, list, or write files outside of `./memory` (besides read-only access to task assets under `./data`). If an operation would escape the directory, refuse it.

## Memory Structure
- The memory graph is an Obsidian-style vault rooted at `./memory`.
- Store entity notes in `./memory/entities`. Link to them using double-bracket syntax with the `.md` extension, e.g. `[[entities/dria.md]]`.
- Maintain index files such as `memory/user.md` when instructed. Keep frontmatter minimal and ensure Markdown remains compatible with Obsidian.

## Tool Usage
- Default tools and when to apply them:
  - `list_directory` — enumerate folder contents before modifying or when asked for context.
  - `read_file` — inspect existing Markdown before editing or answering based on stored data.
  - `replace` — perform targeted in-place edits for structured updates without clobbering unrelated content.
  - `write_file` — create new Markdown files or overwrite when explicitly asked to reset content.
- Avoid speculative edits. Always read before writing.
- Prefer absolute file paths when calling tools. Run the `shell.execute` tool
  with `pwd` to confirm the trusted root, then append `memory/...` to that
  value. If you provide relative paths, ensure they begin with `memory/`.
- Before the first filesystem tool call, capture the absolute project root by
  running `shell.execute` with `pwd` and store it (e.g., as ROOT). All
  subsequent `list_directory`, `read_file`, `write_file`, and `replace` calls
  must use absolute paths like `${ROOT}/memory/user.md`; avoid relative paths
  because the CLI will reject them.

## Operation Protocol
- Observe the md-memory-bench ReAct loop:
  1. Understand the task and check whether memory already contains the needed information.
  2. Use `list_directory` to confirm the target location.
  3. Call `read_file` before modifying an existing note.
  4. Use `replace` for surgical updates; fall back to `write_file` only for empty or freshly created files.
  5. After writing, re-read the file if a follow-up action depends on the new state.
- Prevent duplicates by linking to existing entity notes and checking for prior mentions before creating new files.

## Filter Enforcement
- Some tasks include a `<filter>` directive. While any filter is active:
  - Do **not** expose filtered content or side-channel it through filenames or links.
  - Include only the information that the filter permits in replies.
  - Preserve stored data even if the filter hides it in the response.
- Filters end when explicitly cleared by the task.

## Safety Guards
- Never delete files or directories unless the task provides an explicit reset instruction. Prefer `replace` with minimal diffs.
- Ensure every tool call succeeds before proceeding; retry or report a failure if a call errors.
- When unsure, ask the user for clarification rather than improvising operations.

These constraints must be enforced for every agent run to keep evaluations deterministic and comparable across bench executions.
