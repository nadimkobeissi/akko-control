# Custom Firmware 1.0

**Tested on a physical Akko 5075B VIA (ANSI, USB revision `0002`).** This independent release modifies one specific stock controller image. Build it from a matching backup of your own board. No controller images are distributed here.

[Flashing and recovery](../../README.md#how-to-flash-custom-firmware-10) · [Installer checksum](../../FixedFirmware/Akko-5075B-VIA-0002-Custom-Firmware-1.0.bin.sha256) · [Changes and test report](../../FixedFirmware/Akko-5075B-VIA-0002-Custom-Firmware-1.0.json)

The hardware test applies to the exact release image identified below. The timing traces, message counts and failure scenarios in this document come from automated tests in ARM emulation and a simulated USB updater.

## Lighting, color slots and wireless idle

**Lighting.** The vendor compositor at `3BA0` draws 83 main LEDs and 22 sidelights with a shared engine. VIA could turn both effects off while the main enable bit remained set. Sleep saved that stale bit at `29C0` and wake turned the LEDs back on. Boot also made a power decision before loading the saved flag. The new firmware loads the settings first, keeps PA8 and the engine enabled only for active zones, and blanks the main LEDs when only the sides are enabled. The ordinary Fn+L shortcut still works. Existing mismatches are reconciled in RAM without writing settings on boot.

**Color slots.** A VIA color write updated the stored bank without refreshing the renderer’s copy. The new firmware reloads the active copy after edits and leaves an in-progress onboard recording alone. Saving the backlight while displaying effect 45 now saves the selected slot. Akko Control 1.3 reads the selected slot and verifies the result before saving.

**Wireless idle.** At `5140` the controller normally repeats a pair of status messages after just over one second. After five idle seconds the controller spaces these pairs ten seconds apart while connected on battery, with charge above 15%, no held keys and no pending reports. On USB, cable power, low or unknown charge, link loss and renewed activity it uses the original cadence. The independent three-second link query, power transitions, key report scheduling, retries and sleep deadlines stay in place. The radio module and receiver have separate firmware.

For each Bluetooth profile and the receiver, a 120-second idle run at 50 ms service intervals queued **73 controller-to-radio messages versus 271 originally**. This measures the local queue. Actual over-the-air traffic, power consumption, and battery life require hardware measurements. The default wireless sleep setting is still two minutes. Akko Control’s optional **Stage battery saver** prepares one minute and both lighting zones off for review.

**App protocol.** VIA GET `08 00 A8` returns `41 4B 52 03 05 08` in bytes 3–8, followed by the zero-based slot and recording flag. The byte `03` identifies the status packet format. The 5 and 8 are per-switch debounce times in milliseconds. Custom Firmware 1.0 returns `AC` in byte 2 of a lighting SAVE or byte 4 of a sleep SET when the controller’s stored configuration reads back correctly. These checks cover the settings mirror. The integration test additionally reopens the simulated SPI journal after reboots. All changes to the controller image are built from the pinned original.

## Switches, key releases and rollover

- Each switch must remain stable for **5 ms on press and 8 ms on release**, measured in firmware timer ticks. Contact chatter restarts only that switch's wait. This affects all 90 positions in the scan matrix. Some positions are physically unused. Turning the dial follows a separate path.
- Compared with the one-tick global filter, a clean press normally adds about 4 ms and a clean release about 7 ms before transport scheduling. Pulses shorter than the press threshold can be ignored. Gaps shorter than the release threshold can merge repeated taps. A worn switch can still chatter longer than either threshold.
- Bluetooth and the receiver now handle releases filtered during link loss, repeated key codes, rollover changes, missed transmit windows and several ways a release could be lost. USB also clears held reports across a switch to wireless.
- Rollover changes requested over VIA take effect after held USB keys are released. For immediate readback, release all keys before applying that setting. The existing RAM-only setting can still revert at restart.
- Brightness readings can change by one VIA unit. A saved level now selects the same physical step when restored.

The debounce thresholds are fixed. The separate experimental QMK slider extension is absent. The USB identity and vendor firmware field are unchanged. Akko Control recognizes Custom Firmware 1.0 by its live status response. Verify the complete installed image by comparing a full flash read with the SHA-256 below.

## Evidence for the reported symptoms

**Double typing.** In a synthetic contact trace, a switch is closed at milliseconds 1–2 and 5–20. With the original scanner, USB and 2.4 GHz reports show down at 2, up at 4, down at 6 and up at 22. Custom Firmware 1.0 produces one press, down at 10 and up at 29. The Bluetooth scheduler coalesces this trace into one press with either image. The test did not measure the contacts on the physical board.

**A key stops responding.** Hold A, press N, release A, lose the wireless link, release N, reconnect, then tap N six times. The stock input gate discards the offline release. The next press fills an earlier empty slot before checking later slots, and release clears only one copy. N stays in the outgoing report across all six taps. Custom Firmware 1.0 clears the pending release, prevents duplicates and sends distinct press/release pairs. The emulator repeated the test for all 74 distinct ordinary key codes on the base layer in BT1, BT2, BT3 and receiver mode. N is one example. This reproduces a plausible failure mechanism, without proving that the board's observed sleep problem has only this cause.

## Audit and fixes

Offsets are hexadecimal file offsets from the original application at `0x08000000`. The manifest lists the individual changed sites. The table groups them by behavior.

| Area | Original behavior observed in code or emulation | Custom Firmware 1.0 |
| --- | --- | --- |
| Scan and debounce, `7E3E` and `7E9C` | A single timing window restarts on any switch change. One tick of quiet is enough. | Independent contact timers and pending masks cancel a bouncing edge, handle timer wrap and reset on matrix reinitialization. |
| Wireless keys, `56E4`, `6450` and `1157C` | A filtered key-up can strand a usage. Empty slots can hide duplicates. A rollover change can leave an overflow bit set. | Preserve press filtering, reconcile releases, check all slots and the overflow bitmap, then clear every copy on release. |
| Input gates, `3AD4` and `6450` | A held USB key can miss its release when one of the two vendor input gates becomes active. | Allow ordinary key, modifier and control releases through the normal USB action path. |
| Power decisions, `2448` and `3F20` | The count saturates at four. Holding five and releasing four admits idle with one still down. Macro releases also decrement the count despite the press being consumed earlier. | Count up to 90, ignore unmatched macro releases, and check raw and cooked matrices before ordinary idle. Explicit power transitions remain available. |
| Layer and keymap changes, `643A` and `6A08` | The firmware remembers the layer but looks the assignment up again on release. Remapping a held N to A leaves N pressed. Fn can remain active after matrix reset. | Remember the pressed code for each switch and dial direction. Clear momentary layers introduced by the held keys on matrix reset. Preserve independently selected layers. |
| Rollover, `30A8` and `7450` | A mid-press format change reinterprets the same buffer as a different USB report. The old endpoint never gets the release. | Finish the old report, restore the internal modifier layout and then apply the requested format. |
| Mode switching, `24D6` | USB has already stopped when normal cleanup chooses which host state to clear. Shift+N can accompany the next A after a wireless round trip. | Clear the stopped USB driver's local reports, modifiers and pointer state before continuing the vendor cleanup. |
| Wireless transmit windows, `111B2` and `1160E` | A fast press and release, or release and re-press immediately after reconnect, can merge before the next scheduled send. | Keep the last enqueued state and queue an intervening transition before it disappears, subject to space in the ring. |
| Queue pressure, `10D12`, `11660` and `11872–118D2` | A full 39-entry queue can consume the pending change without saving the report. | Retain pending keyboard, overflow, consumer, system and button state until copied. Relative movement is never replayed on retry. |
| Radio timeout, `111FA` and `1109C` | After 51 unanswered attempts a final neutral keyboard report disappears permanently. | Keep the retry limit. On the next confirmed connection, requeue a lost neutral state only if that report is still clear. Never replay a lost press or mode command. |
| Radio timers, `111DE`, `114C6` and `114FE` | Across the 32-bit wrap the elapsed-time calculation loses one tick. | Use unsigned modular subtraction for the timeout and both scheduling paths. |
| Media and system keys, `2D04–2D22`, `683E–684A` and `11674` | Releasing a superseded control can cancel a different one that is still held. | Check which usage is active before clearing single-usage reports. This keeps the vendor's most-recent-control behavior. |
| Lighting, `C976`, `CA4E` and `CA9E` | Reading and restoring brightness dims many levels. The main matrix setter maps 255 to 103 despite a maximum of 104. | Return the smallest VIA value that restores each level. Use 255 as the matrix scaling divisor. The physical limits stay 104 for the matrix and 150 for the sides. |

### What the audit covers

The builder checks the complete 256 KiB dump and verifies that all differences fall in the listed blocks. It preserves the vector table, factory layouts and descriptors. The added Thumb code occupies 3,732 bytes from `0x14000` in the original zero-filled region. Startup and the allocator reserve 416 bytes from `0x200042F0` through `0x2000448F`. The new state uses 402 bytes. Existing RAM addresses stay fixed. The original bootloader-entry and factory reset paths remain intact.

The 41 automated test groups include original and patched code, the stock GPIO scanner supplied with simulated pin levels, full key-record dispatch, USB endpoint framing, the radio task through its UART boundary, and VIA configuration. The emulator executed all 41 modified instruction sites in the original code region. It also checked the extra startup RAM and heap boundary. Exercise of a site does not establish coverage of every branch or every original instruction.

Separate checks cover all five layers, ten dial assignments, four per-key color banks, 16 macro slots, eight sleep selections, both USB formats, three Bluetooth profiles and the receiver. The stock settings journal runs on simulated external SPI storage through a restart, compaction and rollback. The randomized checks compare 3,200 irregular scan samples against an independent debounce model and 4,800 overlapping wireless events against simulated host state.

**Limits of emulation.** The automated tests cannot establish real interrupt timing, stack and heap headroom under full load, battery life, switch wear, electrical faults, LED output, pairing or radio delivery. The dump does not contain the separate radio module or receiver firmware. Queue insertion does not prove delivery to the computer. Sustained congestion or a disconnected host can still lose events. Peripheral drivers, power circuitry and the RTOS were only exercised to the extent described above.

## Identification and recovery

| File | Size | SHA-256 |
| --- | ---: | --- |
| Original, required to build | 262,144 bytes | `862b60b79aec7d8dc56c9dcd18e3c91bab334e64c3d891ad4b64503baa7b28a1` |
| Custom Firmware 1.0 installer | 85,760 bytes | `ab40a45401607538a51e90121f2e3870b101f1afb7761595b7e953c1023f35e2` |
| Expected full readback after installation | 262,144 bytes | `15fbe3f462b02fb54949e050eff08742a127805bfee46cbcdbfc409969c89ef9` |

The locally built Custom Firmware 1.0 installer includes the first 335 complete 256-byte pages. The remaining 176,384 bytes of this particular dump are zero and stay untouched. Keep the original full backup for recovery.

The board identifies as `342D:E4D7` with USB device revision `0002`. [Akko describes several 5075B VIA variants](https://en.akkogear.com/faq/how-to-recover-a-5075b-via-keyboard-after-flashing-other-wrong-firmware/). A shared product name or USB descriptor alone cannot establish compatibility. The builder rejects any other stock input. The app compares two full controller reads and requires a recognized original or Custom Firmware 1.0 image before writing the release.

Follow the [flashing instructions](../../README.md#how-to-flash-custom-firmware-10) and keep the original 256 KiB backup. If verification fails, use [same-session recovery](../README.md#recovery).

### Checks after installation

1. Reconnect in USB mode and confirm that **Firmware** shows **Custom Firmware 1.0**. Review any settings changes before applying a saved profile.
2. Test USB, the receiver and each Bluetooth profile you use. Try fast repeated letters, a five-key chord with four keys released, and holding Shift+N while changing modes. Check that the first tap after reconnect registers once and all modifiers release.
3. Repeat sleep and wake cycles. Check Fn and dial behavior, saved layers, macros, lighting levels and pairing after a cold restart.

## Reproduce locally

Use macOS with Xcode and [uv](https://docs.astral.sh/uv/). The builder checks the full original backup against the SHA-256 above. Keep the backup outside the repository. The scripts build and simulate offline once the dependencies are cached. They never access a physical keyboard.

From the repository root, set `AKKO_REFERENCE` to the absolute path of your own original backup. The `make custom-firmware` target builds the patch and compares the installer with the published checksum. The simulator then exercises the updater and the VIA client.

```sh
export AKKO_REFERENCE="/path/to/original.bin"
make custom-firmware
Firmware/custom/simulate.sh
```

The builder uses Arm GNU 13.3.rel1, Capstone 5.0.9 and Unicorn 2.1.4. On Apple silicon it can download and checksum the Arm toolchain. On other Macs, put that toolchain on your `PATH`. The installer, generated checksum and test report go to `dist/Firmware/`. The ELF, disassembly, map, stack-usage report and full expected readback go to `.build/custom/`.

The Swift simulation exercises the app's firmware validator and updater with an in-memory USB transport. It checks upgrades from stock, rollback, source mismatch, corrupted flash and same-session recovery. A second simulation feeds the Swift VIA client into emulated ARM handlers. It tests every lighting effect in Custom Firmware 1.0 across simulated restarts.
