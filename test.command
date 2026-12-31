#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
flags=(-c release --disable-xctest)
if [[ "$(uname)" == Darwin ]]; then
    developer="$(xcode-select -p)/Library/Developer"
    if [[ -d "$developer/Frameworks/Testing.framework" ]]; then
        flags+=(-Xswiftc -F -Xswiftc "$developer/Frameworks"
               -Xlinker -rpath -Xlinker "$developer/Frameworks"
               -Xlinker -rpath -Xlinker "$developer/usr/lib")
    fi
fi
swift test "${flags[@]}" "$@"
