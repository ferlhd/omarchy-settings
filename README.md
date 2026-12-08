# omarchy-universal-clipboard-fix

Fixes Omarchy's **Super+C / Super+V** (and **Super+A / Super+X**) when a non-Latin
keyboard layout — Russian, Ukrainian, Bulgarian, Greek, etc. — is active.

## Symptom

Depending on the focused window you may see one or two notifications per key:

```
Runtime error in lua:
=[C]:-1: send_key_state: key not found
```

…and nothing gets copied or pasted.

## Cause

Omarchy's default universal copy/paste binds
(`/usr/share/omarchy/default/hypr/bindings/clipboard.lua`) send **keysym names**:

```lua
o.bind("SUPER + C", "Universal copy", universal_clipboard_shortcut("CTRL", "C", "CTRL SHIFT", "C"))
o.bind("SUPER + V", "Universal paste", o.universal_paste)
```

Hyprland 0.57 resolves a keysym (`src/keybinds/Resolver.cpp`) by scanning the
keymap for a keycode whose symbol in the **currently active layout group** equals
that keysym. In the Russian group the C and V keys produce `Cyrillic_es` /
`Cyrillic_em`, so no keycode matches `c` / `v` and the dispatch fails with
`key not found`.

Reproduce without touching the keyboard (Russian layout selected):

```console
$ hyprctl dispatch "hl.dsp.send_key_state({mods='CTRL', key='C', state='down'})"
error: =[C]:-1: send_key_state: key not found

$ hyprctl dispatch "hl.dsp.send_key_state({mods='CTRL', key='code:54', state='down'})"
ok
```

## Fix

This script rebinds Super+A/C/V/X to send **physical keycodes** instead of
keysym names. The resolver returns `code:` values untouched, so the fix works in
every layout group. Terminals still get Ctrl+Shift+C/V, everything else Ctrl+C/V,
and `o.universal_paste` keeps working for scripts that call
`hyprctl dispatch 'o.universal_paste'`.

## Install

```console
curl -fsSL https://raw.githubusercontent.com/ferlhd/omarchy-universal-clipboard-fix/main/install.sh | bash
```

or, from a clone:

```console
./install.sh
```

The script appends one marked block to `~/.config/hypr/bindings.lua`, backing up
the file first, reloads Hyprland, and checks `hyprctl configerrors`. It is
idempotent — re-running replaces the block instead of duplicating it.

To apply it on a fresh Omarchy install, add the `curl` line to your post-install
or first-login script.

## Uninstall

```console
curl -fsSL https://raw.githubusercontent.com/ferlhd/omarchy-universal-clipboard-fix/main/install.sh | bash -s -- --uninstall
```

or `./install.sh --uninstall`. This removes the marked block and restores
Omarchy's default bindings (backup kept next to `bindings.lua`).

## Notes

- Tested on Omarchy 4.6.0 / Hyprland 0.57.2.
- Assumes the standard evdev keymap, where A/X/C/V are XKB keycodes 38/53/54/55.
  Remapped keyboards (e.g. Dvorak) would need their own keycodes.
- `omarchy refresh hyprland` resets `bindings.lua` — re-run the script afterwards.
- The real bug is in Hyprland: the resolver should look the keysym up across all
  layout groups and levels instead of only the active state. Once upstream fixes
  it, this block can be removed (or left in place — it stays valid).

## License

MIT
