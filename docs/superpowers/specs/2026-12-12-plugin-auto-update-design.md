# Auto-update plugins on install

## Intent
Re-running the `curl ... bootstrap.sh | bash` command must leave the machine and the
target project on the latest versions. Today it keeps old ones.

## Problems
- `install.sh` skips `superpowers` when it is already installed.
- `mcp/.mcp.json` pins `context-mode/1.0.162/start.mjs`. Version 2.2.9 uses `server.mjs`.
- The `.mcp.json` merge lets existing entries win, so stale entries never change.

## Goals
- Install or update `superpowers`, `context-mode`, `caveman` on every run.
- Upgrade `serena` with `uv tool upgrade serena-agent`.
- Stop pinning a `context-mode` version anywhere.

## Non-goals
- Updating plugins the toolkit does not depend on.
- Version pinning or rollback.

## Approaches
- **A (chosen):** install context-mode as a plugin, which ships its own MCP server,
  and drop the `.mcp.json` entry. No path to maintain, no duplicate server.
- **B:** keep the entry and rewrite its path to the newest cached version. Needs a
  re-run after every update and keeps a duplicate server.

## Design
1. `install.sh` runs the plugin step before the `.mcp.json` step. For each plugin:
   add the marketplace if missing, `claude plugin marketplace update <name>`, then
   `claude plugin install` if missing or `claude plugin update` if present, at user scope.

   | Plugin | Marketplace source |
   |---|---|
   | `superpowers@superpowers-dev` | `obra/superpowers` |
   | `context-mode@context-mode` | `mksglu/context-mode` |
   | `caveman@caveman` | `JuliusBrussee/caveman` |

2. Upgrade serena if `uv` manages it.
3. Remove `context-mode` from `mcp/.mcp.json`.
4. In the target `.mcp.json`, remove the `context-mode` entry only when its args point
   into `plugins/cache/context-mode/` **and** the plugin is confirmed installed.
   A custom entry stays. The file is already backed up before the merge.
5. `--skip-plugins` skips steps 1, 2 and 4.
6. A failed install or update is listed under "Skipped" with the manual command.
   The script continues. It does not pass `-y`, so a marketplace-declared command is
   never accepted automatically.
7. Update `README.md` and the `install.sh` header comment.

## Notes
- Plugin updates are user scope: they affect every project on the machine.
- Claude Code must be restarted to load new versions.
- `bootstrap.sh` already pulls the latest toolkit; it needs no change.

## Verification
- `bash -n install.sh`.
- Run against a temp project holding the old pinned entry: entry removed, backup
  created, plugin versions current.
- Run with `--skip-plugins`: entry and plugins untouched.
