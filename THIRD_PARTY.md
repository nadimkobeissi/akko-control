# Third-party software

Akko Control is an independent project. Its [GPLv3 license](LICENSE) covers the original project code. The following components have their own licenses.

## Packaged app

[Scripts/build-updater.sh](Scripts/build-updater.sh) verifies both source archives against pinned SHA-256 digests and builds the updater locally. The app launches the updater as a separate process.

| Component | Source | License in the app’s Contents/Resources folder |
| --- | --- | --- |
| Westberry WB32 DFU Updater | [1.0.0](https://github.com/WestberryTech/wb32-dfu-updater/tree/1.0.0) | Apache-2.0 in `Westberry-LICENSE` |
| libusb | [1.0.30](https://github.com/libusb/libusb/releases/tag/v1.0.30) | LGPL-2.1-or-later in `libusb-LICENSE` |

The updater includes code copyright © 2021 Westberry Technology (ChangZhou) Corp., Ltd. The build script modifies its handling of read protection, transfer lengths, chip and flash sizes, page boundaries, backup writes and cleanup on error. The updater links dynamically to libusb. The app also includes `AkkoControl-LICENSE` and this file.

## Optional firmware builds

- [Akko’s QMK fork](https://github.com/akkogear/qmk_firmware/tree/7adfd652014def093b982fb7f5ffd15a37e11e9a) is downloaded separately by `make firmware`. See the [upstream license](https://github.com/akkogear/qmk_firmware/blob/7adfd652014def093b982fb7f5ffd15a37e11e9a/LICENSE) and individual source headers. The files patched by `Firmware/overlay.py` retain their upstream license notices.
- Custom Firmware 1.0 requires a matching local controller backup. This project distributes no controller images and grants no rights to vendor firmware.
