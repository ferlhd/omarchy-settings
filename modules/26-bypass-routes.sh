#!/usr/bin/env bash
# Custom domain routes for bypass-omarchy / omavpn ("Обходы" route overrides).
#
# These are the per-site routing decisions that otherwise have to be re-created
# by hand after a fresh install:
#   * Reddit goes directly: several VPN nodes return 403 "blocked by network
#     security" for it, while the direct path works.
#   * YouTube goes through VPN: direct access does not work without a working
#     zapret2 strategy on this network.
#   * Discord, Telegram Bot API, Superwhisper and Hugging Face go through VPN
#     because their direct path resets, stalls or does not answer.
#
# Runs after 25-bypass.sh (omavpn installed and VPN up) and before
# 30-superwhisper-local.sh (which downloads models through these routes).
set -euo pipefail

REPO_DIR="${REPO_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
source "$REPO_DIR/lib/common.sh"

export PATH="$HOME/.local/bin:$PATH"

if [[ ${1:-} == --dry-run || ${1:-} == -n ]]; then
  DRY_RUN=1
fi

OVERRIDES_FILE="$HOME/.config/omavpn/route_overrides.json"

# domain|path|reason
ROUTES=(
  "discord.com|proxy|аудит: direct не отвечает"
  "api.telegram.org|proxy|аудит: direct не отвечает"
  "models.superwhisper.com|proxy|superwhisper model downloads reset on direct"
  "huggingface.co|proxy|superwhisper Parakeet model downloads reset on direct"
  "api.superwhisper.com|proxy|superwhisper cloud connection reset on direct"
  "superwhisper.com|proxy|superwhisper cloud/download reset on direct"
  "us.aws.cdn.hf.co|proxy|superwhisper Parakeet model CDN stalled on direct"
  "youtube.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "youtu.be|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "ytimg.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "googlevideo.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "ggpht.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "youtube-nocookie.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "youtubekids.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "youtubegaming.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "youtubeeducation.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "youtubemusic.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "ytstatic.com|proxy|YouTube: прямой путь не работает (zapret2 без стратегии), через VPN открывается"
  "reddit.com|direct|Reddit: часть VPN-нод отдаёт 403 network security; напрямую работает"
  "redd.it|direct|Reddit: часть VPN-нод отдаёт 403 network security; напрямую работает"
  "redditstatic.com|direct|Reddit: часть VPN-нод отдаёт 403 network security; напрямую работает"
  "redditmedia.com|direct|Reddit: часть VPN-нод отдаёт 403 network security; напрямую работает"
  "redditinc.com|direct|Reddit: часть VPN-нод отдаёт 403 network security; напрямую работает"
  "reddithelp.com|direct|Reddit: часть VPN-нод отдаёт 403 network security; напрямую работает"
  "redditblog.com|direct|Reddit: часть VPN-нод отдаёт 403 network security; напрямую работает"
  "snooguts.net|direct|Reddit: часть VPN-нод отдаёт 403 network security; напрямую работает"
)

if ! have omavpn; then
  die "omavpn is not installed; run the bypass module first (./install.sh --only bypass)"
fi

current_path() {
  python3 - "$OVERRIDES_FILE" "$1" <<'PY'
import json, sys

path = sys.argv[1]
try:
    data = json.load(open(path, encoding="utf-8"))
except Exception:
    data = {}
entry = data.get(sys.argv[2]) if isinstance(data, dict) else None
print(entry.get("path", "") if isinstance(entry, dict) else "")
PY
}

vpn_running() {
  omavpn --json status 2>/dev/null | python3 -c '
import json, sys
try:
    print("1" if json.load(sys.stdin).get("running") else "0")
except Exception:
    print("0")
' 2>/dev/null | grep -qx 1
}

changed=0
for item in "${ROUTES[@]}"; do
  IFS='|' read -r domain path reason <<<"$item"
  current=$(current_path "$domain")
  if [[ $current == "$path" ]]; then
    continue
  fi
  changed=1
  if ((DRY_RUN)); then
    say "would set route $domain -> $path ($reason)"
    continue
  fi
  if ! out=$(omavpn route set "$domain" "$path" --reason "$reason" --no-restart 2>&1); then
    printf '%s\n' "$out" >&2
    die "could not set omavpn route $domain -> $path"
  fi
  say "route $domain -> $path"
done

if ((changed == 0)); then
  say "omavpn domain routes already configured."
elif ((DRY_RUN)); then
  say "would restart VPN to apply the route changes"
elif vpn_running; then
  if ! out=$(omavpn restart 2>&1); then
    printf '%s\n' "$out" >&2
    die "routes saved, but omavpn restart failed"
  fi
  say "VPN restarted to apply the route changes."
else
  say "VPN is not running; the routes will apply on the next connection."
fi
