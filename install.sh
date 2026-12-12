#!/usr/bin/env bash
# Install the shared Claude Code toolkit (mcp servers, hooks, skills, CLAUDE.md
# skeleton) into a project. Safe to re-run (idempotent, backs up before overwrite).
#
# Usage:
#   ~/dotfiles/claude-toolkit/install.sh [--skip-index] [--skip-plugins] [target-dir]
#   (defaults to $PWD if target-dir omitted)
#
# By default, after copying files, also runs `serena project index` (builds the
# LSP symbol cache) against the target project — local/offline, no LLM calls.
# Pass --skip-index to skip that (e.g. very large repo, or you want to trigger
# it manually later).
#
# Does NOT install a code-graph skill (graphtr-out/): that's project-specific,
# backed by the hoton-graphtr MCP server + Docker, and is set up per-project via
# HoTon-GrapHTR's own scripts/init_graphtr_skills.py, not by this toolkit.
#
# Also installs or updates the `superpowers`, `context-mode` and `caveman` Claude
# Code plugins and runs `uv tool upgrade serena-agent`. These are global,
# user-scope changes (not per-project). Pass --skip-plugins to skip them.

set -euo pipefail

SKIP_INDEX=false
SKIP_PLUGINS=false
ARGS=()
for arg in "$@"; do
  case "$arg" in
    --skip-index) SKIP_INDEX=true ;;
    --skip-plugins) SKIP_PLUGINS=true ;;
    *) ARGS+=("$arg") ;;
  esac
done

