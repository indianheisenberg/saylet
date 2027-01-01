#!/bin/bash
# Runs the tests on a fresh emulator. usage: emulator-test.sh <API level> <device> <app.apk> <test.apk> <folder for screenshots>
set -euo pipefail
api=$1 device=$2 app=$3 test=$4 shots=$5
export ANDROID_AVD_HOME=${ANDROID_AVD_HOME:-$HOME/.android/avd}
bin=$ANDROID_HOME/cmdline-tools/latest/bin
export PATH=$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$bin:$PATH
image="system-images;android-$api;google_apis;x86_64"
yes | sdkmanager --install "$image" emulator platform-tools > /dev/null || true
mkdir -p "$ANDROID_AVD_HOME" "$shots"
echo no | avdmanager create avd --force --name saylet --package "$image" --device "$device"
emulator -avd saylet -no-window -no-snapshot -no-boot-anim -gpu swiftshader_indirect -memory 4096 -cores 4 > emulator.log 2>&1 &
trap 'adb emu kill > /dev/null 2>&1 || true' EXIT
timeout 300 adb wait-for-device shell 'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 1; done'
for s in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $s 0; done
adb shell mkdir -p /data/local/tmp/shots
adb install -r "$app" && adb install -r "$test"
adb shell am instrument -w app.saylet.test/androidx.test.runner.AndroidJUnitRunner | tee result.txt
adb pull /data/local/tmp/shots/. "$shots" > /dev/null || true
adb logcat -d > logcat.txt
grep SayletTest logcat.txt || true
if ! grep -q '^OK (' result.txt; then grep -E 'AndroidRuntime|app.saylet|DEBUG  ' logcat.txt | tail -80; exit 1; fi
