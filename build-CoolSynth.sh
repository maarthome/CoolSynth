#!/usr/bin/env bash
# build-CoolSynth.sh - build CoolSynth (app, VST3, CLAP, LV2) on the dev Pi 5.
# Builds for the Pi 5 (Cortex-A76) by default; the Pi 4 tree is built only on request.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JOBS=4
CONFIG=Release
DO_PI5=1
DO_PI4=0
CLEAN=0

usage() {
    cat <<'USAGE'
build-CoolSynth.sh - build CoolSynth on the dev Pi 5

Usage: ./build-CoolSynth.sh [options]

Options:
  -?, -h, --help   Show this help and exit.
  --pi4            Also build a Pi 4 tree (Cortex-A72), for the PiPedal device.
  --pi4-only       Build only the Pi 4 tree, skip the Pi 5 tree.
  --debug          Build the Debug configuration instead of Release.
  --clean          Delete the build directory first and configure from scratch.
  --jobs N         Parallel compile jobs (default 4; the Pi 5 has 4GB RAM).

Build directories:
  build-pi5        Pi 5 build, -mcpu=cortex-a76   (pi-Stomp, Zynthian, this Pi)
  build-pi4        Pi 4 build, -mcpu=cortex-a72   (PiPedal)

Artefacts land in <build dir>/CoolSynth_artefacts/<config>/ as:
  Standalone/CoolSynth, VST3/CoolSynth.vst3, CLAP/CoolSynth.clap, LV2/CoolSynth.lv2

Installing locally is install-CoolSynth.sh; sending to the devices is deploy-CoolSynth.sh.
USAGE
}

while [ $# -gt 0 ]; do
    case "$1" in
        -\?|-h|--help) usage; exit 0 ;;
        --pi4)      DO_PI4=1 ;;
        --pi4-only) DO_PI4=1; DO_PI5=0 ;;
        --debug)    CONFIG=Debug ;;
        --clean)    CLEAN=1 ;;
        --jobs)     JOBS="${2:?--jobs needs a number}"; shift ;;
        *) echo "Unknown option: $1 (try -?)" >&2; exit 2 ;;
    esac
    shift
done

say()  { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }

bar() {
    local filled=$1 width=$2 i out=''
    for ((i = 0; i < width; i++)); do
        if ((i < filled)); then out+='#'; else out+='-'; fi
    done
    printf '%s' "$out"
}

progress() {
    local cur=$1 total=$2 label=$3 width=40
    local pct=$(( total > 0 ? cur * 100 / total : 0 ))
    local filled=$(( total > 0 ? cur * width / total : 0 ))
    printf '\r    %-9s [%s] %3d%%  %s/%s' "$label" "$(bar "$filled" "$width")" "$pct" "$cur" "$total"
}

check_tools() {
    local missing=()
    for t in cmake ninja clang clang++ pkg-config; do
        command -v "$t" >/dev/null 2>&1 || missing+=("$t")
    done
    if [ ${#missing[@]} -gt 0 ]; then
        echo "Missing build tools: ${missing[*]}" >&2
        echo "Install them with: sudo apt install -y cmake ninja-build clang lld pkg-config" >&2
        exit 1
    fi
    pkg-config --exists webkit2gtk-4.1 || {
        echo "WebKitGTK 4.1 development files are missing (CoolSynth's panel is a web page)." >&2
        echo "Install them with: sudo apt install -y libwebkit2gtk-4.1-dev" >&2
        exit 1
    }
}

ensure_submodules() {
    if [ ! -f "$REPO/external/JUCE/CMakeLists.txt" ] \
    || [ ! -f "$REPO/external/coolsynth-engine/CMakeLists.txt" ]; then
        say "Fetching submodules (JUCE, the engine, the CLAP wrapper) - this takes a while"
        git -C "$REPO" submodule update --init --recursive
    fi
}

build_tree() {
    local dir="$REPO/$1" mcpu="$2" label="$3"
    local log="$dir/build-$label.log"

    if [ "$CLEAN" = 1 ]; then note "Removing $1"; rm -rf "$dir"; fi

    local extra=()
    if command -v ccache >/dev/null 2>&1; then
        extra+=( -DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache )
    fi
    if command -v ld.lld >/dev/null 2>&1; then
        extra+=( -DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld
                 -DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld
                 -DCMAKE_MODULE_LINKER_FLAGS=-fuse-ld=lld )
    fi

    say "Configuring $label ($mcpu, $CONFIG) in $1"
    cmake -S "$REPO" -B "$dir" -G "Ninja Multi-Config" \
        -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
        -DBUILD_TESTING=OFF \
        -DCMAKE_C_FLAGS="$mcpu" -DCMAKE_CXX_FLAGS="$mcpu" \
        "${extra[@]}" >"$dir-configure.log" 2>&1 \
        || { echo "Configure failed - see $dir-configure.log" >&2; exit 1; }
    note "Configured. Full log: $dir-configure.log"

    # xvfb gives JUCE's LV2 manifest helper a throwaway display, so loading the
    # plugin to write its TTL does not complain about WebKit and MESA.
    local runner=()
    if command -v xvfb-run >/dev/null 2>&1; then runner=(xvfb-run -a); fi

    say "Building $label with $JOBS jobs - this takes a while on a Pi"
    note "Full log: $log"
    set +e
    "${runner[@]}" cmake --build "$dir" --config "$CONFIG" --parallel "$JOBS" 2>&1 \
        | tee "$log" \
        | while IFS= read -r line; do
              if [[ $line =~ ^\[([0-9]+)/([0-9]+)\] ]]; then
                  progress "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$label"
              fi
          done
    local rc=${PIPESTATUS[0]}
    set -e
    printf '\n'
    if [ "$rc" -ne 0 ]; then
        echo "Build of $label failed (exit $rc). Last lines of $log:" >&2
        tail -25 "$log" >&2
        exit "$rc"
    fi

    note "Done. Artefacts in $1/CoolSynth_artefacts/$CONFIG/"
    ls -1 "$dir/CoolSynth_artefacts/$CONFIG" 2>/dev/null | sed 's/^/      /'
}

check_tools
ensure_submodules

START=$(date +%s)
if [ "$DO_PI5" = 1 ]; then build_tree build-pi5 "-mcpu=cortex-a76" pi5; fi
if [ "$DO_PI4" = 1 ]; then build_tree build-pi4 "-mcpu=cortex-a72" pi4; fi
say "Finished in $(( ($(date +%s) - START) / 60 )) min $(( ($(date +%s) - START) % 60 )) s"
note "Install on this Pi:   ./install-CoolSynth.sh"
note "Send to the devices:  ./deploy-CoolSynth.sh"
