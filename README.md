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

On a fresh install the first run needs network access and takes several minutes:
the bypass module installs bypass-omarchy and asks for the omavpn subscription
URL with hidden input (or reads `OMAVPN_SUB_URL`), then the Superwhisper module
downloads about 3 GB of models and compiles `transcribe-cli` with Vulkan.
Re-runs skip everything that is already present.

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

The module `25-bypass.sh` runs first and installs **bypass-omarchy / omavpn**
(the "Обходы" panel, VPN/TUN, zapret2, Re:filter and Telegram bridge). On a fresh
machine Superwhisper and Hugging Face downloads are not reliably reachable from
Russia without it.

- It fetches bypass-omarchy from
  `ferlhd/VPN-TGWSProxy-Zapret-orchestrate` at the pinned commit
  `0b08946…` (`BYPASS_REPO_URL` / `BYPASS_REPO_REF` override it;
  `BYPASS_INSTALL_ARGS="--no-telegram"` or `"--no-zapret2"` are passed to its
  `install.sh`).
- The omavpn subscription URL is a secret and is **not** stored in this
  repository. If `~/.config/omavpn/subscription` is missing, the module asks
  for it with hidden terminal input and writes it with mode `0600`, or takes
  it from `OMAVPN_SUB_URL`. Without a terminal and without `OMAVPN_SUB_URL`,
  installation stops with instructions.
- The bypass installer may ask for sudo/polkit once (TUN capabilities, hooks,
  polkit rule, optional Telegram). After installation the module waits for
  `omavpn-agent`, loads the subscription if needed, starts the VPN/TUN and
  verifies that it is up. The Superwhisper downloads then go through the bypass
  SOCKS proxy (`127.0.0.1:10808`) and the active TUN route.
- On a machine where bypass-omarchy is already installed, the installer is
  skipped; the module only checks the agent, subscription and VPN.

Run only the bypass part with:

```console
./install.sh --only bypass
```

The module `26-bypass-routes.sh` restores the custom omavpn domain routes
(`~/.config/omavpn/route_overrides.json`) after the bypass module started the
VPN, so the per-site routing does not have to be re-created by hand on a fresh
install. It is idempotent and only restarts the VPN when a route actually
changed:

- **Direct:** `reddit.com`, `redd.it`, `redditstatic.com`, `redditmedia.com`,
  `redditinc.com`, `reddithelp.com`, `redditblog.com`, `snooguts.net` — several
  VPN nodes return 403 `You've been blocked by network security` for Reddit,
  while the direct path works.
- **Via VPN (`proxy`):** the YouTube domain group (`youtube.com`, `youtu.be`,
  `ytimg.com`, `googlevideo.com`, `ggpht.com`, `youtube-nocookie.com`,
  `youtubekids.com`, `youtubegaming.com`, `youtubeeducation.com`,
  `youtubemusic.com`, `ytstatic.com`), `discord.com`, `api.telegram.org`,
  Superwhisper (`superwhisper.com`, `api.superwhisper.com`,
  `models.superwhisper.com`) and Hugging Face (`huggingface.co`,
  `us.aws.cdn.hf.co`).
- `youtubei.googleapis.com` and `youtube.googleapis.com` always go through VPN
  via bypass-omarchy's built-in `ALWAYS_PROXY_DOMAINS`; they do not need
  overrides here.

Run only the route restore with:

```console
./install.sh --only bypass-routes
```

The module `30-superwhisper-local.sh` sets up fully local Russian + English
dictation in Superwhisper:

- **GigaAM Multilingual v2 Q4_K_M** transcribes Russian and mixed speech
  (better Russian endings, `ё` and punctuation than Parakeet), with automatic
  language detection.
- **Parakeet Ultra Q4_K_M** re-transcribes English-dominant phrases so English
  words stay in Latin script instead of Cyrillic transliterations ("Окей",
  "Вэйт").
- **S1 Mini** in Superwhisper's Offline mode handles cleanup, punctuation and
  tone (`casual` … `formal`).
- `transcribe-cli` is built from a pinned `handy-computer/transcribe.cpp`
  commit with Vulkan; if `cmake`, `gcc` or `shaderc` are missing,
  `omarchy-pkg-add` installs them. Vulkan-Headers and SPIRV-Headers are fetched
  into a temporary build directory and do not touch the system.
- The ASR worker wrapper lives in `modules/assets/superwhisper-asr-gigaam.py`
  and is installed to `~/.local/bin/superwhisper-asr-gigaam`; the systemd
  drop-in is `~/.config/systemd/user/superwhisper.service.d/10-superwhisper-local.conf`.

The module downloads ~950 MB of extra GGUF models to
`~/.local/share/superwhisper/models/`, prepares Superwhisper's stock Offline
models, selects **Offline** mode, sets `language=en` (intentional: GigaAM
detects the spoken language itself, while `en` keeps S1 Mini enabled for
Russian), `tone=semi-formal` and `autoPasteEnabled=true`, then restarts the
service and checks that both ASR and cleanup workers are ready. It is
idempotent. Run only this part with:

```console
./install.sh --only superwhisper-local
```

The Superwhisper UI and history still label the engine as "Cohere Transcribe +
S1 Mini"; the label is cosmetic because the ASR worker is overridden. If
Superwhisper is not installed, the module installs it through
`omarchy-install-dictation-superwhisper --background`.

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
