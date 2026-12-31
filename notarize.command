#!/bin/bash
# Prepare a separate distribution archive. Never re-sign the installed application.
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:---check}
case "$mode" in
    --check|--submit) ;;
    *) echo "Usage: bash notarize.command [--check|--submit]" >&2; exit 2 ;;
esac

(cd dist && shasum -a 256 -c FloatSub.zip.sha256)
work=$(mktemp -d /private/tmp/floatsub-notary.XXXXXX)
trap 'rm -rf "$work"' EXIT
ditto -x -k dist/FloatSub.zip "$work/input"
app="$work/input/FloatSub.app"
plist="$app/Contents/Info.plist"
[[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == local.floatsub.mac ]]
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]]
echo "Preparing FloatSub $version"
codesign --verify --deep --strict "$app"

identity=-
timestamp=--timestamp=none
if [[ "$mode" == --submit ]]; then
    xcrun --find notarytool >/dev/null
    xcrun --find stapler >/dev/null
    identity=${DEVELOPER_ID_SHA1:-}
    if [[ ! "$identity" =~ ^[A-Fa-f0-9]{40}$ ]] || ! security find-identity -v -p codesigning |
        awk -v id="$identity" 'toupper($2)==toupper(id) && /"Developer ID Application: / {found=1} END {exit !found}'; then
        echo "Set DEVELOPER_ID_SHA1 to a valid Developer ID Application identity in your keychain." >&2
        exit 1
    fi
    profile=${NOTARY_PROFILE:-FloatSub}
    timestamp=--timestamp
fi

items=("$app/Contents/Frameworks/llama.framework")
if [[ -f "$app/Contents/Frameworks/libmlx.dylib" ]]; then items+=("$app/Contents/Frameworks/libmlx.dylib"); fi
for item in "${items[@]}" "$app"; do
    codesign --force --sign "$identity" --options runtime "$timestamp" "$item"
    codesign --verify --strict --all-architectures "$item"
done
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$work/submit.zip"

if [[ "$mode" == --check ]]; then
    ditto -x -k "$work/submit.zip" "$work/check"
    codesign --verify --deep --strict "$work/check/FloatSub.app"
    echo "Local hardened runtime packaging passed. No upload or notarization."
    exit 0
fi

result=$(mktemp -d "$PWD/dist/notary-$version.XXXXXX")
echo "Submission record: $result/submission.json"
xcrun notarytool submit "$work/submit.zip" --keychain-profile "$profile" --wait \
    --output-format json > "$result/submission.json"
if [[ "$(plutil -extract status raw "$result/submission.json")" != Accepted ]]; then
    echo "Apple did not accept the submission. See $result/submission.json." >&2
    exit 1
fi
xcrun stapler staple "$app"
ditto -c -k --keepParent "$app" "$work/FloatSub.zip"
ditto -x -k "$work/FloatSub.zip" "$work/check"
final="$work/check/FloatSub.app"
codesign --verify --deep --strict "$final"
xcrun stapler validate "$final"
spctl --assess --type execute --verbose=2 "$final"
mv "$work/FloatSub.zip" "$result/"
(cd "$result" && shasum -a 256 FloatSub.zip > FloatSub.zip.sha256)
echo "Verified notarized release: $result/FloatSub.zip"
