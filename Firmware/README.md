# Firmware and recovery

[Akko Control](../README.md) can configure the keyboard over USB with the existing firmware. For the hardware-tested release, follow the [Custom Firmware 1.0 flashing instructions](../README.md#how-to-flash-custom-firmware-10). The project distributes source, checksums and test reports. Build the installer locally from your own matching backup.

| Project | Input | Result |
| --- | --- | --- |
| [Stock firmware analysis](5075B-VIA-0002.md) | The exact 256 KiB USB revision `0002` backup | Offline checks of the stock routines and factory tables |
| [Custom Firmware 1.0](custom/README.md) | The same backup and the pinned Arm toolchain | An installer with per-switch filtering, wireless release fixes and improved lighting persistence |
| [QMK debounce extension](#optional-debounce-extension) | A pinned revision of Akko’s QMK fork | A separate, unverified `0017` build with an adjustable debounce interval |

The [reference checksums and test reports](../FixedFirmware/) describe specific builds. A matching product name or USB ID alone cannot establish that an image will work on your board. See [Akko’s revision guidance](https://en.akkogear.com/faq/how-to-recover-a-5075b-via-keyboard-after-flashing-other-wrong-firmware/) and [firmware release log](https://en.akkogear.com/firmware-update-log/).

## Updating with Akko Control

**An incompatible image can disable the keyboard.** Custom Firmware 1.0 has been tested on a physical 5075B VIA. Automated updater tests use simulated devices for failures and recovery. For vendor updates, use a raw WB32 `.bin` confirmed for the exact PCB by Akko or the seller. A plausible vector table, a matching USB descriptor and a SHA-256 digest are insufficient to establish compatibility. There is no automatic update or bundled firmware image.

1. With the keyboard working in normal USB mode, open **Firmware**. For an update, choose the verified image while you can still type. Click **Back up settings & prepare**. Keep the same cable and USB port. Entering DFU can clear settings.
2. Disconnect other WB32 devices. If available, **Enter DFU…** requests a software restart after confirmation. The factory **Fn + Right Shift + Esc** shortcut can reset settings. Wireless pairings are outside the profile. **Save firmware backup** checks two independent reads before saving a standalone copy. Choose **Exit DFU** to restart without installing.
3. In DFU, use your mouse or trackpad. Click **Review & flash…**, check the filename and tick the compatibility checkbox, then click **Install firmware**. The app requires one matching WB32 bootloader on the prepared USB port. A change to the bootloader connection cancels the confirmation. The app reads a full 256 KiB backup, checks that the original USB revision matches, and compares a second read before writing. A failed read or read protection stops the operation.
4. Keep power connected. The helper verifies each page and the app reads the entire flash back, including bytes beyond the image. Automatic restart happens only after verification.
5. Keep the app open as the keyboard rejoins the same USB port. After a prepared DFU session, the app compares readable settings with the saved profile. **Review previous settings…** stages any differences for your approval.

## Recovery

- **Write or verification failed.** Keep the app running, the device connected and the bootloader in DFU. Click **Restore backup…**, check the box and click **Restore backup**. This option uses the verified original bytes from the same live DFU session. Disconnecting or quitting ends the session.
- **The keyboard boots but you want to revert.** Select the full 256 KiB stock backup from that keyboard and repeat the update procedure. Check that the app recognizes the original backup. A short image can leave custom code behind. A settings profile cannot restore firmware.
- **The keyboard disconnected or no longer starts.** Keep the full backup and contact Akko or your seller. The app cannot authenticate a board that starts in DFU. A failed boot may require hardware recovery.

## Optional debounce extension

The stock board did not expose a debounce control. [Akko’s pinned QMK source](https://github.com/akkogear/qmk_firmware/blob/7adfd652014def093b982fb7f5ffd15a37e11e9a/keyboards/akko/5075b/ansi/keyboard.json#L9) sets 5 ms at build time. The original USB 0002 dump waits for the millisecond timer to advance once. Custom Firmware 1.0 uses its own read-only status command.

`make firmware` compiles a separate experimental build with no flashing step. It needs Git, [uv](https://docs.astral.sh/uv/) and an Arm embedded GCC toolchain. On Apple silicon it can fetch the checksum-pinned Arm GNU 13.3.rel1 toolchain if missing. The build downloads Akko’s QMK fork into a cache under `.build/experimental`, patches a fresh worktree, and writes `5075B-ANSI-UNVERIFIED.bin` in that cache. The vendor fork and changes to it are subject to its GPL license. Keep the source, commit and overlay with any experimental builds.

The overlay adds a persistent 1–20 ms global symmetric debounce interval, defaulting to 5 ms. VIA channel 0 value `0xA7` must respond with the four bytes `41 4B 44 01` and an in-range value. The app sends a debounce write only after that check. The overlay also enables VIA and encoder mapping, omits unavailable factory RF tests and removes a reference to a private transport timer.

**Do not treat this build as an official update.** Its USB revision is `0x0017` and its macro storage and custom keycodes differ from the observed `0x0002` board. Compatibility is unverified. The application build never selects or installs this image.
