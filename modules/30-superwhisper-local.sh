#!/usr/bin/env bash
# Local Russian + English dictation for Superwhisper.
#
# Installs and enables a local ASR override:
#   GigaAM Multilingual v2 Q4_K_M  -> Russian / mixed speech (endings, "ё", punctuation)
#   Parakeet Ultra Q4_K_M          -> English-dominant phrases (keeps Latin script)
#   S1 Mini (Superwhisper Offline) -> cleanup, punctuation and tone
#
# The module is idempotent. It downloads the two GGUF models, builds
# transcribe-cli (Vulkan) from a pinned transcribe.cpp commit, installs the
# asr-worker wrapper and systemd drop-in, prepares Superwhisper's stock Offline
# models, selects the Offline mode and restarts the service.
set -euo pipefail

REPO_DIR="${REPO_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
source "$REPO_DIR/lib/common.sh"

export PATH="$HOME/.local/bin:$PATH"

if [[ ${1:-} == --dry-run || ${1:-} == -n ]]; then
  DRY_RUN=1
fi

BIN_DIR="$HOME/.local/bin"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
MODELS_DIR="$DATA_HOME/superwhisper/models"
DROPIN_DIR="$CONFIG_HOME/systemd/user/superwhisper.service.d"
DROPIN="$DROPIN_DIR/10-superwhisper-local.conf"
LEGACY_DROPIN="$DROPIN_DIR/10-asr-ultra.conf"

WRAPPER_SRC="$REPO_DIR/modules/assets/superwhisper-asr-gigaam.py"
WRAPPER_BIN="$BIN_DIR/superwhisper-asr-gigaam"
CLI_BIN="$BIN_DIR/superwhisper-transcribe-cli"

# Pinned sources. transcribe.cpp and SPIRV-Headers are pinned to the revisions
# this module was validated against; Vulkan-Headers is a release tag.
TRANSCRIBE_REPO="https://github.com/handy-computer/transcribe.cpp.git"
TRANSCRIBE_COMMIT="fcdf11ce393741db1bf7a84c9d3b6d74c6684866"
VULKAN_HEADERS_TAG="v1.4.321"
VULKAN_HEADERS_URL="https://github.com/KhronosGroup/Vulkan-Headers/archive/refs/tags/${VULKAN_HEADERS_TAG}.tar.gz"
SPIRV_COMMIT="7944ae8122329d77f6618b5984bd95335828eb1a"
SPIRV_URL="https://github.com/KhronosGroup/SPIRV-Headers/archive/${SPIRV_COMMIT}.tar.gz"

GIGAAM_FILE="gigaam-multilingual-v2-e2e-rnnt-Q4_K_M.gguf"
GIGAAM_URL="https://huggingface.co/handy-computer/gigaam-multilingual-v2-e2e-rnnt-gguf/resolve/main/${GIGAAM_FILE}"
GIGAAM_SHA="787de12c943d14c947376447260da75272e92a1ff3eb981203b3985fb82379b6"
GIGAAM_SIZE="444 MB"

PARAKEET_FILE="parakeet-ultra-Q4_K_M.gguf"
PARAKEET_URL="https://huggingface.co/handy-computer/parakeet-ultra-gguf/resolve/main/${PARAKEET_FILE}"
PARAKEET_SHA="c69b7a5f9071a7afd8a1818ef7ae542c386c4b01ed0cac380c19a99947646bf9"
PARAKEET_SIZE="464 MB"

WORK_DIR=""
CURL_PROXY_ARGS=()

cleanup_work() {
  if [[ -n ${WORK_DIR:-} && -d $WORK_DIR ]]; then
    rm -rf -- "$WORK_DIR"
  fi
}
trap cleanup_work EXIT

say_section() {
  say ""
  say "== $* =="
}

sha256_of() {
  sha256sum -- "$1" | awk '{print $1}'
}

file_matches_sha() {
  local path=$1 expected=$2
  [[ -f $path ]] || return 1
  [[ "$(sha256_of "$path")" == "$expected" ]]
}

ensure_superwhisper() {
  if have superwhisper; then
    return 0
  fi

  if ((DRY_RUN)); then
    say "would install Superwhisper via: omarchy-install-dictation-superwhisper --background"
    say "would then download models, build transcribe-cli, install the wrapper and restart the service"
    exit 0
  fi

  have omarchy-install-dictation-superwhisper ||
    die "Superwhisper is not installed. Run: omarchy install dictation superwhisper"

  say "Superwhisper is not installed; installing it with Omarchy..."
  omarchy-install-dictation-superwhisper --background ||
    die "could not install Superwhisper; run 'omarchy install dictation superwhisper' manually and re-run"

  have superwhisper || die "Superwhisper was installed but the 'superwhisper' command is still unavailable"
}

