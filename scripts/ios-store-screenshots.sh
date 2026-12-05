#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
# Take the App Store screenshots: FerryUITests/testStoreScreenshots on the real app in the
# simulator, from a clean install, with the `ferry` CLI on this Mac sharing a folder to receive
# and downloading the phone's own share twice over.
#
#   scripts/ios-store-screenshots.sh
#
# Runs on one simulator per App Store size, iPhone 17 Pro Max (1320×2868) and iPhone 17
# (1206×2622): its own "Ferry Store …" ones, erased first; or FERRY_STORE_SIMULATORS="<udid>…"
# (not erased, so the sample video and picture stay in their Photos). Needs ffmpeg and jq.
# The frames go to
# FERRY_UI_OUT/<width>x<height> (default: a new temporary folder). Use them as source frames
# for the artwork in branding/app-store/screenshots/ (see docs/RELEASING.md).
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root=$PWD
app_id=com.xenvaultinteractive.ferry.app

out=${FERRY_UI_OUT:-$(mktemp -d -t ferry-store-shots)}
work=$(mktemp -d -t ferry-store-work)
pids=()
booted=()
stop_receivers() {
    pkill -f -- "--data-dir $work/receiver-" 2>/dev/null || true
}
cleanup() {
    stop_receivers
    for pid in ${pids[@]+"${pids[@]}"}; do
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    done
    for sim in ${booted[@]+"${booted[@]}"}; do
        xcrun simctl status_bar "$sim" clear 2>/dev/null || true
    done
    rm -rf "$work"
}
trap cleanup EXIT

# Simulators of its own ("Ferry Store <model>"), made once and erased on every run: a known
# Photos library for the picker, and nothing added to anyone's everyday simulators.
simulator() {
    local name="Ferry Store $1" udid
    udid=$(xcrun simctl list devices available -j |
        jq -r --arg name "$name" '[.devices[] | .[] | select(.name == $name)][0].udid // empty')
    [[ -n "$udid" ]] || udid=$(xcrun simctl create "$name" "$1")
    [[ -n "$udid" ]] || { echo "Couldn't find or make the simulator $name" >&2; return 1; }
    echo "$udid"
}
sims=()
if [[ -n "${FERRY_STORE_SIMULATORS:-}" ]]; then
    read -r -a sims <<< "$FERRY_STORE_SIMULATORS"
else
    for model in "iPhone 17 Pro Max" "iPhone 17"; do
        udid=$(simulator "$model")
        sims+=("$udid")
    done
