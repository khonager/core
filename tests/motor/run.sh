#!/usr/bin/env bash
# Compile production code against the real SDK, then link it to verifying fakes on the JVM.
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
sdk_jar=${ANDROID_JAR:-${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}/platforms/android-36/android.jar}
if ! test -r "$sdk_jar"; then
    echo "Set ANDROID_HOME or point ANDROID_JAR to an Android 36 SDK android.jar." >&2
    exit 1
fi

if test -n "${KOTLIN_COMPILER_DIR:-}"; then
    # Alternative for a bare embeddable compiler distribution.
    stdlib=("$KOTLIN_COMPILER_DIR"/kotlin-stdlib-[0-9]*.jar)
    compile=(java -Xmx512m -cp "$KOTLIN_COMPILER_DIR/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect)
    run=(java)
    extra=":${stdlib[0]}"
else
    compile=(kotlinc)
    run=(kotlin)
    extra=""
fi
"${compile[@]}" -jvm-target 1.8 -classpath "$sdk_jar$extra" \
    src/dev/musicrumble/{Motor,Dsp}.kt -d "$work/production.jar"
"${compile[@]}" -jvm-target 1.8 -classpath "$work/production.jar$extra" \
    tests/motor/*.kt -d "$work/fakes.jar"
"${run[@]}" -cp "$work/production.jar:$work/fakes.jar$extra" TestKt

