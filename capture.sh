#!/usr/bin/env bash
# Save the current versions of managed files from $HOME back into settings/.
#
# Typical use:
#   ./capture.sh
#   ./capture.sh --add ~/.config/some-app/config.toml
#   git diff
set -euo pipefail

self="${BASH_SOURCE[0]:-}"
[[ -n $self && -f $self ]] || {
  printf 'error: run capture.sh from a checkout of the repository\n' >&2
  exit 1
}

REPO_DIR="$(cd -- "$(dirname -- "$self")" && pwd)"
export REPO_DIR
source "$REPO_DIR/lib/common.sh"

usage() {
  cat <<'EOF'
Usage: capture.sh [options]

Saves the current $HOME versions of the files already in settings/ back into
the repository. Run it after changing your live configuration, then review and
commit the result.

Options:
  --add PATH     Start managing PATH (a file or directory under $HOME) and
                 capture it. Can be repeated.
  -n, --dry-run  Show what would be saved; write nothing.
  -h, --help     Show this help.
EOF
}

DRY_RUN=0
ADD=()

while (($#)); do
  case $1 in
    --add)
      shift
      (($#)) || die "--add requires a path"
      ADD+=("$1")
      ;;
    -n | --dry-run) DRY_RUN=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      die "unknown option: $1 (try --help)"
      ;;
  esac
  shift
done

export DRY_RUN

strip_clipboard_block() {
  local file=$1
  awk '
    /^-- >>> omarchy .*clipboard fix >>>$/ { skip = 1; next }
    /^-- <<< omarchy .*clipboard fix <<<$/ { skip = 0; next }
    !skip { print }
  ' "$file" | awk '
    { line[NR] = $0 }
    END {
      last = NR
      while (last > 0 && line[last] == "") last--
      for (i = 1; i <= last; i++) print line[i]
    }
  '
}

copy_to_repo() {
  local src=$1 dest=$2 rel
  rel=${dest#"$SETTINGS_DIR"/}

  if [[ -e $dest && $src -ef $dest ]]; then
    say "already the same file, skipping: settings/$rel"
    return 0
  fi

  if [[ $DRY_RUN -eq 1 ]]; then
    say "would save $src -> settings/$rel"
    return 0
  fi

  mkdir -p -- "$(dirname -- "$dest")"

  if [[ $dest == "$SETTINGS_DIR/.config/hypr/bindings.lua" ]]; then
    local tmp
    tmp=$(mktemp "$(dirname -- "$dest")/.capture.XXXXXX")
    strip_clipboard_block "$src" >"$tmp"
    mv -- "$tmp" "$dest"
  elif [[ $dest == "$SETTINGS_DIR/.config/hypr/input.lua" ]]; then
    local stripped tmp
    stripped=$(mktemp "$(dirname -- "$dest")/.capture.XXXXXX")
    tmp=$(mktemp "$(dirname -- "$dest")/.capture.XXXXXX")

    # Keep the keymap path portable instead of baking in this user's $HOME,
    # and drop the module's repair block when the saved file still has the
    # normal kb_file setting.
    awk '
      /^-- >>> omarchy caps lock >>>$/ { skip = 1; next }
      /^-- <<< omarchy caps lock <<<$/ { skip = 0; next }
      skip { next }
      /^[[:space:]]*kb_file[[:space:]]*=[[:space:]]*"[^"]*\/\.config\/hypr\/keymap\.xkb"/ {
        sub(/"[^"]*\/\.config\/hypr\/keymap\.xkb"/, "(os.getenv(\"HOME\") or \"\") .. \"/.config/hypr/keymap.xkb\"")
      }
      { print }
    ' "$src" | awk '
      { line[NR] = $0 }
      END {
        last = NR
        while (last > 0 && line[last] == "") last--
        for (i = 1; i <= last; i++) print line[i]
      }
    ' >"$stripped"

    if grep -qE '^[[:space:]]*kb_file[[:space:]]*=' "$stripped"; then
      mv -- "$stripped" "$dest"
      rm -f -- "$tmp"
    else
      # The repair block is the only place that restores kb_file; keep it.
      awk '
        /^[[:space:]]*kb_file[[:space:]]*=[[:space:]]*"[^"]*\/\.config\/hypr\/keymap\.xkb"/ {
          sub(/"[^"]*\/\.config\/hypr\/keymap\.xkb"/, "(os.getenv(\"HOME\") or \"\") .. \"/.config/hypr/keymap.xkb\"")
        }
        { print }
      ' "$src" | awk '
        { line[NR] = $0 }
        END {
          last = NR
          while (last > 0 && line[last] == "") last--
          for (i = 1; i <= last; i++) print line[i]
        }
      ' >"$tmp"
      mv -- "$tmp" "$dest"
      rm -f -- "$stripped"
    fi
  else
    cp -Lp -- "$src" "$dest"
  fi
}

add_path() {
  local input=$1 abs rel src srel
  case $input in
    "~") input=$HOME ;;
    "~/"*) input="$HOME/${input#\~/}" ;;
    /*) ;;
    *) input="$HOME/$input" ;;
  esac
  abs=$(realpath -m -- "$input")
  [[ $abs == "$HOME"/* ]] || die "not inside HOME: $input"
  rel=${abs#"$HOME"/}

  if [[ -d $abs ]]; then
    while IFS= read -r -d '' src; do
      srel=${src#"$HOME"/}
      copy_to_repo "$src" "$SETTINGS_DIR/$srel"
    done < <(find "$abs" -type f ! -name '*.bak.*' ! -name '*.log' -print0)
  elif [[ -f $abs || -L $abs ]]; then
    copy_to_repo "$abs" "$SETTINGS_DIR/$rel"
  else
    die "no such file or directory: $input"
  fi
}

capture_all() {
  local dest rel src
  [[ -d $SETTINGS_DIR ]] || die "settings directory not found: $SETTINGS_DIR"

  while IFS= read -r -d '' dest; do
    rel=${dest#"$SETTINGS_DIR"/}
    src="$HOME/$rel"
    if [[ -f $src || -L $src ]]; then
      copy_to_repo "$src" "$dest"
    else
      warn "missing in HOME, kept in the repository: $rel"
    fi
  done < <(find "$SETTINGS_DIR" -type f -print0 | sort -z)
}

for path in "${ADD[@]}"; do
  add_path "$path"
done

capture_all

say "Captured current settings into $SETTINGS_DIR"
if [[ -d $REPO_DIR/.git ]] && [[ $DRY_RUN -eq 0 ]]; then
  say ""
  git -C "$REPO_DIR" status --short || true
fi