fi
(( ${#sims[@]} > 0 )) || { echo "No simulators to run on" >&2; exit 1; }

echo "Building the ferry CLI…"
cargo build --quiet -p ferry-cli
ferry="$root/target/debug/ferry"

echo "Making the files to share…"
# Sent from this Mac: a holiday's photos and videos. Ferry shows names and sizes, not the
# pictures, so random bytes will do; the 1 GB video keeps the download going for a while.
trip="$work/files/Holiday in Lisbon"
mkdir -p "$trip"
for i in $(seq 0 23); do
    head -c $(( (2 + RANDOM % 5) * 1000000 + RANDOM * 10 )) /dev/urandom > "$trip/IMG_$((2041 + i * 3)).jpg"
done
head -c 1000000000 /dev/urandom > "$trip/Tram 28.mov"
head -c 186000000 /dev/urandom > "$trip/Sunset at Belém.mov"
# Shared from the phone: a large video (to have the receivers' progress to show) and, newest,
# a picture for Photos to show behind the share sheet.
# Grain keeps the encoder from squeezing it small; Photos refuses a bitrate beyond H.264's
# levels (simctl addmedia then crashes), so it's long instead: ~860 MB in 80 s at 90 Mbit/s.
ffmpeg -v error -y -loop 1 -framerate 30 -t 80 -i branding/art/scene-portrait.png \
    -vf "scale=1080:1920,format=yuv420p,noise=alls=10:allf=t" -c:v libx264 -preset veryfast \
    -profile:v high -level 5.1 -b:v 90M -maxrate 100M -bufsize 200M -tag:v avc1 \
    -movflags +faststart "$work/Ferry on the river.mov"
sips -s format jpeg branding/art/scene-portrait.png --out "$work/Ferry.jpg" > /dev/null

echo "Sharing them from this Mac…"
"$ferry" --data-dir "$work/mac" --no-short-links share "$trip" > "$work/mac.log" 2>&1 &
pids+=("$!")
link=""
for _ in $(seq 1 300); do
    link=$(grep -o 'https://[^ ]*' "$work/mac.log" || true)
    [[ -n "$link" ]] && break
    sleep 1
done
[[ -n "$link" ]] || { echo "The CLI didn't share the files:" >&2; cat "$work/mac.log" >&2; exit 1; }

echo "Building Ferry for the simulator…"
npm --prefix app run tauri ios build -- --target aarch64-sim --debug > "$work/build.log" 2>&1 ||
    { tail -40 "$work/build.log"; exit 1; }

for sim in "${sims[@]}"; do
    name=$(xcrun simctl list devices -j | jq -r --arg id "$sim" '.devices[][] | select(.udid == $id) | .name')
    echo "== $name"
    if [[ -z "${FERRY_STORE_SIMULATORS:-}" ]]; then
        xcrun simctl shutdown "$sim" 2>/dev/null || true
        xcrun simctl erase "$sim"
    fi
    xcrun simctl boot "$sim" 2>/dev/null || true
    xcrun simctl bootstatus "$sim" -b > /dev/null
    booted+=("$sim")
    open -a Simulator
    xcrun simctl status_bar "$sim" override --time 9:41 --dataNetwork wifi --wifiMode active \
        --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
    xcrun simctl uninstall "$sim" "$app_id" || true
    xcrun simctl addmedia "$sim" "$work/Ferry on the river.mov"
    sleep 1
    xcrun simctl addmedia "$sim" "$work/Ferry.jpg"

    shots="$work/shots-$sim"
    rm -rf "$shots"
    mkdir -p "$shots"
    log="$work/test-$sim.log"
    # Not in a subshell: its own PID goes into pids, so an interrupted run stops xcodebuild too.
    TEST_RUNNER_FERRY_STORE_LINK="$link" \
    TEST_RUNNER_FERRY_SHOTS="$shots" \
    TEST_RUNNER_FERRY_SEND_WAIT=10 \
        xcodebuild test -project app/src-tauri/gen/apple/ferry-desktop.xcodeproj \
        -scheme ferry-desktop_iOS -configuration debug \
        -destination "platform=iOS Simulator,id=$sim" \
        -only-testing:FerryUITests/FerryUITests/testStoreScreenshots \
        FERRY_SKIP_RUST_BUILD=1 > "$log" 2>&1 &
    test_pid=$!
    pids+=("$test_pid")

    # Once the test has read the phone's link (from its ticket's QR code), two people download
    # the share, a few seconds apart.
    phone_link=""
    while kill -0 "$test_pid" 2>/dev/null; do
        if [[ -s "$shots/phone-link.txt" ]]; then
            phone_link=$(cat "$shots/phone-link.txt")
            break
        fi
        sleep 1
    done
    if [[ -n "$phone_link" ]]; then
        echo "Downloading the phone's share twice: $phone_link"
        for who in 1 2; do
            mkdir -p "$work/receiver-$who-$sim/files"
            "$ferry" --data-dir "$work/receiver-$who-$sim" get "$phone_link" --yes \
                -d "$work/receiver-$who-$sim/files" > "$work/receiver-$who-$sim.log" 2>&1 &
            sleep 4
        done
    fi
    wait "$test_pid" || true
    stop_receivers
    grep -E 'Test Case .*(passed|failed|skipped)|error:' "$log" || true

    frames=("$shots"/*.png)
    first=${frames[0]}
    if [[ ! -f "$first" ]]; then
        echo "No screenshots from $name; see the log:" >&2
        tail -40 "$log" >&2
        cp "$log" "$out/" 2>/dev/null || true
        exit 1
    fi
    size="$(sips -g pixelWidth "$first" | awk '/pixelWidth/ {print $2}')x$(sips -g pixelHeight "$first" | awk '/pixelHeight/ {print $2}')"
    mkdir -p "$out/$size"
    cp "$shots"/*.png "$log" "$out/$size/"
    cp "$work"/receiver-*-"$sim".log "$out/$size/" 2>/dev/null || true
    xcrun simctl status_bar "$sim" clear || true
    grep -q '\*\* TEST SUCCEEDED \*\*' "$log" || echo "The test failed on $name (log in $out/$size)" >&2
done

echo "Screenshots in $out"
