#!/usr/bin/env bash
# Fresh test-only profile. Uses the real APK files in normal mode.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${ANDROID_HOME:?Set ANDROID_HOME}"
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
work=$(mktemp -d)
export ANDROID_AVD_HOME="$work/avd" ANDROID_USER_HOME="$work/android"
mkdir -p "$ANDROID_AVD_HOME" "$ANDROID_USER_HOME"
port=${RUMBLE_EMULATOR_PORT:-5592}
[[ "$port" =~ ^[0-9]+$ ]] && ((port%2==0 && port>=5554 && port<=5682)) || exit 2
serial="emulator-$port"
if adb devices | grep -q "^$serial[[:space:]]";then echo "Choose an unused emulator port";exit 2;fi
# Never send a stop command to a pre-existing emulator.
name="RumbleTest$$"
image=${RUMBLE_IMAGE:-system-images;android-30;default;x86_64}
printf 'no\n' | avdmanager create avd -n "$name" -k "$image" -p "$ANDROID_AVD_HOME/$name.avd" >/dev/null
config="$ANDROID_AVD_HOME/$name.avd/config.ini"
sed -i -E '/^(hw\.(lcd\.|keyboard|ramSize|vibrator|camera\.)|disk\.dataPartition\.size|showDeviceFrame|skin\.)/d' "$config"
cat >>"$config" <<'AVD_CFG'
hw.lcd.width=720
hw.lcd.height=1560
hw.lcd.density=320
hw.ramSize=1536
hw.keyboard=yes
hw.vibrator=yes
hw.camera.back=none
hw.camera.front=none
disk.dataPartition.size=1800M
showDeviceFrame=no
skin.dynamic=yes
AVD_CFG
emulator @"$name" -port "$port" -no-window -no-audio -no-snapshot -no-boot-anim \
    -no-metrics -gpu swiftshader_indirect -feature -Vulkan -cores 2 -memory 1536 \
    -accel on >"$work/boot.log" 2>&1 &
pid=$!
cleanup() {
    if kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid" 2>/dev/null || true
        wait "$pid" || true
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT
booted=0
for attempt in $(seq 1 90); do
    kill -0 "$pid" 2>/dev/null || { echo 'Emulator stopped during boot'; grep -E 'ERROR|FATAL' "$work/boot.log" |tail -3 || true; exit 2; }
    status=$(adb -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
    if [[ "$status" == 1 ]]; then booted=1;break;fi
    sleep 3
done
(( booted == 1 )) || { echo 'Emulator boot timed out';exit 2; }
test "$(adb -s "$serial" emu avd name | head -n1 |tr -d '\r')" = "$name"
tools=${RUMBLE_BUILD_TOOLS:-$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V |tail -n1)}
python3 "$here/gate.py" --serial "$serial" --tools "$tools" "$@"