# Resolve this script's own dir, following symlinks, without GNU-only readlink -f.
resolve_dir() {
  local src="$1"
  while [ -L "$src" ]; do
    local dir
    dir="$(cd -P "$(dirname "$src")" && pwd)"
    src="$(readlink "$src")"
    [[ "$src" != /* ]] && src="$dir/$src"
  done
  cd -P "$(dirname "$src")" && pwd
}
TOOLKIT_DIR="$(resolve_dir "${BASH_SOURCE[0]}")"

TARGET="${ARGS[0]:-$PWD}"
if [ ! -d "$TARGET" ]; then
  echo "error: target dir '$TARGET' does not exist" >&2
  exit 1
fi
TARGET="$(cd "$TARGET" && pwd)"

if ! command -v jq >/dev/null 2>&1; then
  echo "error: jq required (used for JSON merge/backup checks)" >&2
  exit 1
fi

TS="$(date +%Y%m%d-%H%M%S)"
installed=()
skipped=()
backed_up=()

echo "Installing claude-toolkit into: $TARGET"

mkdir -p "$TARGET/.claude/hooks" "$TARGET/.claude/skills"

# --- settings.json: back up if different, then overwrite ---
dst="$TARGET/.claude/settings.json"
src="$TOOLKIT_DIR/claude/settings.json"
if [ -f "$dst" ] && ! cmp -s "$src" "$dst"; then
  cp "$dst" "$dst.bak-$TS"
  backed_up+=(".claude/settings.json -> settings.json.bak-$TS")
fi
if [ ! -f "$dst" ] || ! cmp -s "$src" "$dst"; then
  cp "$src" "$dst"
  installed+=(".claude/settings.json")
else
  skipped+=(".claude/settings.json (identical)")
fi

# --- hooks: always sync from toolkit (generic, no project-specific edits expected) ---
for f in "$TOOLKIT_DIR"/claude/hooks/*.sh; do
  name="$(basename "$f")"
  dst="$TARGET/.claude/hooks/$name"
  if [ -f "$dst" ] && ! cmp -s "$f" "$dst"; then
    cp "$dst" "$dst.bak-$TS"
    backed_up+=(".claude/hooks/$name -> $name.bak-$TS")
  fi
  cp "$f" "$dst"
  chmod +x "$dst"
  installed+=(".claude/hooks/$name")
done

# --- skills: mcp-workflow.md, verification.md ---
for name in mcp-workflow.md verification.md; do
  src="$TOOLKIT_DIR/claude/skills/$name"
  dst="$TARGET/.claude/skills/$name"
  if [ -f "$dst" ] && ! cmp -s "$src" "$dst"; then
    cp "$dst" "$dst.bak-$TS"
    backed_up+=(".claude/skills/$name -> $name.bak-$TS")
  fi
  cp "$src" "$dst"
  installed+=(".claude/skills/$name")
done

# --- plugins + serena: global user-scope, install if missing, else update ---
# Runs before the .mcp.json step, which needs to know context-mode is installed.
CONTEXT_MODE_READY=false

plugin_installed() {
  claude plugin list --json </dev/null 2>/dev/null |
    jq -e --arg id "$1" 'any(.[]; .id == $id and .scope == "user")' >/dev/null 2>&1
}

sync_plugin() {
  local id="$1" source="$2" marketplace="${1#*@}" action=install
  claude plugin marketplace add "$source" </dev/null >/dev/null 2>&1 || true
  if ! claude plugin marketplace update "$marketplace" </dev/null >/dev/null 2>&1; then
    skipped+=("$id marketplace refresh (failed — run 'claude plugin marketplace update $marketplace')")
  fi
  if plugin_installed "$id"; then action=update; fi
  if claude plugin "$action" "$id" --scope user </dev/null >/dev/null 2>&1; then
    installed+=("$id plugin ($action, global — applies to all projects)")
  else
    skipped+=("$id plugin ($action failed — run 'claude plugin $action $id --scope user' manually)")
  fi
}

if [ "$SKIP_PLUGINS" = true ]; then
  skipped+=("plugins and serena upgrade (--skip-plugins passed)")
else
  if command -v claude >/dev/null 2>&1; then
    echo "Installing/updating plugins (global, user-scope)..."
    sync_plugin superpowers@superpowers-dev obra/superpowers
    sync_plugin context-mode@context-mode mksglu/context-mode
    sync_plugin caveman@caveman JuliusBrussee/caveman
    if plugin_installed context-mode@context-mode; then CONTEXT_MODE_READY=true; fi
  else
    skipped+=("plugins ('claude' CLI not on \$PATH)")
  fi

  if command -v uv >/dev/null 2>&1 && uv tool list 2>/dev/null | grep '^serena-agent ' >/dev/null; then
    if uv tool upgrade serena-agent </dev/null >/dev/null 2>&1; then
      installed+=("serena-agent (upgraded)")
    else
      skipped+=("serena upgrade (failed — run 'uv tool upgrade serena-agent' manually)")
    fi
  else
    skipped+=("serena upgrade (serena-agent not installed via uv)")
  fi
fi

# --- .mcp.json: merge mcpServers, don't clobber project-specific servers ---
dst="$TARGET/.mcp.json"
if [ -f "$dst" ]; then
  cp "$dst" "$dst.bak-$TS"
  backed_up+=(".mcp.json -> .mcp.json.bak-$TS")
  jq -s '.[0].mcpServers as $existing | .[1].mcpServers as $new |
         .[0] + {mcpServers: ($new + $existing)}' \
    "$dst" "$TOOLKIT_DIR/mcp/.mcp.json" > "$dst.tmp"
  mv "$dst.tmp" "$dst"
  installed+=(".mcp.json (merged)")
else
  cp "$TOOLKIT_DIR/mcp/.mcp.json" "$dst"
  installed+=(".mcp.json")
fi

# context-mode now ships its MCP server via the plugin. Drop the entry older
# toolkit versions wrote (pinned cache path); custom entries are left alone.
if [ "$CONTEXT_MODE_READY" = true ] &&
  jq -e '(.mcpServers["context-mode"].args // []) | any(contains("plugins/cache/context-mode/"))' "$dst" >/dev/null; then
  jq 'del(.mcpServers["context-mode"])' "$dst" > "$dst.tmp"
  mv "$dst.tmp" "$dst"
  installed+=(".mcp.json (removed pinned context-mode entry)")
fi

# --- CLAUDE.md: never overwrite existing project content ---
dst="$TARGET/CLAUDE.md"
if [ -f "$dst" ]; then
  skipped+=("CLAUDE.md (exists — see $TOOLKIT_DIR/CLAUDE.md.template for the shared sections to diff/merge by hand)")
else
  cp "$TOOLKIT_DIR/CLAUDE.md.template" "$dst"
  installed+=("CLAUDE.md (from template — fill in Project Overview)")
fi

# --- serena: index project (auto-creates .serena/project.yml, local LSP symbol cache) ---
if [ "$SKIP_INDEX" = false ]; then
  if command -v serena >/dev/null 2>&1; then
    echo "Indexing project with serena..."
    # decline every "enable additional language?" prompt (finite feed, avoids
    # SIGPIPE-from-`yes`-under-set-o-pipefail reporting a false failure)
    if printf 'n\n%.0s' {1..30} | serena project index "$TARGET" >/dev/null 2>&1; then
      installed+=(".serena/ (indexed)")
    else
      skipped+=("serena index (command failed — run 'serena project index $TARGET' manually to see the error)")
    fi
  else
    skipped+=("serena index (serena not on \$PATH)")
  fi
else
  skipped+=("serena index (--skip-index passed)")
fi

echo
echo "Installed:"
for i in "${installed[@]}"; do echo "  + $i"; done
if [ "${#backed_up[@]}" -gt 0 ]; then
  echo "Backed up (differed from toolkit version):"
  for i in "${backed_up[@]}"; do echo "  ~ $i"; done
fi
if [ "${#skipped[@]}" -gt 0 ]; then
  echo "Skipped:"
  for i in "${skipped[@]}"; do echo "  - $i"; done
fi
echo
echo "Done. Review .mcp.json / CLAUDE.md, then restart Claude Code session in this project."
