#!/bin/bash
# Claude Code status line for Drag. Saves the status JSON, which holds your real limits, for the pack to read.
# If you already had a status line, put its command in ~/Library/Application Support/Drag/next-statusline
# and it keeps working: this script passes the same JSON on to it.
DIR="$HOME/Library/Application Support/Drag"
INPUT="$(cat)"
mkdir -p "$DIR"
touch "$DIR/statusline-ran" # lets Drag tell "never ran" (e.g. an IDE without status lines) from "no limits yet"
# Limits are missing until a session's first reply, so never overwrite good data with nothing.
case "$INPUT" in
  *'"rate_limits"'*) TMP="$(mktemp "$DIR/.status.XXXXXX")" && printf '%s' "$INPUT" > "$TMP" && mv "$TMP" "$DIR/claude-status.json" ;;
esac
if [ -s "$DIR/next-statusline" ]; then printf '%s' "$INPUT" | bash "$DIR/next-statusline"; fi
