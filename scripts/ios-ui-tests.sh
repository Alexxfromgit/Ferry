#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
# Run Ferry's iOS UI tests (app/src-tauri/gen/apple/FerryUITests) end to end, from a clean
# install, with the `ferry` CLI on this Mac playing the other device.
#
#   scripts/ios-ui-tests.sh [xcodebuild options, e.g. -only-testing:FerryUITests/FerryUITests/testReceive]
#
# FERRY_UI_DEVICE=<udid> runs them on a connected iPhone (`xcrun xctrace list devices`) instead
# of a simulator; FERRY_UI_SIMULATOR=<udid> picks the simulator (default: the first iPhone).
# Screenshots and the result bundle go to FERRY_UI_OUT (default: a new temporary folder).
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root=$PWD

out=${FERRY_UI_OUT:-$(mktemp -d -t ferry-ui-tests)}
work=$(mktemp -d -t ferry-ui-work)
mkdir -p "$out/shots"
pids=()
cleanup() {
    for pid in ${pids[@]+"${pids[@]}"}; do
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    done
    rm -rf "$work"
}
trap cleanup EXIT

echo "Building the ferry CLI…"
cargo build --quiet -p ferry-cli
ferry="$root/target/debug/ferry"

# Share some files from this Mac; the link goes to $shared_link. (Not in a subshell, so the
# CLI's process is stopped on exit.)
share() {
    local name=$1
    shift
    "$ferry" --data-dir "$work/$name" --no-short-links share "$@" > "$work/$name.log" 2>&1 &
    pids+=("$!")
    for _ in $(seq 1 300); do
        if shared_link=$(grep -o 'https://[^ ]*' "$work/$name.log"); then
            return
        fi
        sleep 1
    done
    echo "The CLI didn't share $name:" >&2
    cat "$work/$name.log" >&2
    exit 1
}

echo "Sharing test files from this Mac…"
mkdir -p "$work/files/Holiday photos" "$work/files/big"
for i in 1 2 3; do head -c 2000000 /dev/urandom > "$work/files/Holiday photos/IMG_000$i.jpg"; done
# A long name, to check that nothing gets wider than the screen.
head -c 30000000 /dev/urandom \
    > "$work/files/Holiday photos/A very long video name recorded on the beach at sunset with friends.mov"
head -c 1000000000 /dev/urandom > "$work/files/big/Holiday video 4K.mov"
# The same share as a ticket file, for testOpenShareFile.
share small --save-file "$work/Trip.ferry" "$work/files/Holiday photos"
link=$shared_link
share big "$work/files/big/Holiday video 4K.mov"
big_link=$shared_link

if [[ -n "${FERRY_UI_DEVICE:-}" ]]; then
    destination="platform=iOS,id=$FERRY_UI_DEVICE"
    target=aarch64
    signing=(-allowProvisioningUpdates)
else
    sim=${FERRY_UI_SIMULATOR:-$(xcrun simctl list devices available -j |
        jq -r '[.devices[] | .[] | select(.name | startswith("iPhone"))][0].udid')}
    destination="platform=iOS Simulator,id=$sim"
    target=aarch64-sim
    signing=()
    xcrun simctl boot "$sim" 2>/dev/null || true
    xcrun simctl bootstatus "$sim" -b > /dev/null
    open -a Simulator
fi

echo "Building Ferry for ${destination}…"
npm --prefix app run tauri ios build -- --target "$target" --debug > "$out/build.log" 2>&1 ||
    { tail -40 "$out/build.log"; exit 1; }

if [[ -z "${FERRY_UI_DEVICE:-}" ]]; then
    # A clean install, and a photo that was never shared before (for the share sheet test).
    xcrun simctl uninstall "$sim" com.xenvaultinteractive.ferry.app || true
    python3 -I -c '
import os, sys
w, h = 64, 48
with open(sys.argv[1], "wb") as f:
    f.write(b"P6 %d %d 255\n" % (w, h) + os.urandom(w * h * 3))
' "$work/unique.ppm"
    sips -s format jpeg "$work/unique.ppm" --out "$work/Ferry test photo.jpg" > /dev/null
    xcrun simctl addmedia "$sim" "$work/Ferry test photo.jpg"
fi

# The ticket file goes where Ferry saves files (Documents/Ferry), for testOpenShareFile. Only
# on the simulator: on an iPhone, `devicectl device copy` makes that folder one Ferry can't
# write to, which breaks saving downloads until Ferry is reinstalled.
ticket=""
if [[ -z "${FERRY_UI_DEVICE:-}" ]]; then
    app_id=com.xenvaultinteractive.ferry.app
    # Installed now (the tests' own install is an update, which keeps the file).
    xcrun simctl install "$sim" app/src-tauri/gen/apple/build/arm64-sim/Ferry.app
    documents="$(xcrun simctl get_app_container "$sim" "$app_id" data)/Documents"
    mkdir -p "$documents/Ferry"
    cp "$work/Trip.ferry" "$documents/Ferry/"
    ticket=Trip.ferry
fi

echo "Running the UI tests (screenshots in ${out}/shots)…"
cd app/src-tauri/gen/apple
TEST_RUNNER_FERRY_LINK="$link" \
TEST_RUNNER_FERRY_BIG_LINK="$big_link" \
TEST_RUNNER_FERRY_SHOTS="$out/shots" \
TEST_RUNNER_FERRY_TICKET="$ticket" \
TEST_RUNNER_FERRY_BACKGROUND_SECONDS=20 \
    xcodebuild test -project ferry-desktop.xcodeproj -scheme ferry-desktop_iOS -configuration debug \
    -destination "$destination" ${signing[@]+"${signing[@]}"} -resultBundlePath "$out/result-$(date +%s).xcresult" \
    FERRY_SKIP_RUST_BUILD=1 "$@" 2>&1 | tee "$out/test.log" | grep -E 'Test Case .*(passed|failed)|error:' || true
grep -q '\*\* TEST SUCCEEDED \*\*' "$out/test.log"
