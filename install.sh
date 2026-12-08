#!/usr/bin/env bash
# Omarchy universal clipboard fix: Super+C / Super+V (and Super+A / Super+X)
# with a non-Latin keyboard layout active (e.g. Russian).
# https://github.com/ferlhd/omarchy-universal-clipboard-fix
set -euo pipefail

BEGIN_MARK='-- >>> omarchy universal clipboard fix >>>'
END_MARK='-- <<< omarchy universal clipboard fix <<<'

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
TARGET="$CONFIG_DIR/hypr/bindings.lua"
BACKUP="$TARGET.bak.$(date +%Y%m%d%H%M%S)"

usage() {
  cat <<'EOF'
Usage: install.sh [--install | --uninstall]

  --install     (default) add the fix to ~/.config/hypr/bindings.lua
  --uninstall   remove the fix, restoring Omarchy's default bindings
  -h, --help    show this help

The script is idempotent: re-running it replaces its own block instead of
adding a second one, and it backs up bindings.lua before touching it.
EOF
}

mode=install
case "${1:-}" in
  '' | install | --install) mode=install ;;
  uninstall | --uninstall) mode=uninstall ;;
  -h | --help | help)
    usage
    exit 0
    ;;
  *)
    echo "Unknown argument: $1" >&2
    usage >&2
    exit 2
    ;;
esac

if [ ! -f "$TARGET" ]; then
  echo "error: $TARGET not found." >&2
  echo "       This fix is for Omarchy 4.x, which configures Hyprland in Lua." >&2
  exit 1
fi

tmp="$(mktemp "${TMPDIR:-/tmp}/omarchy-clipboard-fix.XXXXXX")"
new="$(mktemp "${TMPDIR:-/tmp}/omarchy-clipboard-fix.XXXXXX")"
trap 'rm -f "$tmp" "$new"' EXIT

# awk that drops every line between the two markers, including older copies of
# the block left by an earlier version of this script.
strip_block() {
  awk -v begin="$BEGIN_MARK" -v end="$END_MARK" '
    $0 == begin { skip = 1; next }
    $0 == end   { skip = 0; next }
    !skip
  ' "$1"
}

# Drop trailing blank lines so repeated runs produce a byte-identical file.
normalize() {
  awk '{ lines[NR] = $0 } END { last = NR; while (last > 0 && lines[last] == "") last--; for (i = 1; i <= last; i++) print lines[i] }'
}

write_block() {
  cat <<'LUA'

-- >>> omarchy universal clipboard fix >>>
-- https://github.com/ferlhd/omarchy-universal-clipboard-fix
-- Omarchy's default universal copy/paste binds (default/hypr/bindings/
-- clipboard.lua) send keysym names such as "C" and "V". Hyprland 0.57 resolves
-- a keysym by scanning the keymap for the symbol the *active layout group*
-- produces, so with a non-Latin group selected (e.g. Russian) nothing matches
-- and every press fails with:
--   Runtime error in lua: send_key_state: key not found
-- Sending the physical keycode instead works in every layout group, exactly
-- like the Ctrl+C / Ctrl+V a user of that layout would press.
local function ocf_is_terminal()
  local window = hl.get_active_window()
  if not window then
    return false
  end

  for _, tag in ipairs(window.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then
      return true
    end
  end

  return false
end

local function ocf_send_keycode(mods, keycode)
  return function()
    local key = "code:" .. keycode
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
    hl.timer(function()
      hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
    end, { timeout = 50, type = "oneshot" })
  end
end

-- XKB keycodes on the standard evdev keymap: A 38, X 53, C 54, V 55.
local function ocf_shortcut(keycode)
  return function()
    if ocf_is_terminal() then
      ocf_send_keycode("CTRL SHIFT", keycode)()
    else
      ocf_send_keycode("CTRL", keycode)()
    end
  end
end

o.rebind("SUPER + A", "Select all", ocf_shortcut(38))
o.rebind("SUPER + C", "Universal copy", ocf_shortcut(54))
o.rebind("SUPER + V", "Universal paste", ocf_shortcut(55))
o.rebind("SUPER + X", "Universal cut", ocf_shortcut(53))

-- Scripts paste with `hyprctl dispatch 'o.universal_paste'`; keep that working
-- under a non-Latin layout as well.
o.universal_paste = ocf_shortcut(55)
-- <<< omarchy universal clipboard fix <<<
LUA
}

strip_block "$TARGET" | normalize >"$tmp"

if [ "$mode" = install ]; then
  {
    cat "$tmp"
    write_block
  } >"$new"
else
  cp "$tmp" "$new"
fi

if cmp -s "$new" "$TARGET"; then
  if [ "$mode" = install ]; then
    echo "Already applied: $TARGET is up to date."
  else
    echo "Nothing to remove: $TARGET has no fix block."
  fi
  exit 0
fi

cp -p "$TARGET" "$BACKUP"
cat "$new" >"$TARGET"
echo "Updated $TARGET"
echo "Backup:  $BACKUP"

reload_hyprland() {
  if ! command -v hyprctl >/dev/null 2>&1 || ! hyprctl version >/dev/null 2>&1; then
    echo "Hyprland is not running; the change takes effect at next login."
    return 0
  fi

  hyprctl reload >/dev/null || true
  sleep 0.5

  local errors
  errors="$(hyprctl configerrors 2>/dev/null || true)"
  if [ -n "$errors" ]; then
    echo "warning: Hyprland reported config errors:" >&2
    printf '%s\n' "$errors" >&2
    echo "Restore with: cp '$BACKUP' '$TARGET'" >&2
    return 1
  fi

  echo "Hyprland reloaded, no config errors."
}

reload_hyprland

if [ "$mode" = install ]; then
  cat <<'EOF'

Done. Super+C / Super+V / Super+A / Super+X now work with any layout group.
Try copying in a Russian-layout window and pasting into a terminal and a
browser; the "send_key_state: key not found" notifications should be gone.

If you ever run `omarchy refresh hyprland`, bindings.lua is reset: re-run this
script to apply the fix again.
EOF
fi
