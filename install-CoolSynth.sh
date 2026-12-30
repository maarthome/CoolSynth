#!/usr/bin/env bash
# install-CoolSynth.sh - install the built CoolSynth into this Pi 5's own plugin folders.
# Local install only; sending to pi-Stomp, Zynthian and PiPedal is deploy-CoolSynth.sh.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$REPO/build-pi5"
CONFIG=Release
FORMATS="lv2,vst3,clap,app"

usage() {
    cat <<'USAGE'
install-CoolSynth.sh - install CoolSynth on the dev Pi 5 itself

Usage: ./install-CoolSynth.sh [options]

Options:
  -?, -h, --help    Show this help and exit.
  --formats LIST    Comma-separated: lv2,vst3,clap,app (default: all four).
  --debug           Install from the Debug build instead of Release.
  --build-dir DIR   Build directory to install from (default: build-pi5).

Where it installs on this Pi:
  LV2         ~/.lv2/CoolSynth.lv2
  VST3        ~/.vst3/CoolSynth.vst3
  CLAP        ~/.clap/CoolSynth.clap
  Standalone  ~/.local/bin/coolsynth

Locally built plugins stay in the home folder; nothing is written to /usr/lib/lv2.
Build first with ./build-CoolSynth.sh
USAGE
}

while [ $# -gt 0 ]; do
    case "$1" in
        -\?|-h|--help) usage; exit 0 ;;
        --formats)   FORMATS="${2:?--formats needs a list}"; shift ;;
        --debug)     CONFIG=Debug ;;
        --build-dir) BUILD_DIR="$REPO/${2:?--build-dir needs a directory}"; shift ;;
        *) echo "Unknown option: $1 (try -?)" >&2; exit 2 ;;
    esac
    shift
done

say()  { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }

ART="$BUILD_DIR/CoolSynth_artefacts/$CONFIG"
if [ ! -d "$ART" ]; then
    echo "No build found at $ART" >&2
    echo "Build it first: ./build-CoolSynth.sh" >&2
    exit 1
fi

wants() { case ",$FORMATS," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }

installed=0
total=0
for f in lv2 vst3 clap app; do wants "$f" && total=$((total + 1)) || true; done

step() {
    installed=$((installed + 1))
    printf '    [%d/%d] %s\n' "$installed" "$total" "$1"
}

say "Installing CoolSynth ($CONFIG) from $(basename "$BUILD_DIR")"

if wants lv2; then
    step "LV2  -> ~/.lv2/CoolSynth.lv2"
    mkdir -p "$HOME/.lv2"
    rm -rf "$HOME/.lv2/CoolSynth.lv2"
    cp -r "$ART/LV2/CoolSynth.lv2" "$HOME/.lv2/"
fi

if wants vst3; then
    step "VST3 -> ~/.vst3/CoolSynth.vst3"
    mkdir -p "$HOME/.vst3"
    rm -rf "$HOME/.vst3/CoolSynth.vst3"
    cp -r "$ART/VST3/CoolSynth.vst3" "$HOME/.vst3/"
fi

if wants clap; then
    step "CLAP -> ~/.clap/CoolSynth.clap"
    mkdir -p "$HOME/.clap"
    rm -rf "$HOME/.clap/CoolSynth.clap"
    cp -r "$ART/CLAP/CoolSynth.clap" "$HOME/.clap/"
fi

if wants app; then
    step "App  -> ~/.local/bin/coolsynth"
    mkdir -p "$HOME/.local/bin"
    cp "$ART/Standalone/CoolSynth" "$HOME/.local/bin/coolsynth"
    chmod +x "$HOME/.local/bin/coolsynth"
fi

say "Installed"
if wants lv2 && command -v lv2ls >/dev/null 2>&1; then
    note "lv2ls says:"
    lv2ls | grep -i coolsynth | sed 's/^/      /' || note "      (not listed - check ~/.lv2/CoolSynth.lv2)"
fi
note "Run the app with: coolsynth   (if ~/.local/bin is on your PATH)"

