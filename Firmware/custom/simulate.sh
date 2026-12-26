#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
original=${1:-${AKKO_REFERENCE:-}}
if [[ $# -gt 2 || ! -f "$original" ]]; then
    echo "Provide the original .bin path as the first argument or set AKKO_REFERENCE." >&2
    exit 1
fi
installer=${2:-"dist/Firmware/Akko-5075B-VIA-0002-Custom-Firmware-1.0.bin"}
if [[ ! -f "$installer" || ! -f .build/custom/readback.bin ]]; then
    echo "Run Firmware/custom/build.sh with the original backup first." >&2
    exit 1
fi

swift build --target AkkoCore
bin=$(swift build --show-bin-path)
if [[ -f "$bin/AkkoCore.o" ]]; then
    modules="$bin"
    modulemap="$PWD/.build/out/Intermediates.noindex/GeneratedModuleMaps/CHID.modulemap"
    objects=("$bin/AkkoCore.o" "$bin/CHID.o")
else
    modules="$bin/Modules"
    modulemap="$bin/CHID.build/module.modulemap"
    objects=("$bin/AkkoCore.build/"*.swift.o "$bin/CHID.build/"*.o)
fi
for name in Simulate SimulateVIA; do
    swiftc -I "$modules" -Xcc -fmodule-map-file="$modulemap" \
        "Firmware/custom/$name.swift" "${objects[@]}" \
        -framework IOKit -framework CoreFoundation -o ".build/custom/$name"
done

.build/custom/Simulate "$original" "$installer"
.build/custom/SimulateVIA "$original" "$installer"
