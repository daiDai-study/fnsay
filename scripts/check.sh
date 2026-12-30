#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
. ./scripts/select-sdk.sh
mkdir -p .build/checks
# Also runs with standalone Command Line Tools, without XCTest/Xcode.
set --
for source in Sources/FnSay/*.swift; do
    case "$source" in
        */FnSayApp.swift) continue ;;
    esac
    set -- "$@" "$source"
done
swiftc -sdk "$SDKROOT" -target arm64-apple-macosx13.0 -swift-version 5 -parse-as-library "$@" Tests/Checks.swift Tests/StorageChecks.swift -o .build/checks/check
if [ "${FNSAY_CHECK_WORKERS:-0}" = 1 ]; then
    # Exercise Bundle.main resource discovery and the bundled Python, without
    # replacing or re-signing the actual app, registering Fn, or recording.
    bundle="${FNSAY_CHECK_APP:-$PWD/build/FnSay.app}/Contents"
    test -d "$bundle/Resources/Runtimes" || { echo "Run BUNDLE_RUNTIMES=1 ./scripts/build-app.sh release first"; exit 1; }
    probe_dir=$(mktemp -d .build/checks/probe.XXXXXX)
    contents="$probe_dir/Probe.app/Contents"
    mkdir -p "$contents/MacOS"
    cp "$bundle/Info.plist" "$contents/"
    ln -s "$bundle/Resources" "$contents/Resources"
    cp .build/checks/check "$contents/MacOS/FnSay"
    say -v Samantha -o "$probe_dir/english.wav" --file-format=WAVE --data-format=LEI16@16000 "Hello, what is your name?"
    if [ "${FNSAY_CHECK_NEW_ASR:-0}" = 1 ] || [ "${FNSAY_CHECK_DEFAULTS:-0}" = 1 ] || [ "${FNSAY_CHECK_TINYASR:-0}" = 1 ]; then
        say -v Tingting -o "$probe_dir/mandarin48.wav" --file-format=WAVE --data-format=LEI16@48000 \
            "请把今天下午三点半的会议改到明天上午十点，记得通知产品和设计团队。"
    fi
    FNSAY_ENGLISH_AUDIO="$PWD/$probe_dir/english.wav" "$contents/MacOS/FnSay"
else
    .build/checks/check
fi
