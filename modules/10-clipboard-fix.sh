#!/usr/bin/env bash
# Super+C / Super+V (and Super+A / Super+X) with a non-Latin layout active.
#
# Omarchy's default universal copy/paste binds send keysym names such as "C"
# and "V". Hyprland 0.57 resolves a keysym against the currently active layout
# group, so with Russian (or any other non-Latin group) selected nothing
# matches and every press fails with:
#   Runtime error in lua: send_key_state: key not found
#
# Sending the physical keycode instead works in every layout group.
set -euo pipefail

REPO_DIR="${REPO_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
source "$REPO_DIR/lib/common.sh"

if [[ ${1:-} == --dry-run ]]; then
  DRY_RUN=1
fi

TARGET="$HOME/.config/hypr/bindings.lua"
BEGIN_MARK='-- >>> omarchy clipboard fix >>>'
END_MARK='-- <<< omarchy clipboard fix <<<'
OLD_BEGIN_MARK='-- >>> omarchy universal clipboard fix >>>'
OLD_END_MARK='-- <<< omarchy universal clipboard fix <<<'

if [[ ! -f $TARGET ]]; then
  saved="$SETTINGS_DIR/.config/hypr/bindings.lua"
  [[ -f $saved ]] || die "$TARGET not found and no saved copy in settings/"
  if [[ $DRY_RUN -eq 1 ]]; then
    say "would create $TARGET from settings/.config/hypr/bindings.lua and add the clipboard fix"
    exit 0
  fi
  mkdir -p -- "$(dirname -- "$TARGET")"
  cp -p -- "$saved" "$TARGET"
  say "Created $TARGET from the saved bindings."
fi

tmp=$(mktemp "${TMPDIR:-/tmp}/omarchy-clipboard-fix.XXXXXX")
new=$(mktemp "${TMPDIR:-/tmp}/omarchy-clipboard-fix.XXXXXX")
trap 'rm -f "$tmp" "$new"' EXIT

strip_block() {
  awk -v b1="$BEGIN_MARK" -v b2="$OLD_BEGIN_MARK" \
    -v e1="$END_MARK" -v e2="$OLD_END_MARK" '
    $0 == b1 || $0 == b2 { skip = 1; next }
    $0 == e1 || $0 == e2 { skip = 0; next }
    !skip
  ' "$1"
}

normalize() {
  awk '{ line[NR] = $0 } END {
    last = NR
    while (last > 0 && line[last] == "") last--
    for (i = 1; i <= last; i++) print line[i]
  }'
}

write_block() {
  cat <<'LUA'

-- >>> omarchy clipboard fix >>>
-- https://github.com/ferlhd/omarchy-settings
-- Keep Omarchy's universal copy/paste working when a non-Latin keyboard
-- layout is active. Omarchy's defaults send keysym names ("C", "V"), which
-- Hyprland 0.57 only resolves in the active layout group; with Russian
-- selected there is no match. Physical keycodes work in every group.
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
-- <<< omarchy clipboard fix <<<
LUA
}

strip_block "$TARGET" | normalize >"$tmp"
{
  cat "$tmp"
  write_block
} >"$new"

if cmp -s -- "$new" "$TARGET"; then
  say "Clipboard fix already applied."
  exit 0
fi

if [[ $DRY_RUN -eq 1 ]]; then
  say "would update $TARGET with the clipboard fix"
  exit 0
fi

backup_path "$TARGET"
cat "$new" >"$TARGET"
say "Updated $TARGET"

if ! hyprctl version >/dev/null 2>&1; then
  say "Hyprland is not running; the fix takes effect at next login."
fi
