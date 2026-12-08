# omarchy-settings

My personal [Omarchy](https://omarchy.org/) configuration, kept in one repository
and applied to a fresh install with one command.

This repository used to be `omarchy-universal-clipboard-fix`. The clipboard fix
is still here, now as the module `modules/10-clipboard-fix.sh`.

## Quick start

On a fresh Omarchy install:

```console
curl -fsSL https://raw.githubusercontent.com/ferlhd/omarchy-settings/main/install.sh | bash
```

The script clones the repository to
`~/.local/share/omarchy-settings` and applies it. To inspect first, or to work
from a checkout:

```console
git clone https://github.com/ferlhd/omarchy-settings.git
cd omarchy-settings
./install.sh --dry-run
./install.sh
```

`install.sh` is safe to re-run: files that already match are left alone, and
every other existing file is backed up before it is replaced.

## What gets applied

Everything lives under `settings/` and mirrors `$HOME`:

| Area | Files |
| --- | --- |
| Hyprland | `~/.config/hypr/hyprland.lua`, `bindings.lua`, `input.lua`, `monitors.lua`, `looknfeel.lua`, `autostart.lua`, `keymap.xkb`, `xdph.conf`, `hyprsunset.conf` |
| Omarchy shell | `~/.config/omarchy/shell.json`, `shell.toml`, `extensions/omarchy-menu.jsonc`, `keyboard-layouts`, `caps-lock.conf`, `branding/`, `hooks/theme-set.d/10-owe-sync` |
| Caps Lock | `~/.config/omarchy/caps-lock.conf`, the `<CAPS>` mapping in `keymap.xkb`, and `input.lua` |
| Terminals | foot, Alacritty, Kitty, Ghostty |
| Shell and TUIs | `.bashrc`, Starship, tmux, btop, Neovim |
| Input | the `us,ru` keymap, Fcitx5 configuration |
| Desktop integration | MIME handlers, Chrome/Chromium flags, portals, WirePlumber rules |

The module `10-clipboard-fix.sh` rebinds `Super+A/C/V/X` to physical keycodes, so
universal copy/paste keeps working when Russian (or another non-Latin layout)
is active. It is idempotent and replaces the block left by the old standalone
installer.

The module `20-caps-lock.sh` keeps **Caps Lock as a layout switch**: it maps
`<CAPS>` to `ISO_Next_Group`, so Caps Lock switches between `us` and `ru` from
`~/.config/omarchy/keyboard-layouts` and never acts as Caps Lock — not even with
Shift held. The setting is recorded in `~/.config/omarchy/caps-lock.conf`
(`CAPS_LOCK_MODE=layout`). It also restores the `kb_file` reference in
`input.lua` after `omarchy refresh hyprland` resets that file. If you change the
layout list, regenerate `keymap.xkb` as described in its header; the module then
restores the `<CAPS>` line.

## Saving changes back

Edit the live files in `~/.config` as usual, then copy them back into the
repository:

```console
./capture.sh
git diff
git add -A
git commit -m "Update settings"
git push
```

To start tracking a new file or directory:

```console
./capture.sh --add ~/.config/some-app/config.toml
```

`capture.sh` refreshes every file already tracked in `settings/`. It removes
the clipboard-fix block from `bindings.lua` before saving, because that block is
owned by the module, not by the stored dotfile.

## Options

| Command | What it does |
| --- | --- |
| `./install.sh` | Apply all settings and run modules |
| `./install.sh --dry-run` | Print what would change; write nothing |
| `./install.sh --link` | Symlink settings instead of copying (files that modules edit are copied) |
| `./install.sh --no-modules` | Copy settings only; skip `modules/` |
| `./install.sh --only clipboard-fix` | Run only matching module(s) |
| `./install.sh --list` | List managed files and modules |
| `./install.sh --no-reload` | Do not reload Hyprland or restart the shell |
| `./capture.sh` | Save the current `$HOME` versions back into the repo |

Backups go to
`${XDG_STATE_HOME:-~/.local/state}/omarchy-settings/backups/<timestamp>/`,
mirroring their paths under `$HOME`. To restore one file, copy it back from
there; nothing is deleted.

## Notes

- Tested on Omarchy 4.6.0 / Hyprland 0.57.2.
- `omarchy refresh hyprland` resets `~/.config/hypr/bindings.lua`; run
  `./install.sh` (or the clipboard-fix module) again afterwards.
- Some entries are machine-specific: monitor choices, monitor-panel settings,
  the KEF speaker WirePlumber rule, and `shell.json` widgets. Remove or adjust
  what does not apply to the target machine.
- `shell.json` refers to the optional `io.github.blazeeers.omavpn` and
  `superwhisper.panel` widgets. Install those separately if you want the exact
  bar layout.
- No tokens, keys or app caches are tracked here. Review `capture.sh --add`
  output before committing anything new that might contain secrets.
- The clipboard fix works around a Hyprland 0.57 resolver limitation. It stays
  valid after an upstream fix but can be dropped from `modules/` then.

## License

MIT