detect_bypass_proxy() {
  local port
  have omavpn || return 0
  port=$(omavpn --json status 2>/dev/null | python3 -c '
import json, sys
try:
    print(json.load(sys.stdin).get("socks_port") or "")
except Exception:
    pass
' 2>/dev/null || true)
  if [[ -n $port ]] && have ss && ss -ltn 2>/dev/null | grep -qE "127\\.0\\.0\\.1:${port}[[:space:]]"; then
    CURL_PROXY_ARGS=(--proxy "socks5h://127.0.0.1:${port}")
    say "Model downloads will use the bypass SOCKS proxy at 127.0.0.1:${port}."
  fi
}

download_model() {
  local dest=$1 url=$2 expected_sha=$3 label=$4 size=$5
  local part="${dest}.part" attempt

  if file_matches_sha "$dest" "$expected_sha"; then
    say "$label already present and verified: $dest"
    return 0
  fi

  if ((DRY_RUN)); then
    if [[ -f $dest ]]; then
      say "would re-download $label (checksum mismatch): $dest"
    else
      say "would download $label (~$size): $dest"
    fi
    return 0
  fi

  mkdir -p -- "$(dirname -- "$dest")"
  if [[ -f $dest ]]; then
    rm -f -- "$dest"
  fi

  say "Downloading $label (~$size) from Hugging Face..."
  for attempt in 1 2; do
    if ! curl "${CURL_PROXY_ARGS[@]}" -fL --retry 5 --retry-delay 2 --connect-timeout 30 -C - -o "$part" "$url"; then
      warn "download failed for $label (attempt $attempt)"
      continue
    fi
    if file_matches_sha "$part" "$expected_sha"; then
      mv -f -- "$part" "$dest"
      chmod 600 -- "$dest"
      say "Downloaded and verified $label: $dest"
      return 0
    fi
    warn "checksum mismatch for $label (attempt $attempt); retrying from scratch"
    rm -f -- "$part"
  done

  rm -f -- "$part"
  die "could not download a verified copy of $label from $url"
}

build_transcribe_cli() {
  if [[ -x $CLI_BIN ]] && "$CLI_BIN" --help >/dev/null 2>&1; then
    say "transcribe-cli already installed: $CLI_BIN"
    return 0
  fi

  if ((DRY_RUN)); then
    say "would build transcribe.cpp CLI (Vulkan, ${TRANSCRIBE_COMMIT:0:12}) and install it to $CLI_BIN"
    return 0
  fi

  local -a missing=()
  have cmake || missing+=(cmake)
  if ! have g++ && ! have c++; then
    missing+=(gcc)
  fi
  have glslc || missing+=(shaderc)
  if ! find /usr/lib /usr/lib64 -maxdepth 2 -name 'libvulkan.so' -print -quit 2>/dev/null | grep -q .; then
    missing+=(vulkan-icd-loader)
  fi
  if ((${#missing[@]} > 0)); then
    if have omarchy-pkg-add; then
      say "Installing build dependencies: ${missing[*]}"
      omarchy-pkg-add "${missing[@]}" || die "could not install build dependencies: ${missing[*]}"
    else
      die "missing build dependencies: ${missing[*]} (install them and re-run)"
    fi
  fi

  local tool
  for tool in curl git tar cmake sha256sum; do
    have "$tool" || die "required command not found: $tool"
  done

  WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-superwhisper-local.XXXXXX")
  local vulkan_dir="$WORK_DIR/vulkan-headers"
  local spirv_dir="$WORK_DIR/spirv-src"
  local spirv_build="$WORK_DIR/spirv-build"
  local spirv_prefix="$WORK_DIR/spirv-prefix"
  local src_dir="$WORK_DIR/transcribe-src"
  local build_dir="$WORK_DIR/transcribe-build"
  local jobs
  jobs=$(nproc 2>/dev/null || echo 4)
  ((jobs > 8)) && jobs=8

  say "Building transcribe-cli (Vulkan) from transcribe.cpp ${TRANSCRIBE_COMMIT:0:12}; this takes a few minutes..."
  mkdir -p -- "$vulkan_dir" "$spirv_dir" "$src_dir"

  say "Fetching Vulkan-Headers ${VULKAN_HEADERS_TAG} and SPIRV-Headers ${SPIRV_COMMIT:0:12}..."
  curl -fsSL --retry 3 --connect-timeout 30 "$VULKAN_HEADERS_URL" |
    tar -xz -C "$vulkan_dir" --strip-components=1 ||
    die "could not download Vulkan-Headers"
  curl -fsSL --retry 3 --connect-timeout 30 "$SPIRV_URL" |
    tar -xz -C "$spirv_dir" --strip-components=1 ||
    die "could not download SPIRV-Headers"

  cmake -S "$spirv_dir" -B "$spirv_build" \
    -DCMAKE_INSTALL_PREFIX="$spirv_prefix" \
    -DSPIRV_HEADERS_SKIP_EXAMPLES=ON >"$WORK_DIR/spirv-cmake.log" 2>&1 ||
    { tail -n 30 "$WORK_DIR/spirv-cmake.log" >&2; die "SPIRV-Headers configure failed"; }
  cmake --install "$spirv_build" >"$WORK_DIR/spirv-install.log" 2>&1 ||
    { tail -n 30 "$WORK_DIR/spirv-install.log" >&2; die "SPIRV-Headers install failed"; }

  say "Fetching transcribe.cpp ${TRANSCRIBE_COMMIT:0:12}..."
  git -C "$src_dir" init -q
  git -C "$src_dir" remote add origin "$TRANSCRIBE_REPO"
  git -C "$src_dir" sparse-checkout set --cone ggml src include cmake examples tools
  git -C "$src_dir" fetch -q --depth 1 --filter=blob:none origin "$TRANSCRIBE_COMMIT" ||
    die "could not fetch transcribe.cpp"
  git -C "$src_dir" checkout -q FETCH_HEAD || die "could not check out transcribe.cpp"

  say "Configuring and compiling transcribe-cli (-j ${jobs})..."
  if ! cmake -S "$src_dir" -B "$build_dir" \
    -DCMAKE_BUILD_TYPE=Release \
    -DTRANSCRIBE_VULKAN=ON \
    -DTRANSCRIBE_BUILD_TESTS=OFF \
    -DTRANSCRIBE_BUILD_TOOLS=OFF \
    -DVulkan_INCLUDE_DIR="$vulkan_dir/include" \
    -DCMAKE_PREFIX_PATH="$spirv_prefix" >"$WORK_DIR/cmake.log" 2>&1; then
    tail -n 40 "$WORK_DIR/cmake.log" >&2
    die "transcribe.cpp CMake configure failed"
  fi
  if ! cmake --build "$build_dir" --target transcribe-cli -j "$jobs" >"$WORK_DIR/build.log" 2>&1; then
    tail -n 50 "$WORK_DIR/build.log" >&2
    die "transcribe.cpp build failed"
  fi

  [[ -x "$build_dir/bin/transcribe-cli" ]] || die "transcribe.cpp build produced no transcribe-cli binary"
  mkdir -p -- "$BIN_DIR"
  install -m 755 -- "$build_dir/bin/transcribe-cli" "$CLI_BIN"
  "$CLI_BIN" --help >/dev/null 2>&1 || die "installed transcribe-cli does not start"
  rm -rf -- "$WORK_DIR"
  WORK_DIR=""
  say "Installed $CLI_BIN"
}

install_wrapper() {
  [[ -f $WRAPPER_SRC ]] || die "missing wrapper asset: $WRAPPER_SRC"

  if [[ -f $WRAPPER_BIN ]] && cmp -s -- "$WRAPPER_SRC" "$WRAPPER_BIN"; then
    if ((DRY_RUN == 0)); then
      chmod 755 -- "$WRAPPER_BIN"
    fi
    say "ASR wrapper already installed: $WRAPPER_BIN"
    return 0
  fi

  if ((DRY_RUN)); then
    say "would install ASR wrapper: $WRAPPER_BIN"
    return 0
  fi

  mkdir -p -- "$BIN_DIR"
  if [[ -e $WRAPPER_BIN || -L $WRAPPER_BIN ]]; then
    prepare_target "$WRAPPER_BIN" || die "could not back up $WRAPPER_BIN"
  fi
  install -m 755 -- "$WRAPPER_SRC" "$WRAPPER_BIN"
  say "Installed ASR wrapper: $WRAPPER_BIN"
}

install_dropin() {
  local desired tmp legacy_content
  desired=$'[Service]\nEnvironment=SW_ASR_WORKER=%h/.local/bin/superwhisper-asr-gigaam\n'
  tmp=$(mktemp "${TMPDIR:-/tmp}/omarchy-superwhisper-dropin.XXXXXX")
  printf '%s' "$desired" >"$tmp"

  if [[ -f $DROPIN ]] && cmp -s -- "$tmp" "$DROPIN"; then
    rm -f -- "$tmp"
    say "systemd drop-in already installed: $DROPIN"
  elif ((DRY_RUN)); then
    rm -f -- "$tmp"
    say "would install systemd drop-in: $DROPIN"
  else
    mkdir -p -- "$DROPIN_DIR"
    if [[ -e $DROPIN || -L $DROPIN ]]; then
      prepare_target "$DROPIN" || die "could not back up $DROPIN"
    fi
    install -m 644 -- "$tmp" "$DROPIN"
    rm -f -- "$tmp"
    say "Installed systemd drop-in: $DROPIN"
  fi

  # Older manual setup used 10-asr-ultra.conf for the same worker. Remove only
  # files that point at our wrapper; leave unrelated user drop-ins alone.
  if [[ -e $LEGACY_DROPIN || -L $LEGACY_DROPIN ]]; then
    legacy_content=$(cat -- "$LEGACY_DROPIN" 2>/dev/null || true)
    if grep -q 'SW_ASR_WORKER=%h/.local/bin/superwhisper-asr-' <<<"$legacy_content"; then
      if ((DRY_RUN)); then
        say "would remove old drop-in: $LEGACY_DROPIN"
      else
        backup_path "$LEGACY_DROPIN" || die "could not back up $LEGACY_DROPIN"
        rm -f -- "$LEGACY_DROPIN"
        say "Removed old drop-in: $LEGACY_DROPIN"
      fi
    else
      warn "leaving $LEGACY_DROPIN in place because it does not look like the Superwhisper local override"
    fi
  fi
}

model_state() {
  superwhisper models show 2>/dev/null | python3 -c '
import json, sys
mid = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    print("unknown")
    raise SystemExit
for model in data.get("models", []):
    if model.get("id") == mid:
        print((model.get("download") or {}).get("state") or "missing")
        break
else:
    print("missing")
' "$1"
}

ensure_offline_model() {
  local id=$1 label=$2 state bad=0 attempt out
  state=$(model_state "$id" || echo unknown)
  if [[ $state == installed ]]; then
    say "Superwhisper model already installed: $label"
    return 0
  fi

  if ((DRY_RUN)); then
    say "would download Superwhisper model: $label ($id)"
    return 0
  fi

  say "Downloading Superwhisper model: $label ($id)..."
  out=$(superwhisper models download "$id" 2>&1) || true

  for ((attempt = 1; attempt <= 1800; attempt++)); do
    state=$(model_state "$id" || echo unknown)
    case $state in
      installed)
        say "Installed Superwhisper model: $label"
        return 0
        ;;
      downloading | verifying | queued)
        bad=0
        ;;
      *)
        bad=$((bad + 1))
        if ((bad == 5)) && [[ -n ${out:-} ]]; then
          warn "superwhisper models download $id: $out"
          out=""
        fi
        if ((bad >= 20)); then
          die "download did not start for Superwhisper model $id (state: $state)"
        fi
        ;;
    esac
    sleep 2
  done

  die "timed out waiting for Superwhisper model: $label ($id)"
}

wait_for_idle() {
  local timeout=${1:-120} attempt status_json phase
  for ((attempt = 1; attempt <= timeout; attempt++)); do
    status_json=$(superwhisper status 2>/dev/null || true)
    phase=$(printf '%s' "$status_json" | python3 -c '
import json, sys
try:
    print(json.load(sys.stdin).get("phase") or "unknown")
except Exception:
    print("unknown")
' 2>/dev/null || echo unknown)
    case $phase in
      idle | cancelled | failed | unloaded)
        return 0
        ;;
    esac
    if ((attempt == 1)); then
      say "Superwhisper is busy (phase: ${phase}); waiting for the current dictation to finish..."
    fi
    sleep 1
  done
  warn "Superwhisper is still busy (phase: ${phase:-unknown}) after ${timeout}s"
  return 1
}

wait_for_superwhisper() {
  local attempt status_json ready phase cleanup asr_backend selfcheck
  for ((attempt = 1; attempt <= 60; attempt++)); do
    if status_json=$(superwhisper status 2>/dev/null); then
      read -r ready phase cleanup asr_backend selfcheck < <(
        printf '%s' "$status_json" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    print("False unknown False None n/a")
    raise SystemExit
w = d.get("workers") or {}
ready = bool(d.get("ready")) and str(d.get("phase")) in ("idle", "cancelled")
cleanup = bool(w.get("cleanup"))
asr = (w.get("asr") or {}).get("backend") or "None"
sc = d.get("gpu_self_check") or {}
print(ready, d.get("phase"), cleanup, asr, "ok" if sc.get("asr") == "ok" else "n/a")
'
      )
      if [[ $ready == True && $cleanup == True && $asr_backend == Vulkan0 && $selfcheck == ok ]]; then
        say "Superwhisper is ready (ASR backend: Vulkan0; GPU self-check: ok)."
        return 0
      fi
    fi
    sleep 1
  done

  warn "Superwhisper did not become ready on Vulkan within 60 seconds (last state: phase=${phase:-unknown}, ASR=${asr_backend:-unknown}, GPU self-check=${selfcheck:-unknown})."
  warn "Check: superwhisper status; journalctl --user -u superwhisper -n 50"
  return 1
}

main() {
  ensure_superwhisper

  superwhisper status >/dev/null 2>&1 ||
    die "cannot talk to the Superwhisper service; start it with: systemctl --user start superwhisper"

  say_section "Speech recognition models"
  if ((DRY_RUN == 0)); then
    detect_bypass_proxy
  fi
  download_model "$MODELS_DIR/$GIGAAM_FILE" "$GIGAAM_URL" "$GIGAAM_SHA" "GigaAM Multilingual v2 Q4_K_M" "$GIGAAM_SIZE"
  download_model "$MODELS_DIR/$PARAKEET_FILE" "$PARAKEET_URL" "$PARAKEET_SHA" "Parakeet Ultra Q4_K_M" "$PARAKEET_SIZE"

  say_section "Superwhisper Offline models (S1 Mini cleanup and support files)"
  ensure_offline_model "cleanup" "S1 Mini"
  ensure_offline_model "cohere-transcription" "Cohere Transcribe (Offline mode selection)"
  ensure_offline_model "vocabulary" "Acoustic vocabulary"
  ensure_offline_model "voice-detection" "Voice detection (Silero VAD)"

  say_section "transcribe-cli (Vulkan)"
  build_transcribe_cli

  say_section "ASR worker override"
  install_wrapper
  install_dropin

  if ((DRY_RUN)); then
    say_section "Superwhisper settings"
    say "would select Offline mode and set language=en, tone=semi-formal, autoPasteEnabled=true"
    say "would reload systemd user units, restart superwhisper.service and verify ASR + cleanup workers"
    say ""
    say "Dry run complete; nothing was changed."
    return 0
  fi

  say_section "Superwhisper settings"
  wait_for_idle 120 || die "finish the current dictation and re-run the module"
  superwhisper models select offline >/dev/null ||
    die "could not select Superwhisper Offline mode (are the Offline models installed?)"
  superwhisper general set language '"en"' >/dev/null ||
    die "could not set Superwhisper language to en"
  superwhisper general set tone '"semi-formal"' >/dev/null ||
    die "could not set Superwhisper tone to semi-formal"
  superwhisper general set autoPasteEnabled true >/dev/null ||
    die "could not enable Superwhisper auto-paste"
  say "Configured Superwhisper: Offline mode, language=en, tone=semi-formal, autoPaste=true."

  say_section "Restarting Superwhisper"
  wait_for_idle 120 || die "finish the current dictation and re-run the module"
  systemctl --user daemon-reload || die "systemctl --user daemon-reload failed"
  systemctl --user restart superwhisper.service || die "could not restart superwhisper.service"
  wait_for_superwhisper || die "Superwhisper did not become ready; see the log above"

  say ""
  say "Superwhisper local setup is ready."
  say "  ASR:      GigaAM Multilingual v2 (RU/mixed) + Parakeet Ultra (EN)"
  say "  Cleanup:  S1 Mini (Offline mode), tone=semi-formal"
  say "  Wrapper:  $WRAPPER_BIN"
  say "  Models:   $MODELS_DIR"
  say "Note: the Superwhisper UI/history still labels the engine as Cohere Transcribe + S1 Mini."
}

main "$@"
