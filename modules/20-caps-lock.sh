#!/usr/bin/env bash
# Caps Lock as a layout switch, never as Caps Lock.
#
# The actual behavior lives in ~/.config/hypr/keymap.xkb: <CAPS> is mapped to
# ISO_Next_Group, so it switches between the layouts in
# ~/.config/omarchy/keyboard-layouts and cannot toggle the Lock modifier.
#
# This module keeps that setting in place after `omarchy refresh hyprland`
# resets input.lua, and repairs a keymap whose <CAPS> line was regenerated with
# the default Caps_Lock symbol.
set -euo pipefail

REPO_DIR="${REPO_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
source "$REPO_DIR/lib/common.sh"

if [[ ${1:-} == --dry-run ]]; then
  DRY_RUN=1
fi

CONFIG="$HOME/.config/omarchy/caps-lock.conf"
INPUT="$HOME/.config/hypr/input.lua"
KEYMAP="$HOME/.config/hypr/keymap.xkb"
SAVED_INPUT="$SETTINGS_DIR/.config/hypr/input.lua"
SAVED_KEYMAP="$SETTINGS_DIR/.config/hypr/keymap.xkb"

mode=layout
if [[ -f $CONFIG ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG"
  mode=${CAPS_LOCK_MODE:-layout}
fi
[[ $mode == layout ]] || die "unsupported CAPS_LOCK_MODE=$mode; this repository only supports layout switching"

if [[ ! -f $KEYMAP ]]; then
  [[ -f $SAVED_KEYMAP ]] || die "$KEYMAP not found and no saved keymap in settings/"
  if [[ $DRY_RUN -eq 1 ]]; then
    say "would create $KEYMAP from settings/ and map <CAPS> to ISO_Next_Group"
    exit 0
  fi
  mkdir -p -- "$(dirname -- "$KEYMAP")"
  cp -p -- "$SAVED_KEYMAP" "$KEYMAP"
  say "Created $KEYMAP from the saved keymap."
fi

if [[ ! -f $INPUT ]]; then
  [[ -f $SAVED_INPUT ]] || die "$INPUT not found and no saved input.lua in settings/"
  if [[ $DRY_RUN -eq 1 ]]; then
    say "would create $INPUT from settings/"
  else
    mkdir -p -- "$(dirname -- "$INPUT")"
    cp -p -- "$SAVED_INPUT" "$INPUT"
    say "Created $INPUT from the saved input.lua."
  fi
fi

tmp=$(mktemp "${TMPDIR:-/tmp}/omarchy-caps-lock.XXXXXX")
new=$(mktemp "${TMPDIR:-/tmp}/omarchy-caps-lock.XXXXXX")
trap 'rm -f "$tmp" "$new"' EXIT

# Replace the <CAPS> key definition with ISO_Next_Group. The rest of the
# generated keymap stays untouched.
if ! awk '
  BEGIN { found = 0 }
  /^[[:space:]]*key <CAPS>[[:space:]]*\{/ {
    print "\tkey <CAPS>               {    type[Group1]=\"ONE_LEVEL\", [ ISO_Next_Group ] };"
    found = 1
    next
  }
  { print }
  END { if (!found) exit 1 }
' "$KEYMAP" >"$tmp"; then
  die "$KEYMAP has no 'key <CAPS> {' line; regenerate it as described in its header"
fi

if cmp -s -- "$tmp" "$KEYMAP"; then
  say "Caps Lock keymap already set to layout switching."
else
  if [[ $DRY_RUN -eq 1 ]]; then
    say "would map <CAPS> to ISO_Next_Group in $KEYMAP"
  else
    backup_path "$KEYMAP"
    cat "$tmp" >"$KEYMAP"
    say "Mapped <CAPS> to ISO_Next_Group in $KEYMAP."
  fi
fi

needs_input_block() {
  ! grep -qE '^[[:space:]]*kb_file[[:space:]]*=' "$INPUT"
}

if [[ -f $INPUT ]]; then
  if needs_input_block; then
    if [[ $DRY_RUN -eq 1 ]]; then
      say "would add the keymap reference to $INPUT"
    else
      cat >"$new" <<'LUA'

-- >>> omarchy caps lock >>>
-- Restore Caps Lock layout switching after a config refresh.
hl.config({
  input = {
    kb_file = (os.getenv("HOME") or "") .. "/.config/hypr/keymap.xkb",
  },
})
-- <<< omarchy caps lock <<<
LUA
      backup_path "$INPUT"
      {
        cat "$INPUT"
        cat "$new"
      } >"$tmp"
      cat "$tmp" >"$INPUT"
      say "Added the keymap reference to $INPUT."
    fi
  elif ! grep -qE '^[[:space:]]*kb_file[[:space:]]*=.*keymap\.xkb' "$INPUT"; then
    warn "$INPUT sets a different kb_file; leaving it alone"
  else
    say "input.lua already uses keymap.xkb."
  fi
fi
