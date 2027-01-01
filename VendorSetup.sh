#!/bin/bash
# Fetches the Core ML voice detector. TinySetup.sh builds the speech library.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Vendor
cd Vendor

base=https://huggingface.co/FluidInference/silero-vad-coreml/resolve/b419383c55c110e2c9271fa6ee0ea83d03c70d96/silero-vad-unified-v6.0.0.mlmodelc
mkdir -p Silero.mlmodelc/{analytics,weights}
while read -r hash name; do
    file="Silero.mlmodelc/$name"
    if ! echo "$hash  $file" | shasum -a 256 -c - >/dev/null 2>&1; then
        curl -fL --retry 3 "$base/$name" -o "$file"
        echo "$hash  $file" | shasum -a 256 -c -
    fi
done <<'CHECKSUMS'
f460dcdf796b19c04bc38ab6e69601831f634e5e74d499487f0c8fe17ca12f0f coremldata.bin
282b1b788b5d4d66d6a70d468464a7ada71d2469a8705526b741fd9ab841295a metadata.json
79eea23c368f3e7edf85af798a953f5b0910e4b08ff48e55fff8545dd05fd047 model.mil
2141be60ea0adf7acb1232fbcfaffb2be308ae02e6672d3762aedf36611ea9fd analytics/coremldata.bin
853cf34740d3f5061f977ebe2976f7c921b064261c9c4753b3a1196f2dba42b4 weights/weight.bin
CHECKSUMS
