"""Install the Akko Control extension into an unmodified, pinned Akko QMK checkout."""
import pathlib
import subprocess
import sys

commit = "7adfd652014def093b982fb7f5ffd15a37e11e9a"
if subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() != commit:
    sys.exit("Wrong Akko QMK revision")
board = pathlib.Path("keyboards/akko/5075b/ansi")
def change(file, start, replacement, end=None):
    text = file.read_text()
    if text.count(start) != 1:
        sys.exit(f"Unexpected source in {file}")
    a = text.index(start)
    b = text.index(end, a) if end else a + len(start)
    file.write_text(text[:a] + replacement + text[b:])

# The vendor checkout omits two factory radio test functions. Omit that test mode.
file = board / "ansi.c"
change(file, "        case KC_1: { //", "", "        case KC_ENCW: {")
change(file, "hs_frequency_test = true;", "hs_frequency_test = false;")
change(file, "        uint8_t sleep_timeout : 3;", """        uint8_t sleep_timeout : 3;
        uint8_t debounce_ms : 5;""")
change(file, "confinfo_t confinfo;", """_Static_assert(sizeof(confinfo_t) == sizeof(uint32_t), "keyboard EEPROM must remain 4 bytes");
confinfo_t confinfo;

uint8_t akko_debounce_ms(void) {
    uint8_t ms = confinfo.debounce_ms;
    return (ms && ms <= 20) ? ms : DEBOUNCE;
}

void akko_set_debounce(uint8_t ms) {
    if (ms && ms <= 20 && ms != akko_debounce_ms()) {
        confinfo.debounce_ms = ms;
        eeconfig_confinfo_update();
    }
}""")
change(file, "confinfo.sleep_timeout    = 7;", "confinfo.sleep_timeout    = 7;\n    confinfo.debounce_ms      = DEBOUNCE;")
# Gate the extension on an exact channel, value and versioned cookie.
file = board / "wls/wls.c"
change(file, "void via_custom_value_command_kb(uint8_t *data, uint8_t length) {", """extern uint8_t akko_debounce_ms(void);
extern void akko_set_debounce(uint8_t ms);

void via_custom_value_command_kb(uint8_t *data, uint8_t length) {
    if (length >= 8 && data[1] == id_custom_channel && data[2] == 0xA7) {
        if (data[0] == id_custom_set_value && data[3] == 'A' && data[4] == 'K' &&
            data[5] == 'D' && data[6] == 1 && data[7] >= 1 && data[7] <= 20) {
            akko_set_debounce(data[7]);
        } else if (data[0] != id_custom_get_value) {
            data[0] = id_unhandled;
            return;
        }
        data[3] = 'A';
        data[4] = 'K';
        data[5] = 'D';
        data[6] = 1;
        data[7] = akko_debounce_ms();
        return;
    }""")
file = pathlib.Path("quantum/debounce/sym_defer_g.c")
change(file, "static bool         debouncing = false;", """#ifdef AKKO_CONTROL
extern uint8_t akko_debounce_ms(void);
#else
#    define akko_debounce_ms() DEBOUNCE
#endif
static bool         debouncing = false;""")
change(file, "timer_elapsed_fast(debouncing_time) >= DEBOUNCE", "timer_elapsed_fast(debouncing_time) >= akko_debounce_ms()")
(board / "rules.mk").write_text("VIA_ENABLE = yes\nENCODER_MAP_ENABLE = yes\nOPT_DEFS += -DAKKO_CONTROL\n")
# The fork's timer is local to transport.c and resets when USB is active.
change(board / "ansi.c", "    extern uint32_t suspend_timer;\n    suspend_timer = 0;\n", "")
