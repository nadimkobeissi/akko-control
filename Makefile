.PHONY: app test run inspect firmware custom-firmware

app:
	Scripts/package.sh

test:
	swift test

run: app
	open "dist/Akko Control.app"

inspect:
	swift run AkkoControl --inspect

custom-firmware:
	Firmware/custom/build.sh
	cd dist/Firmware && shasum -a 256 -c ../../FixedFirmware/Akko-5075B-VIA-0002-Custom-Firmware-1.0.bin.sha256

# The separate QMK debounce experiment targets a different firmware layout.
firmware:
	Firmware/build.sh
