# Source these helpers in a shell with adb pointed at a test emulator.
captureRumble(){ adb exec-out screencap -p > "evidence/$1.png"; }
rumbleTap(){ adb shell input tap "$1" "$2"; }
openPilot(){ adb shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n dev.musicrumble/.MainActivity; }
installRumble(){ adb install -r build/pilot/Music-Rumble.apk && openPilot; }
export -f captureRumble rumbleTap openPilot installRumble
