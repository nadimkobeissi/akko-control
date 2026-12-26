# Using Akko Control

[Build the app](../README.md#build-and-run), close other VIA clients and connect one ANSI 5075B VIA with a USB data cable. Press **Fn + U** to select USB. The app detects when you plug in the keyboard and reads its configuration. If the connection fails, check the cable and mode, then run `make inspect` from the repository root for a read-only summary.

## Keys and shortcuts

Choose a layer in **Keymap**, click a key, then choose an assignment. The editor starts on the Mac layer. Use the underside switch to select the keyboard’s OS mode. See the [5075B VIA manual](https://en.akkogear.com/files/5075B-VIA.pdf#page=6) for the switch positions.

- Click the dial to edit its press action. Use the arrows in **Assignment** for counterclockwise and clockwise rotation.
- For a raw 16-bit QMK keycode, enter the hexadecimal value in **Hex keycode** and click **Set**.
- Press **⌘/** to open the **Cheat sheet**. It follows the last keymap read in this session and shows factory defaults if you start offline. Its Mac and Windows selector only changes the reference view.
- Tap a wireless shortcut to switch connections or hold it for three seconds to pair. Return to USB mode before editing.

The **Key tester** reads physical switch states before key mapping and rollover. It keeps highlighted positions in memory. System shortcuts remain active. Testing ends when you stop, after 90 seconds or when the window loses focus.

## Lighting and power

In **Lighting**, choose the backlight, sidelights or **Per key**. The preview approximates the colors. Some effects use fixed colors or speeds. For a sidelight effect with a fixed interval, choose a numbered variation to change its timing.

When editing a color slot, select **Display slot** to show the pattern when you apply. Stock firmware reports stored colors but cannot confirm the active slot. [Custom Firmware 1.0](../Firmware/custom/README.md) reports the selected slot, keeps it across restarts and refreshes the active pattern after edits.

In **Performance**, release held keys before changing USB rollover. The setting can revert at restart. **Stage battery saver** sets wireless sleep to one minute and switches off both lighting zones in the draft. Review and apply to send those settings to the keyboard.

Stock firmware does not expose a debounce control. Custom Firmware 1.0 reports fixed per-switch intervals of 5 ms on press and 8 ms on release. The slider requires the separate [QMK extension](../Firmware/README.md#optional-debounce-extension).

## Macros

Choose a macro slot and type plain ASCII or use QMK actions. In this example the keyboard holds Command while typing C, releases Command, waits 100 milliseconds and taps Return.

```text
{down E3}c{up E3}{wait 100}{tap 28}
```

Use hexadecimal keycodes for `down`, `up` and `tap`. Delays use decimal milliseconds from 0 to 9999. Type `{{` for a literal opening brace. Choose **Assign to key** and select a layer and destination. Review the macro and its assignment before applying. The keyboard and backups store macros unencrypted.

## Saving and recovery

**Apply changes** or **⌘S** opens a review. When you confirm, the app reads the device again, rejects stale edits, saves a local profile, sends differences and verifies them. **Discard** only affects your draft.

The app reads changed key, dial, color, sleep, lighting and macro values separately. It retries an acknowledged assignment once if the keyboard still reports the old value. Timeouts and conflicting values stop the edit. The app checks the macro guard byte before editing and the full buffer before reactivation. On Custom Firmware 1.0, it also checks storage receipts for lighting and sleep. A final read checks the whole profile.

If a write fails, some changes may already be on the keyboard. An interrupted macro edit can leave macros disabled. Press **⌘R** to reload, open **Backups**, load a known good profile, review it and apply the changes.

## Backups and factory settings

**Export profile…** saves the current draft. **Import profile…** loads a JSON profile for review. The hardware ID, reported revisions and memory layout must match. Review every imported assignment and macro before applying. **Show in Finder** opens the local backup folder.

If you have the [recognized original firmware backup](../Firmware/5075B-VIA-0002.md), **Factory assignments** can restore keys and dial turns by layer, or all color slots. This uses the normal review and apply process and leaves the installed firmware, macros, sleep and rollover intact.

The **Firmware** view identifies Custom Firmware 1.0 by its live status response. Stock firmware reports zero in the vendor firmware field, so the app displays **Not reported**. See the [firmware guide](../Firmware/README.md) for update and recovery procedures.
