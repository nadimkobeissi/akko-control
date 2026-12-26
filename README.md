# Akko Control

A native macOS app and optional custom firmware for the **Akko 5075B VIA (ANSI)**. Remap keys and the dial, edit macros, adjust lighting and test switches over USB. All of these features work with the stock firmware.

[Build the app](#build-and-run) · [Flash Custom Firmware 1.0](#how-to-flash-custom-firmware-10) · [Read the user guide](Docs/Usage.md)

## Custom Firmware 1.0

**Tested on a physical Akko 5075B VIA.** This release fixes specific causes of double typing, stuck keys after a wireless reconnect and lighting that turns itself back on after sleep. It targets the [November 2024 stock image](Firmware/5075B-VIA-0002.md) for USB revision `0002`.

| Problem | What changes in 1.0 |
| --- | --- |
| A single tap types twice | Each switch must settle for **5 ms on press and 8 ms on release**. A bouncing contact no longer restarts the timer for every key. |
| A key or modifier stays down | The controller tracks releases through Bluetooth and 2.4 GHz link loss, retries pending reports and clears stale USB state when switching modes. |
| Held keys behave oddly during a remap | A release uses the original pressed keycode. USB rollover changes wait for held keys to be released. |
| Lights come back on, dim or show an old pattern | Backlight and sidelights respect their saved settings on boot and wake. Brightness survives a save and reload. Active color slots refresh after edits and persist across restarts. |
| The radio gets frequent idle updates | After five idle seconds on battery, the controller spaces out background status messages while keeping normal key report and connection-check timing. |

In a two-minute simulated idle test, the controller queued **73 messages instead of 271** for each Bluetooth profile and the receiver. This measures controller traffic. Battery life was not measured. The stronger debounce filter adds about 4 ms to a clean press and 7 ms to a clean release compared with stock.

[How to flash](#how-to-flash-custom-firmware-10) · [Technical notes and test coverage](Firmware/custom/README.md) · [Test report](FixedFirmware/Akko-5075B-VIA-0002-Custom-Firmware-1.0.json)

![Akko Control’s Mac keymap with a pending change from Caps Lock to Escape](Docs/keymap.png)

## Compatibility

- **Mac** running macOS 15 or later.
- **Keyboard** with USB ID `342D:E4D7`, VIA protocol 12 and five layers on a 6 × 15 matrix. Other 5075B variants may use different controllers.
- **Connection** via a USB data cable. The app can change wireless sleep settings while connected by cable.

Akko Control is an independent project with no affiliation with Akko.

## Build and run

Install Xcode with the macOS SDK and command line tools, and make sure Python 3 is available. From the root of a fresh checkout, run these commands.

```sh
make app
open "dist/Akko Control.app"
```

The first build needs internet access to download the [updater dependencies](THIRD_PARTY.md). The build checks their SHA-256 digests, compiles them locally and signs the app ad hoc for your Mac’s architecture. You can use `make run` to build and open the app in one step.

## Make your first change

1. Close other VIA clients. Connect one keyboard by USB and press **Fn + U**. The app reads its configuration automatically.
2. Open **Keymap** and choose a layer. To try the example above, select **Mac**, click Caps Lock and choose **Esc**. The layer selector changes which layer you edit. The underside switch controls the keyboard’s OS mode.
3. Press **⌘S** or click **Apply changes** to review the draft. Choose **Apply** to save it to the keyboard, or cancel the review and click **Discard** to leave the keyboard unchanged.

The app reads the keyboard again before writing, rejects stale edits, saves a local backup and verifies the result. If a write is interrupted, some changes may already be on the keyboard. Press **⌘R** to reload, then review the saved profile in **Backups**.

## What you can configure

| View | Controls |
| --- | --- |
| Keymap | All five layers, dial press and rotation, and raw 16-bit QMK keycodes |
| Lighting | Backlight, sidelights and up to four per-key color slots |
| Macros | Plain ASCII, key presses and delays. Use **Assign to key** to choose a destination. |
| Performance | USB rollover, wireless sleep and a battery saver preset |
| Key tester | An opt-in view of physical switches that stops after 90 seconds or when the window loses focus |
| Cheat sheet | Mac and Windows Fn shortcuts, including remaps from the last read. Press **⌘/** to open it. |
| Backups | Export a draft, review a compatible profile or restore factory tables from a recognized local backup |

See the [user guide](Docs/Usage.md) for macro syntax, lighting behavior and recovery after a failed edit.

## Privacy and backups

The app opens the keyboard’s VIA interface and uses no system-wide key listener. Keyboard data stays on your Mac. Automatic backups live in `~/Library/Application Support/Akko Control/Backups`.

**Keep profiles and firmware backups private.** They are unencrypted. JSON profiles contain the raw macro buffer, so avoid storing secrets in macros or attaching profiles to issues.

## How to flash Custom Firmware 1.0

> [!WARNING]
> **An incompatible image can disable the keyboard.** Use this procedure only on an ANSI 5075B VIA with USB ID `342D:E4D7`, USB revision `0002` and the exact stock backup below. [Akko sells several incompatible variants](https://en.akkogear.com/faq/how-to-recover-a-5075b-via-keyboard-after-flashing-other-wrong-firmware/). Stop if any check fails.

This is an independent firmware release. You build it from your own keyboard’s backup. The repository includes the patch, checksum and test report. No firmware binary is distributed.

### 1. Back up the keyboard

1. [Build and open the packaged app](#build-and-run). Close other VIA clients, disconnect other WB32 devices and connect your keyboard by USB. Press **Fn + U**. Check the USB revision in **Firmware**.
2. Keep a mouse or trackpad and a spare keyboard handy. Entering firmware update mode (DFU) stops typing and can reset settings and wireless pairings. In **Backups**, export your profile before proceeding. Pairings are outside the profile.
3. In **Firmware**, click **Back up settings & prepare**. Keep the same cable and USB port throughout. Click **Enter DFU…** if available, or press **Fn + Right Shift + Esc** on the keyboard.
4. Click **Save firmware backup**. Wait for the app to confirm two matching reads, then choose **Exit DFU**. Once reconnected, review any settings changes. Open **Backups → Show in Finder** and keep a separate, private copy of the 256 KiB file whose timestamped name ends in `Firmware.bin`.

### 2. Build and verify the installer

Install [uv](https://docs.astral.sh/uv/). On Apple silicon, the build script can download the pinned Arm toolchain. On Intel Macs, put Arm GNU 13.3.rel1 on your `PATH`. From the repository root, replace the example path with the full path of the backup you just saved.

```sh
export AKKO_REFERENCE="/path/to/your/original.bin"
shasum -a 256 "$AKKO_REFERENCE"
```

The stock backup must have this exact SHA-256 digest.

```text
862b60b79aec7d8dc56c9dcd18e3c91bab334e64c3d891ad4b64503baa7b28a1
```

In the same terminal, build and verify the installer. This command never writes to the keyboard.

```sh
make custom-firmware
```

Continue only if the checksum prints `OK`. The separate `make firmware` command builds an [unverified QMK experiment](Firmware/README.md#optional-debounce-extension). Its output is incompatible with this procedure.

### 3. Flash and verify

1. In normal USB mode, open **Firmware → Choose .bin…** and select `dist/Firmware/Akko-5075B-VIA-0002-Custom-Firmware-1.0.bin`. Continue only if Akko Control shows **Custom Firmware 1.0 · Hardware tested**.
2. Click **Back up settings & prepare** again and enter DFU on the same USB port. Choose **Review & flash…**, verify the filename, tick the PCB compatibility checkbox, then click **Install firmware**.
3. **Keep the app open and power connected.** The app saves a full **Before flash** backup, checks a second read, verifies each written page and compares the entire flash before restarting the keyboard.
4. After reconnection, check for **Custom Firmware 1.0** in **Firmware**. Use **Review previous settings…** if offered. Review the changes before applying them.

**If verification fails**, stay in DFU with the cable connected and use **Restore backup…** in the same app session. If the keyboard boots but you need to revert, select the full original 256 KiB backup and repeat the update procedure. See [recovery details](Firmware/README.md#recovery).

## Development

- `make test` runs the Swift tests with simulated HID and bootloader transports. Tests that need a local firmware image skip when it is absent.
- `make inspect` reads a connected keyboard and prints a summary without key assignments or macro contents. The packaged executable also accepts `--inspect`.
- `swift build` builds the Swift package alone. Use `make app` for the complete bundle with the WB32 updater.

See [Contributing](CONTRIBUTING.md) for testing and bug reports.

## License

Copyright © 2026 Nadim Kobeissi. The original Akko Control code is licensed under the [GNU General Public License, version 3](LICENSE) (`GPL-3.0-only`). See [third-party notices](THIRD_PARTY.md) for the updater and optional dependencies.
