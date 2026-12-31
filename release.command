#!/bin/bash
# Builds dist/FloatSub.zip for a GitHub release from the last commit.
# It builds in a temporary folder because the app keeps the path of its build folder.
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d /private/tmp/floatsub-release.XXXXXX)
trap 'rm -rf "$work"' EXIT
git archive HEAD | tar -x -C "$work"
if [[ -d Vendor ]]; then ditto Vendor "$work/Vendor"; fi
bash "$work/build.command"
if grep -rqF "$HOME" "$work/dist/FloatSub.app"; then
    echo "The app contains the path of your home folder." >&2
    exit 1
fi
mkdir -p dist
ditto -c -k --keepParent "$work/dist/FloatSub.app" dist/FloatSub.zip
cd dist
shasum -a 256 FloatSub.zip | tee FloatSub.zip.sha256
