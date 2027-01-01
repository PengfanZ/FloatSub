#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Vendor
if [[ ! -d Vendor/llama.xcframework ]]; then
    curl -fL --retry 3 https://github.com/ggml-org/llama.cpp/releases/download/b6500/llama-b6500-xcframework.zip -o Vendor/lib.zip
    echo "00e8636fdb02a2cbfec5612d8835b1cc33a1a23242195db331933ce7d4514975  Vendor/lib.zip" | shasum -a 256 -c -
    unzip -qo Vendor/lib.zip -d Vendor
    mv Vendor/build-apple/llama.xcframework Vendor/
fi
bash VendorSetup.sh
bash TinySetup.sh
swift build -c release --product FloatSub
bin=$(swift build -c release --show-bin-path)
app=dist/FloatSub.app
mkdir -p "$app/Contents/"{MacOS,Frameworks,Resources}
cp "$bin/FloatSub" "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
for language in Resources/*.lproj; do ditto "$language" "$app/Contents/Resources/$(basename "$language")"; done
ditto Vendor/llama.xcframework/macos-arm64_x86_64/llama.framework "$app/Contents/Frameworks/llama.framework"
cp Vendor/MLX/mlx/lib/libmlx.dylib "$app/Contents/Frameworks/"
cp Vendor/MLX/mlx/lib/mlx.metallib "$app/Contents/Resources/"
ln -sfn ../Resources/mlx.metallib "$app/Contents/Frameworks/mlx.metallib"
ditto Vendor/Silero.mlmodelc "$app/Contents/Resources/silero.mlmodelc"
for license in Licenses/*.txt Vendor/MLX/mlx_metal-*.dist-info/licenses/LICENSE; do
    printf '===== %s =====\n\n' "$license"; cat "$license"; printf '\n\n'
done > "$app/Contents/Resources/Licenses.txt"
# macOS ties the audio permission to the signature. A local "FloatSub Local Signing" certificate
# keeps it across rebuilds. Without one, sign ad hoc, and macOS asks again after each new build.
identity=$(security find-identity -p codesigning | awk '/"FloatSub Local Signing"/ { id = $2 } END { print id }')
codesign --force --sign "${identity:--}" "$app/Contents/Frameworks/llama.framework"
codesign --force --sign "${identity:--}" "$app/Contents/Frameworks/libmlx.dylib"
codesign --force --sign "${identity:--}" "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
