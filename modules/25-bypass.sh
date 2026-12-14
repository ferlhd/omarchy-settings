#!/usr/bin/env bash
# Network bypass (bypass-omarchy / omavpn) for a fresh Omarchy install.
#
# Superwhisper model downloads (models.superwhisper.com) and Hugging Face are
# not reliably reachable from Russia without bypass. This module installs
# bypass-omarchy, asks for the omavpn subscription URL once (hidden input or
# OMAVPN_SUB_URL), loads the subscription and brings the VPN/TUN up. It runs
# before 30-superwhisper-local.sh, which can then download its models through
# the bypass SOCKS proxy and the active TUN route.
#
# The subscription URL is a secret: it is never printed and is stored only in
# ~/.config/omavpn/subscription with mode 0600 (never in this repository).
set -euo pipefail

REPO_DIR="${REPO_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
source "$REPO_DIR/lib/common.sh"

export PATH="$HOME/.local/bin:$PATH"

if [[ ${1:-} == --dry-run || ${1:-} == -n ]]; then
  DRY_RUN=1
fi

BYPASS_REPO_URL="${BYPASS_REPO_URL:-https://github.com/ferlhd/VPN-TGWSProxy-Zapret-orchestrate.git}"
BYPASS_REPO_REF="${BYPASS_REPO_REF:-0b089460325f85ac424ee2b2b0179d2b87d1da2d}"
# Optional extra flags for bypass-omarchy/install.sh, e.g. "--no-telegram --no-zapret2".
BYPASS_INSTALL_ARGS="${BYPASS_INSTALL_ARGS:-}"

SUB_FILE="$HOME/.config/omavpn/subscription"
BYPASS_WORK_DIR=""

cleanup_work() {
  if [[ -n ${BYPASS_WORK_DIR:-} && -d $BYPASS_WORK_DIR ]]; then
    rm -rf -- "$BYPASS_WORK_DIR"
  fi
}
trap cleanup_work EXIT

say_section() {
  say ""
  say "== $* =="
}

bypass_is_installed() {
  [[ -x "$HOME/.local/bin/omavpn" ]] &&
    [[ -x "$HOME/.local/bin/omavpnctl" ]] &&
    [[ -x "$HOME/.local/share/omavpn/bin/xray" ]] &&
    [[ -x "$HOME/.local/share/omavpn/bin/sing-box" ]] &&
    systemctl --user cat omavpn-agent.service >/dev/null 2>&1
}

