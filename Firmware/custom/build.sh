#!/bin/bash
# Build and emulate only. The build never opens a USB device.
set -euo pipefail
umask 077
original=${1:-${AKKO_REFERENCE:-}}
if [[ $# -gt 1 || ! -f "$original" ]]; then
    echo "Provide the original .bin path as the first argument or set AKKO_REFERENCE." >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd)
cache="$here/../../.build/custom"
mkdir -p "$cache"
sdk=arm-gnu-toolchain-13.3.rel1-darwin-arm64-arm-none-eabi
if [[ ! -x "$cache/$sdk/bin/arm-none-eabi-gcc" ]] && ! command -v arm-none-eabi-gcc >/dev/null; then
    [[ $(uname -sm) == 'Darwin arm64' ]] || { echo "Install Arm GNU 13.3.rel1 first." >&2; exit 1; }
    (
      cd "$cache"
      if [[ ! -f "$sdk.tar.xz" ]]; then
        curl --fail --location --retry 2 "https://developer.arm.com/-/media/Files/downloads/gnu/13.3.rel1/binrel/$sdk.tar.xz" -o "$sdk.tar.xz"
      fi
      echo "fb6921db95d345dc7e5e487dd43b745e3a5b4d5c0c7ca4f707347148760317b4  $sdk.tar.xz" | shasum -c -a 256
      tar -xf "$sdk.tar.xz"
    )
fi
export PATH="$cache/$sdk/bin:$PATH"
if [[ ! -x "$cache/.venv/bin/python" ]]; then uv venv --python 3.12 "$cache/.venv"; fi
uv pip install --python "$cache/.venv/bin/python" capstone==5.0.9 unicorn==2.1.4
"$cache/.venv/bin/python" -B "$here/build.py" "$original"
