# Contributing to Akko Control

For a bug report, include the app version or commit, macOS version, keyboard layout, connection mode and steps to reproduce. Describe whether the issue occurs while reading, editing, applying changes or reconnecting.

Report [security issues](SECURITY.md) privately.

**Keep personal data out of issues and pull requests.** Profiles include the raw macro buffer. Omit profiles, firmware images, serial numbers, personal paths and screenshots that show private assignments or macros. For a keyboard already in normal USB mode, `make inspect` prints a read-only summary. Review it before sharing.

## Development

Use macOS 15 or later with Xcode and Python 3. Run these checks from the repository root.

```sh
make test
make app
```

The tests use fake HID and bootloader transports. Three tests require optional local inputs. Two use the exact [reference dump](Firmware/5075B-VIA-0002.md#reproducing-the-checks) specified by `AKKO_REFERENCE`. One uses the separate experimental QMK build. Skips are expected without these files. Packaging downloads the pinned [updater dependencies](THIRD_PARTY.md), signs the app locally and verifies the bundle. Neither check requires a keyboard.

## Pull requests

- Keep protocol changes in `Sources/AkkoCore`, macOS views in `Sources/AkkoControl` and USB access in `Sources/CHID`.
- Include a regression test in `Tests/AkkoCoreTests` for changes to device behavior. Cover failed reads or interrupted writes where relevant.
- Say which checks ran in simulation and which ran on hardware. No flash test is required.
- Keep generated apps, local firmware images and backups out of Git. The reports in `FixedFirmware/` document specific builds. Update them only when intentionally replacing a reference result.
