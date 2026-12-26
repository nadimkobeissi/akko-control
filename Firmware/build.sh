#!/bin/bash
# This only compiles. It has no USB access or flashing step.
set -euo pipefail
cd "$(dirname "$0")/.."
project="$PWD"
build="$project/.build/experimental"
mkdir -p "$build"
cd "$build"
pin=7adfd652014def093b982fb7f5ffd15a37e11e9a
if ! command -v arm-none-eabi-gcc >/dev/null; then
    [[ $(uname -m) == arm64 ]] || { echo "Install the Arm GNU embedded toolchain first." >&2; exit 1; }
    sdk=arm-gnu-toolchain-13.3.rel1-darwin-arm64-arm-none-eabi
    if [[ ! -x "$sdk/bin/arm-none-eabi-gcc" ]]; then
        curl --fail --location --retry 2 "https://developer.arm.com/-/media/Files/downloads/gnu/13.3.rel1/binrel/$sdk.tar.xz" -o "$sdk.tar.xz"
        echo "fb6921db95d345dc7e5e487dd43b745e3a5b4d5c0c7ca4f707347148760317b4  $sdk.tar.xz" | shasum -c -a 256
        tar -xf "$sdk.tar.xz"
    fi
    export PATH="$build/$sdk/bin:$PATH"
fi
if [[ ! -d vendor/.git ]]; then
    git clone --sparse --filter=blob:none --single-branch --branch rgblight --depth 1 https://github.com/akkogear/qmk_firmware.git vendor
    git -C vendor sparse-checkout set keyboards/akko/5075b keyboards/linker/wireless data drivers lib platforms quantum tmk_core layouts/default util builddefs
fi
if ! git -C vendor cat-file -e "$pin^{commit}" 2>/dev/null; then
    git -C vendor fetch --depth 1 origin "$pin"
fi
# Never patch the cached repository. Each build starts from the same commit.
src=$(mktemp -d "$build/source.XXXXXXXX")
trap 'git -C "$build/vendor" worktree remove --force "$src" || true' EXIT
git -C vendor worktree add --quiet --detach "$src" "$pin"
if [[ ! -x qmk-env/bin/python ]]; then uv venv --python 3.12 qmk-env; fi
uv pip install --python qmk-env/bin/python qmk==1.1.8 -r "$src/requirements.txt"
export PATH="$build/qmk-env/bin:$PATH"
export XDG_CONFIG_HOME="$build/config"
export PYTHONPATH="$src/lib/python"
export QMK_HOME="$src"
cd "$src"
python3 "$project/Firmware/overlay.py"
make -j6 akko/5075b/ansi:default
cp akko_5075b_ansi_default.bin "$build/5075B-ANSI-UNVERIFIED.bin"
echo "Experimental image built in $build. Hardware compatibility is unverified. No flash performed."
shasum -a 256 "$build/5075B-ANSI-UNVERIFIED.bin"
