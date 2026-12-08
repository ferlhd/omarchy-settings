#!/usr/bin/env bash
# One-shot installer for the Omarchy settings repository.
#
# Run from a checkout:
#   ./install.sh
#
# Or let it fetch the repository first:
#   curl -fsSL https://raw.githubusercontent.com/ferlhd/omarchy-settings/main/install.sh | bash
set -euo pipefail

REPO_URL_DEFAULT="https://github.com/ferlhd/omarchy-settings.git"
DATA_DIR_DEFAULT="${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-settings"

fail() { printf 'error: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*"; }

[[ ${EUID:-$(id -u)} -ne 0 ]] || fail "run this as your user, not with sudo or as root"
[[ -n ${HOME:-} && -d ${HOME:-} ]] || fail "HOME is not a directory"

self="${BASH_SOURCE[0]:-}"
script_dir=""
if [[ -n $self && -f $self ]]; then
  script_dir=$(cd -- "$(dirname -- "$self")" && pwd)
fi

if [[ -n $script_dir && -f "$script_dir/lib/common.sh" && -d "$script_dir/settings" ]]; then
  REPO_DIR=$script_dir
else
  command -v git >/dev/null 2>&1 || fail "git is required to fetch the settings repository"
  data_dir="${OMARCHY_SETTINGS_DIR:-$DATA_DIR_DEFAULT}"
  repo_url="${OMARCHY_SETTINGS_REPO_URL:-$REPO_URL_DEFAULT}"

  if [[ -d $data_dir/.git ]]; then
    info "Updating $data_dir"
    if ! git -C "$data_dir" pull --ff-only --quiet; then
      info "warning: could not update $data_dir; using the existing checkout" >&2
    fi
  elif [[ -e $data_dir ]]; then
    fail "$data_dir exists but is not a git checkout"
  else
    info "Cloning $repo_url"
    mkdir -p -- "$(dirname -- "$data_dir")"
    git clone --depth 1 -- "$repo_url" "$data_dir" || fail "could not clone $repo_url"
  fi

  REPO_DIR=$data_dir
  export REPO_DIR
  exec bash "$data_dir/install.sh" "$@"
fi

export REPO_DIR
source "$REPO_DIR/lib/common.sh"

usage() {
  cat <<'EOF'
Usage: install.sh [options]

Applies the settings in settings/ to $HOME and then runs the modules.

Options:
  -n, --dry-run       Show what would change; change nothing.
      --link          Symlink settings into place instead of copying them.
      --no-modules    Do not run modules.
      --no-reload     Do not reload Hyprland or restart the Omarchy shell.
      --only NAME     Run only matching module(s); may be repeated.
      --list          List managed settings and modules.
      --force         Apply even if Omarchy is not detected.
  -h, --help          Show this help.

Existing files are backed up under:
  ${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-settings/backups/<timestamp>/

When this script is piped from curl, it first clones the repository into:
  ${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-settings
EOF
}

DRY_RUN=0
MODE=copy
RUN_MODULES=1
RELOAD=1
FORCE=0
LIST=0
ONLY=()

while (($#)); do
  case $1 in
    -n | --dry-run) DRY_RUN=1 ;;
    --link) MODE=link ;;
    --no-modules) RUN_MODULES=0 ;;
    --no-reload) RELOAD=0 ;;
    --only)
      shift
      (($#)) || fail "--only requires a module name"
      ONLY+=("$1")
      ;;
    --force) FORCE=1 ;;
    --list) LIST=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      fail "unknown option: $1 (try --help)"
      ;;
  esac
  shift
done

export DRY_RUN MODE RUN_MODULES

if ((LIST)); then
  list_managed
  exit 0
fi

if ! is_omarchy && ((FORCE == 0)); then
  fail "Omarchy was not found (no /usr/share/omarchy). Use --force to apply anyway."
fi

[[ -d $SETTINGS_DIR ]] || fail "settings directory not found: $SETTINGS_DIR"

if ((DRY_RUN)); then
  say "Omarchy settings from $REPO_DIR (dry run, mode: $MODE)"
else
  say "Omarchy settings from $REPO_DIR (mode: $MODE)"
fi

apply_settings
say "Setting files handled: $SETTINGS_APPLIED"

if ((RUN_MODULES)); then
  run_modules "${ONLY[@]}"
fi

if ((RELOAD)); then
  reload_desktop
fi

if [[ $BACKUP_CREATED -eq 1 ]]; then
  say "Backups: $BACKUP_DIR"
fi

say "Done."
