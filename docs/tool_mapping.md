# mem-agent → Gemini CLI Tool Mapping

| mem-agent API | Gemini CLI Tool | Notes |
| --- | --- | --- |
| `list_directory` | `filesystem.list_directory` | Accepts a relative `path`; restrict to `memory/` and child folders. |
| `read_file` | `filesystem.read_file` | Use before every edit to anchor replacements in the current content. |
| `write_file` | `filesystem.write_file` | Create or fully overwrite Markdown; requires explicit string body and path under `memory/`. |
| `replace` | `text.replace` | Provide `path`, `match`, and `replacement` fields; ensures minimal diffs for incremental edits. |
| `shell` passthrough | `shell.execute` | Only for safe commands (e.g., `ls`, `cat`) when mem-agent exposes shell utilities; never escape the trusted root. |
| `search` | `filesystem.search` | Optional helper for keyword lookups when large notes are present. |

All tools are invoked through `gemini run --tool <tool-name>` when the CLI requires a direct call. The evaluation runner wraps these invocations so that agents can stay within the prescribed interface while producing deterministic traces.