ensure_base_packages() {
  local -a missing=()
  local tool
  for tool in curl git python3 jq tar sha256sum; do
    have "$tool" || missing+=("$tool")
  done
  # Map command names to Arch packages where they differ.
  local -a packages=()
  for tool in "${missing[@]}"; do
    case $tool in
      python3) packages+=(python) ;;
      *) packages+=("$tool") ;;
    esac
  done
  if ((${#packages[@]} == 0)); then
    return 0
  fi

  if ((DRY_RUN)); then
    say "would install required packages: ${packages[*]}"
    return 0
  fi
  if have omarchy-pkg-add; then
    say "Installing required packages: ${packages[*]}"
    omarchy-pkg-add "${packages[@]}" || die "could not install bypass prerequisites: ${packages[*]}"
  else
    die "missing bypass prerequisites: ${packages[*]} (install them and re-run)"
  fi
}

save_subscription_url() {
  local value=$1
  mkdir -p -- "$(dirname -- "$SUB_FILE")"
  ( umask 077; printf '%s\n' "$value" >"$SUB_FILE" )
  chmod 600 -- "$SUB_FILE"
}

ensure_subscription_url() {
  if [[ -s $SUB_FILE ]]; then
    say "omavpn subscription is already configured: $SUB_FILE"
    return 0
  fi

  if [[ -n ${OMAVPN_SUB_URL:-} ]]; then
    if ((DRY_RUN)); then
      say "would save the omavpn subscription URL from OMAVPN_SUB_URL to $SUB_FILE"
    else
      save_subscription_url "$OMAVPN_SUB_URL"
      say "Saved the omavpn subscription URL from OMAVPN_SUB_URL to $SUB_FILE."
    fi
    return 0
  fi

  if ((DRY_RUN)); then
    say "would ask for the omavpn subscription URL via hidden input (or use OMAVPN_SUB_URL)"
    return 0
  fi

  if [[ ! -r /dev/tty || ! -w /dev/tty ]]; then
    die "omavpn subscription URL is missing. Set OMAVPN_SUB_URL or write the URL to $SUB_FILE (chmod 600) and re-run."
  fi

  say "A subscription URL is required for bypass-omarchy (omavpn)."
  say "Input is hidden and saved only to $SUB_FILE (mode 600)."
  url=""
  IFS= read -rs -p "omavpn subscription URL: " url </dev/tty || true
  printf '\n' >/dev/tty
  [[ -n $url ]] || die "empty subscription URL; bypass cannot connect without it"
  save_subscription_url "$url"
  unset url
  say "Saved omavpn subscription URL."
}

install_bypass() {
  local src="$BYPASS_WORK_DIR/src"
  local -a install_args=()
  if [[ -n $BYPASS_INSTALL_ARGS ]]; then
    read -r -a install_args <<<"$BYPASS_INSTALL_ARGS"
  fi

  BYPASS_WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-bypass.XXXXXX")
  src="$BYPASS_WORK_DIR/src"
  mkdir -p -- "$src"

  say "Fetching bypass-omarchy (${BYPASS_REPO_REF:0:12})..."
  git -C "$src" init -q
  git -C "$src" remote add origin "$BYPASS_REPO_URL"
  git -C "$src" fetch -q --depth 1 origin "$BYPASS_REPO_REF" ||
    die "could not fetch bypass-omarchy from $BYPASS_REPO_URL ($BYPASS_REPO_REF)"
  git -C "$src" checkout -q FETCH_HEAD || die "could not check out bypass-omarchy"

  say "Running bypass-omarchy install.sh (may ask for sudo/polkit password once)..."
  if ! (cd "$src" && OMAVPN_NO_PROMPT=1 ./install.sh "${install_args[@]}"); then
    die "bypass-omarchy install.sh failed"
  fi
  rm -rf -- "$BYPASS_WORK_DIR"
  BYPASS_WORK_DIR=""

  [[ -x "$HOME/.local/bin/omavpn" ]] || die "bypass-omarchy installed, but ~/.local/bin/omavpn is missing"
  [[ -x "$HOME/.local/bin/omavpnctl" ]] || die "bypass-omarchy installed, but ~/.local/bin/omavpnctl is missing"
  say "bypass-omarchy installed."
}

ensure_agent() {
  local attempt
  if ! systemctl --user is-active --quiet omavpn-agent.service 2>/dev/null; then
    systemctl --user enable --now omavpn-agent.service >/dev/null 2>&1 || true
  fi
  for ((attempt = 1; attempt <= 30; attempt++)); do
    if omavpnctl status >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  warn "omavpn agent is not answering. Recent service log:"
  journalctl --user -u omavpn-agent -n 20 --no-pager >&2 || true
  die "bypass-omarchy agent did not become ready"
}

bypass_status_line() {
  omavpn --json status 2>/dev/null | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    print("unknown 0 0 0 0 unknown 0")
    raise SystemExit
profiles = d.get("profiles") or []
print(
    "up" if d.get("running") else "down",
    len(profiles),
    1 if d.get("xray_alive") else 0,
    1 if d.get("sbox_alive") else 0,
    1 if d.get("caps_ok") else 0,
    d.get("mode") or "unknown",
    1 if d.get("ok") else 0,
)
' 2>/dev/null || echo "unknown 0 0 0 0 unknown 0"
}

ensure_subscription_loaded() {
  local running profiles xray sbox caps mode ok attempt
  read -r running profiles xray sbox caps mode ok < <(bypass_status_line)
  if [[ ${profiles:-0} -gt 0 ]]; then
    return 0
  fi

  say "Loading the omavpn subscription..."
  local out
  if ! out=$(omavpn update 2>&1); then
    printf '%s\n' "$out" >&2
    die "could not load the omavpn subscription; check the URL, its expiry and network access"
  fi
  read -r running profiles xray sbox caps mode ok < <(bypass_status_line)
  if [[ ${profiles:-0} -le 0 ]]; then
    die "the omavpn subscription was loaded but contains no profiles"
  fi
  say "omavpn subscription loaded (${profiles} profile(s))."
}

ensure_vpn() {
  local attempt running profiles xray sbox caps mode ok
  read -r running profiles xray sbox caps mode ok < <(bypass_status_line)
  if [[ $running == up && $xray == 1 && $sbox == 1 && $caps == 1 && $mode == tun ]]; then
    say "omavpn VPN is already running (mode: tun)."
    return 0
  fi

  say "Starting the omavpn VPN..."
  omavpn on >/dev/null 2>&1 || true

  for ((attempt = 1; attempt <= 45; attempt++)); do
    read -r running profiles xray sbox caps mode ok < <(bypass_status_line)
    if [[ $running == up && $xray == 1 && $sbox == 1 && $mode == tun ]]; then
      if [[ $caps == 1 ]]; then
        say "omavpn VPN is up (mode: tun)."
      else
        warn "omavpn VPN is running without TUN capabilities (caps_ok=false); TUN/routing may not work."
      fi
      return 0
    fi
    sleep 1
  done

  warn "omavpn VPN did not come up in TUN mode (running=${running}, xray=${xray}, sing-box=${sbox}, caps=${caps}, mode=${mode})."
  warn "Inspect: bypass-status; omavpn status; journalctl --user -u omavpn-agent -n 50"
  die "bypass VPN is not ready"
}

enable_autostart() {
  if systemctl --user list-unit-files omavpn-autostart.service >/dev/null 2>&1; then
    systemctl --user enable omavpn-autostart.service >/dev/null 2>&1 || true
  fi
}

report_proxy() {
  local port
  port=$(omavpn --json status 2>/dev/null | python3 -c '
import json, sys
try:
    print(json.load(sys.stdin).get("socks_port") or "")
except Exception:
    pass
' 2>/dev/null || true)
  if [[ -n $port ]]; then
    say "omavpn SOCKS proxy: 127.0.0.1:${port}"
  fi
}

main() {
  ensure_base_packages
  ensure_subscription_url

  local installed=0
  if bypass_is_installed; then
    installed=1
    say "bypass-omarchy is already installed."
  fi

  if ((DRY_RUN)); then
    if ((installed == 0)); then
      say "would fetch bypass-omarchy ${BYPASS_REPO_REF:0:12} from $BYPASS_REPO_URL"
      say "would run bypass-omarchy install.sh ${BYPASS_INSTALL_ARGS:-}"
    fi
    say "would ensure omavpn-agent.service is running, load the subscription, and start VPN/TUN"
    say "would verify VPN is up and expose its SOCKS proxy for the Superwhisper model downloads"
    say ""
    say "Dry run complete; nothing was changed."
    return 0
  fi

  if ((installed == 0)); then
    install_bypass
  fi

  ensure_agent
  ensure_subscription_loaded
  ensure_vpn
  enable_autostart
  report_proxy

  say ""
  say "Bypass setup is ready."
  say "  Subscription: $SUB_FILE (0600)"
  say "  Status:       bypass-status"
}

main "$@"
