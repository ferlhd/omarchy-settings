#!/usr/bin/env bash
# Shared helpers for the Omarchy settings repository.

if [[ -n ${OMARCHY_SETTINGS_COMMON_SH:-} ]]; then
  return 0
fi
OMARCHY_SETTINGS_COMMON_SH=1

: "${HOME:?HOME is not set}"

REPO_DIR="${REPO_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
SETTINGS_DIR="${SETTINGS_DIR:-$REPO_DIR/settings}"
STATE_DIR="${STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-settings}"
STAMP="${STAMP:-${OMARCHY_SETTINGS_STAMP:-$(date +%Y%m%d-%H%M%S)-$$}}"
BACKUP_DIR="${BACKUP_DIR:-$STATE_DIR/backups/$STAMP}"

DRY_RUN="${DRY_RUN:-0}"
MODE="${MODE:-copy}"
RUN_MODULES="${RUN_MODULES:-1}"
BACKUP_CREATED="${BACKUP_CREATED:-0}"
SETTINGS_APPLIED="${SETTINGS_APPLIED:-0}"

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }

is_omarchy() {
  [[ -d /usr/share/omarchy ]] || have omarchy
}

home_relative() {
  local path=$1
  [[ $path == "$HOME"/* ]] || return 1
  printf '%s\n' "${path#"$HOME"/}"
}

backup_path() {
  local target=$1 rel dest
  [[ -e $target || -L $target ]] || return 0
  rel=$(home_relative "$target") || {
    warn "refusing to back up a path outside HOME: $target"
    return 1
  }
  dest="$BACKUP_DIR/$rel"
  if [[ $DRY_RUN -eq 1 ]]; then
    say "would back up $target -> $dest"
    return 0
  fi
  mkdir -p -- "$(dirname -- "$dest")"
  cp -a -- "$target" "$dest"
  BACKUP_CREATED=1
  say "Backed up $target -> $dest"
}

prepare_target() {
  local target=$1
  [[ -e $target || -L $target ]] || return 0
  backup_path "$target" || return 1
  [[ $DRY_RUN -eq 1 ]] && return 0
  if [[ -L $target ]]; then
    rm -f -- "$target"
  elif [[ -d $target ]]; then
    rm -rf -- "$target"
  fi
}

copy_setting() {
  local src=$1 target=$2
  if [[ $DRY_RUN -eq 1 ]]; then
    say "would copy ${src#"$REPO_DIR"/} -> $target"
    return 0
  fi
  mkdir -p -- "$(dirname -- "$target")"
  cp -p -- "$src" "$target"
}

link_setting() {
  local src=$1 target=$2
  if [[ $DRY_RUN -eq 1 ]]; then
    say "would link $target -> $src"
    return 0
  fi
  mkdir -p -- "$(dirname -- "$target")"
  ln -sfn -- "$src" "$target"
}

apply_settings() {
  local src rel target effective_mode applied=0
  [[ -d $SETTINGS_DIR ]] || die "settings directory not found: $SETTINGS_DIR"

  while IFS= read -r -d '' src; do
    rel=${src#"$SETTINGS_DIR"/}
    target="$HOME/$rel"
    effective_mode=$MODE

    # The clipboard-fix module composes this file: it takes the saved personal
    # bindings and appends its managed block. Skip it here so a module run does
    # not make the next install look like a change (and, with --link, so the
    # module never writes into the repository through a symlink).
    if ((RUN_MODULES)) && [[ $rel == ".config/hypr/bindings.lua" ]]; then
      continue
    fi

    # These are edited by modules when they repair a config. A symlink would
    # make the module write into the repository, so copy them instead.
    if ((RUN_MODULES)) && [[ $effective_mode == link ]]; then
      case $rel in
        .config/hypr/keymap.xkb | .config/hypr/input.lua) effective_mode=copy ;;
      esac
    fi

    if [[ $effective_mode == link ]]; then
      if [[ -L $target ]] &&
        [[ "$(readlink -f -- "$target" 2>/dev/null || true)" == "$(readlink -f -- "$src" 2>/dev/null || true)" ]]; then
        continue
      fi
      prepare_target "$target"
      link_setting "$src" "$target"
    else
      if [[ -f $target && ! -L $target ]] && cmp -s -- "$src" "$target"; then
        continue
      fi
      prepare_target "$target"
      copy_setting "$src" "$target"
    fi

    applied=$((applied + 1))
  done < <(find "$SETTINGS_DIR" -type f -print0 | sort -z)

  SETTINGS_APPLIED=$applied
}

list_managed() {
  local module
  say "Settings:"
  (
    cd -- "$SETTINGS_DIR" || exit 1
    find . -type f -print | sort | sed 's#^\./##'
  )
  say ""
  say "Modules:"
  shopt -s nullglob
  for module in "$REPO_DIR"/modules/*.sh; do
    say "$(basename -- "$module" .sh)"
  done
  shopt -u nullglob
}

run_modules() {
  local -a wanted=("$@")
  local -a modules=()
  local module name w matched
  shopt -s nullglob
  modules=("$REPO_DIR"/modules/*.sh)
  shopt -u nullglob

  if ((${#modules[@]} == 0)); then
    say "No modules to run."
    return 0
  fi

  for module in "${modules[@]}"; do
    name=$(basename -- "$module" .sh)
    matched=0
    if ((${#wanted[@]})); then
      for w in "${wanted[@]}"; do
        if [[ $name == "$w" || $name == *"$w"* ]]; then
          matched=1
          break
        fi
      done
      ((matched == 1)) || continue
    fi

    [[ -x $module ]] || {
      warn "module is not executable, skipping: $name"
      continue
    }

    if [[ $DRY_RUN -eq 1 ]]; then
      say "would run module: $name"
      if ! "$module" --dry-run; then
        die "module failed: $name"
      fi
    else
      say "module: $name"
      if ! "$module"; then
        die "module failed: $name"
      fi
    fi
  done
}

reload_desktop() {
  local errors
  if [[ $DRY_RUN -eq 1 ]]; then
    say "would reload Hyprland and the Omarchy shell"
    return 0
  fi

  if have hyprctl && hyprctl version >/dev/null 2>&1; then
    if hyprctl reload >/dev/null 2>&1; then
      sleep 0.5
      errors=$(hyprctl configerrors 2>/dev/null || true)
      if [[ -n $errors ]]; then
        warn "Hyprland reported configuration errors:"
        printf '%s\n' "$errors" >&2
        warn "Your previous files are in $BACKUP_DIR"
      else
        say "Hyprland reloaded; no configuration errors."
      fi
    else
      warn "hyprctl reload failed; settings take effect at next login."
    fi
  else
    say "Hyprland is not running; settings take effect at next login."
  fi

  if have omarchy; then
    if ! omarchy restart shell >/dev/null 2>&1; then
      warn "could not restart the Omarchy shell; log out and back in."
    fi
  fi
}
