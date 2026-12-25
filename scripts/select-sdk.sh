#!/bin/sh
# Source this file so the same SDK is used for the build and --show-bin-path.
# Some standalone CLT 27 installations ship SwiftUI.State without its macro.
if [ -z "${SDKROOT:-}" ]; then
    sdk_default=$(xcrun --sdk macosx --show-sdk-path)
    sdk_developer=$(xcode-select -p)
    case "$sdk_default" in
        */MacOSX27*.sdk|*/MacOSX.sdk)
            if [ -d "$sdk_developer/SDKs/MacOSX26.5.sdk" ] &&
                [ ! -f "$sdk_developer/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]; then
                sdk_default="$sdk_developer/SDKs/MacOSX26.5.sdk"
            fi
            ;;
        */MacOSX26.5.sdk)
            if [ -d "$sdk_developer/SDKs/MacOSX15.4.sdk" ]; then
                sdk_default="$sdk_developer/SDKs/MacOSX15.4.sdk"
            fi
            ;;
    esac
    export SDKROOT="$sdk_default"
fi
