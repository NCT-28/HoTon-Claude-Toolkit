# claude-toolkit

Common Claude Code project setup (MCP servers, hooks, skills, CLAUDE.md skeleton),
extracted from HoTon-LmR. Install into any new project with one command.

Source of truth for the toolkit files lives here. Edit here, then re-run
`install.sh` in each project to sync.

## Contents

- `mcp/.mcp.json` — serena (code nav), context7 (lib docs) (context-mode comes from its plugin)
- `claude/settings.json` — 5 hooks wired up (UserPromptSubmit, SessionStart, PreToolUse x1, PostToolUse x2, PreCompact)
- `claude/hooks/*.sh` — the hook scripts themselves (generic, no project-specific paths)
- `claude/skills/mcp-workflow.md`, `verification.md` — behavioral skills referenced by CLAUDE.md.template
- `CLAUDE.md.template` — generic behavioral guidelines section. Project-specific sections
  (Project Overview, Service Map, Key Commands...) are NOT included — add those yourself
  below the toolkit marker in the generated file.

Deliberately excluded: the `verify` skill from HoTon-LmR (hoton-lmu/docker-specific,
not generic), and any code-graph skill — `graphify` (the old pip-installable, self-contained
grapher) is gone. Its replacement, `graphtr`, is backed by the hoton-graphtr MCP server +
Docker + Neo4j and is project-specific, not a generic tool this toolkit can bundle or
auto-build. If a project wants it, run `python3 scripts/init_graphtr_skills.py <target>`
from the HoTon-GrapHTR repo to install the `graphtr`/`graphtr-knowledge` skills into it —
the generic hooks/skills here (`mcp-workflow.md`, `enforce-serena.sh`, `CLAUDE.md.template`)
already check for `graphtr-out/` and route to it when present.

## Install into a project

**Any machine, no local clone needed** — `bootstrap.sh` clones (or pulls, if already
cached) the repo, then runs `install.sh` for you:

```bash
curl -fsSL https://raw.githubusercontent.com/NCT-28/HoTon-Claude-Toolkit/main/bootstrap.sh \
  | bash -s -- /path/to/project
```

Caches the clone at `~/.local/share/claude-toolkit` by default. Override with
`CLAUDE_TOOLKIT_DIR=...` (cache location) or `CLAUDE_TOOLKIT_REPO=...` (a fork/mirror URL).

Already `cd`'d into the target project? Drop the path — it defaults to `$PWD`:

```bash
curl -fsSL https://raw.githubusercontent.com/NCT-28/HoTon-Claude-Toolkit/main/bootstrap.sh | bash
```

**Already have this repo cloned locally** — call `install.sh` directly:

```bash
~/Desktop/workplace/develop/HoTon-Project/claude-toolkit/install.sh /path/to/project   # or cd into it and omit the arg
```

Idempotent:
- `.claude/settings.json`, `.claude/hooks/*.sh`, `.claude/skills/{mcp-workflow.md,verification.md}`
  are synced from the toolkit; a differing existing copy is backed up to `*.bak-<timestamp>` first.
- `.mcp.json` is merged (existing project servers win over toolkit servers on name clash), old file backed up.
- `CLAUDE.md` is only created if missing — an existing one is never touched or overwritten.

After copying files, by default also runs (local/offline, no LLM calls):
- `serena project index <target>` — auto-creates `.serena/project.yml`, builds the LSP symbol
  cache. Declines every "enable additional language?" prompt, keeping only the detected main language.

Skip with `--skip-index` (e.g. very large repo, or you'd rather trigger it
manually later):

```bash
~/Desktop/workplace/develop/HoTon-Project/claude-toolkit/install.sh --skip-index /path/to/project
```

This step is skipped (non-fatal, noted in the "Skipped" summary) if `serena`
isn't on `$PATH`, or if the command itself fails.

Also installs, or updates to the latest version, these Claude Code plugins:
[`superpowers`](https://github.com/obra/superpowers),
[`context-mode`](https://github.com/mksglu/context-mode) and
[`caveman`](https://github.com/JuliusBrussee/caveman). Runs `uv tool upgrade serena-agent`
when serena was installed with `uv`. A `context-mode` entry in the project's `.mcp.json`
that points into the plugin cache is removed, since the plugin provides the server.
**These are global, user-scope changes**: they apply to every project you open.
Restart Claude Code to load new versions. Skip with `--skip-plugins`.

```bash
~/Desktop/workplace/develop/HoTon-Project/claude-toolkit/install.sh --skip-index --skip-plugins /path/to/project
```

## Requirements

- `jq` (JSON merge/backup diffing)
- `serena` on `$PATH` for the auto-index step (skipped otherwise)
- `claude` CLI on `$PATH` for the plugin step (skipped otherwise)

## Updating the toolkit itself

Pull changes from whichever project you improved a hook/skill in, then re-run
`install.sh` in other projects to propagate.
