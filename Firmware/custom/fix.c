/* Akko 5075B VIA, USB revision 0002. Offsets apply only to the pinned image.
 * The stock drivers handle all I/O, including explicit VIA saves. */
#include <stdbool.h>
#include <stdint.h>

enum { ROWS = 6, COLS = 15, PRESS_MS = 5, RELEASE_MS = 8 };
enum { SLOTS = 6, BITMAP_BYTES = 14, SEND_SLOTS = 1, SEND_BITMAP = 2 };
enum { SEND_MEDIA = 4, SEND_SYSTEM = 8, SEND_BUTTONS = 16 };
#define BYTE(x) (*(volatile uint8_t *)(uintptr_t)(x))
#define HALF(x) (*(volatile uint16_t *)(uintptr_t)(x))
#define MEDIA      HALF(0x200030ac)
#define SYSTEM     BYTE(0x20003e5c)
#define MOUSE      ((volatile uint8_t *)0x200030b8u)
#define USB_MEDIA  HALF(0x20002d40)
#define USB_SYSTEM HALF(0x20002d42)
#define MEDIA_MAP  ((const uint16_t *)0x08012e30u)
#define MODE       BYTE(0x20003e60)
#define READY      BYTE(0x20000c7d)
#define DIRTY      BYTE(0x200030ae)
#define MODIFIERS  BYTE(0x200030b0)
#define KEYS       ((volatile uint8_t *)0x200030b2u)
#define BITMAP     ((volatile uint8_t *)0x200030bdu)
#define HELD       (*(volatile uint32_t *)0x20001358u)
#define RAW        ((const volatile uint16_t *)0x20003ec0u)
#define COOKED     ((const volatile uint16_t *)0x20003eccu)
#define CONFIG     BYTE(0x20003ebe)
#define USB_LAST   ((volatile uint8_t *)0x200014d6u)
#define USB_IDLE   ((volatile uint8_t *)0x20002eadu)
#define USB_NOW    (*(volatile uint8_t *volatile *)0x20001040u)
#define STOCK(addr, type) ((type)(uintptr_t)((addr) | 1u))
typedef uint32_t (*noargs)(void);
typedef uint32_t (*process_fn)(uint32_t, const uint8_t *);
#define millis          STOCK(0x0800dccc, noargs)
#define process_record  STOCK(0x08003f10, process_fn)
#define queue_slots     STOCK(0x08010ce4, noargs)
#define queue_bitmap    STOCK(0x08010cf4, noargs)
typedef void (*usb_fn)(uint8_t *);
#define send_usb        STOCK(0x0800d9b4, usb_fn)
typedef void (*control_fn)(uint32_t);
typedef uint32_t (*queue_fn)(unsigned, const volatile void *, unsigned);
#define usb_media       STOCK(0x0800da30, control_fn)
#define usb_system      STOCK(0x0800d9f8, control_fn)
#define queue_packet    STOCK(0x08010c64, queue_fn)
#define drop_packet     STOCK(0x08010c1c, noargs)
#define IN_FLIGHT       ((const volatile uint8_t *)0x200038b8u)
typedef unsigned (*lookup_fn)(const uint8_t *, unsigned);
typedef unsigned (*action_fn)(unsigned, unsigned);
#define lookup_code     STOCK(0x080063bc, lookup_fn)
#define lookup_action   STOCK(0x08006d7c, action_fn)
#define code_to_action  STOCK(0x08007864, uint32_t (*)(uint32_t))
#define LAYERS          BYTE(0x20001446)
#define BYPASS_CACHE    BYTE(0x20001441)
#define clear_mouse     STOCK(0x08008858, void (*)(void))
#define clear_transport STOCK(0x080023b4, void (*)(void))

struct timers {
    uint16_t since[ROWS][COLS];
    uint16_t down[ROWS*COLS + 2];
    uint16_t waiting[ROWS];
    uint8_t momentary;
    bool busy;
    volatile uint8_t pending_rollover;
    volatile bool usb_in_flight;
    uint8_t sent_slots[SLOTS], sent_bitmap[BITMAP_BYTES], sent_modifiers;
    volatile uint8_t lost;
};
static struct timers state;
_Static_assert(sizeof(state) <= 416, "state overlaps the relocated heap");

/* The keyboard and radio tasks share these report bytes. Match the RTOS's
 * BASEPRI ceiling, preserving any stricter mask on entry. No waits in here. */
static inline uint32_t lock_reports(void) {
    uint32_t prev;
    __asm__ volatile ("mrs %0, basepri\n\tmsr basepri_max, %1\n\tdsb\n\tisb"
                      : "=&r"(prev) : "r"(0x30u) : "memory");
    return prev;
}
static inline void unlock_reports(uint32_t prev) {
    __asm__ volatile ("dmb\n\tmsr basepri, %0\n\tisb" :: "r"(prev) : "memory");
}

/* Preserve the explicit power transitions at 0x2454 and 0x245c. For normal
 * idle detection the event counter alone also misses a press in debounce. */
uint32_t matrix_idle(void) {
    if (HELD) return 0;
    for (unsigned r = 0; r < ROWS; ++r)
        if (RAW[r] || COOKED[r]) return 0;
    return 1;
}

/* 0x50f4 repeats two control messages on a one-second timer. Leave the
 * separate three-second link query, edge-triggered status changes, radio
 * task, pairing, wakeup, report and retry paths at their original rates. */
uint32_t status_elapsed(uint32_t previous) {
    uint32_t now = millis(), elapsed = now - previous;
    if (elapsed <= 1000 || elapsed >= 10000) return elapsed;
    uint8_t mode = MODE, battery = BYTE(0x20000c83);
    if (!((mode >= 1 && mode <= 3) || mode == 6) ||
        (BYTE(0x20003e63) & 1) || !READY || !BYTE(0x20000c82) ||
        battery <= 15 || battery > 100 || DIRTY || HELD ||
        now - *(volatile uint32_t *)0x20000cac < 5000) return elapsed;
    return 0;
}

/* PA8 feeds both zones. The shared matrix engine must also run for
 * sidelights alone. The compositor at 0x3ba0 masks the 83 main LEDs
 * using an independent bit in the keyboard settings word. */
#define MAIN_FLAGS BYTE(0x20003eb8)
#define BANK_FLAGS BYTE(0x20003eb9)
#define BANK       BYTE(0x20000d4d)
#define RECORDING  BYTE(0x20000d4c)
#define ENGINE     BYTE(0x20003ee0)
#define SIDE       BYTE(0x20003ed8)
#define enable_engine  STOCK(0x0800c354, void (*)(void))
#define disable_engine STOCK(0x0800c388, void (*)(void))
#define load_settings  STOCK(0x0800540c, noargs)
#define save_settings  STOCK(0x080053c4, void (*)(void))
typedef void (*via_fn)(uint8_t *, unsigned);
#define vendor_custom  STOCK(0x0800cb04, via_fn)
#define load_bank      STOCK(0x08004a40, control_fn)
typedef void (*read_fn)(void *, unsigned, unsigned);
#define read_storage   STOCK(0x08008b50, read_fn)

static void sync_lights(void) {
    bool on = (MAIN_FLAGS | SIDE) & 1;
    if (on) enable_engine();
    else disable_engine();
    *(volatile uint32_t *)0x40000018 = on ? 1u << 8 : 1u << 24;
}

/* Also handle stock profiles saved with the matrix disabled but the
 * main flag still on. No write on boot, polling, or sleep. */
uint32_t main_enabled(void) {
    if (!(ENGINE & 3)) MAIN_FLAGS &= ~1u;
    return MAIN_FLAGS & 1;
}

void start_lights(void) {
    load_settings();
    main_enabled();
    sync_lights();
}

static bool saved(unsigned address, const volatile uint8_t *live, unsigned count) {
    uint8_t bytes[6];
    read_storage(bytes, address, count);
    for (unsigned i = 0; i < count; ++i)
        if (bytes[i] != live[i]) return false;
    return true;
}

void via_custom(uint8_t *p, unsigned length) {
    if (length != 32) {
        vendor_custom(p, length);
        return;
    }
    unsigned cmd = p[0], channel = p[1], field = p[2];
    if (cmd == 8 && channel == 0 && field == 0xa8) {
        /* Status format 3 identifies the tested Custom Firmware 1.0 image. */
        p[3] = 'A'; p[4] = 'K'; p[5] = 'R'; p[6] = 3;
        p[7] = PRESS_MS; p[8] = RELEASE_MS; p[9] = BANK; p[10] = RECORDING;
        return;
    }
    vendor_custom(p, length);
    if (cmd == 7 && channel == 0 && field == 1) {
        uint32_t stored = STOCK(0x080075a0, noargs)();
        p[4] = ((stored >> 25) & 7) == p[3] ? 0xac : 0;
    }
    /* VIA writes to storage alone. Reload the compositor's private copy
     * when editing the selected bank, except during onboard recording. */
    if (cmd == 7 && channel == 0 && !RECORDING && BANK < 4 &&
        ((field == 3 && p[3] == BANK) || field == 4)) load_bank(BANK);
    if (p[0] != cmd || (channel != 3 && channel != 2)) return;
    if (cmd == 7 && field == 2) {
        if (channel == 3)
            MAIN_FLAGS = (MAIN_FLAGS & ~1u) | !!(ENGINE & 3);
        sync_lights();
    } else if (cmd == 8 && channel == 3 && field == 2 && !(MAIN_FLAGS & 1)) {
        p[3] = 0;
    } else if (cmd == 9) {
        /* Standard SAVE still works. Return a receipt only after the
         * vendor's storage readback agrees with the active settings. */
        bool ok;
        if (channel == 3) {
            if ((MAIN_FLAGS & 1) && (ENGINE >> 2) == 45 && BANK < 4)
                BANK_FLAGS = (BANK_FLAGS & 0xf0) | BANK;
            save_settings();
            ok = saved(0x1c, &ENGINE, 6) && saved(0x2f2, &MAIN_FLAGS, 4);
        } else {
            ok = saved(8, &SIDE, 4);
        }
        p[2] = ok ? 0xac : 0;
    }
}

/* The vendor caches the source layer but looks the key up again at
 * release. Preserve the pressed code across live VIA edits. The dial
 * directions use the two synthetic rows 0xfc and 0xfd. */
static uint16_t *position(unsigned row, unsigned col) {
    if (BYPASS_CACHE) return 0;
    if (row < ROWS && col < COLS) return &state.down[row*COLS+col];
    if ((row == 0xfc || row == 0xfd) && !col)
        return &state.down[ROWS*COLS + (row - 0xfc)];
    return 0;
}

uint32_t key_for_record(const uint8_t *record, unsigned update) {
    uint16_t *slot = position(record[1], record[0]);
    if (!slot) return lookup_code(record,update);
    bool down = record[2] != 0;
    unsigned code = (!down && *slot) ? *slot : lookup_code(record,update);
    if (down) *slot = code;
    if (code >= 0x5220 && code <= 0x5224) {
        unsigned bit = 1u << (code - 0x5220);
        if (!down) state.momentary &= ~bit;
        else if (!(LAYERS & bit)) state.momentary |= bit;
    }
    return code;
}

uint32_t action_for_record(unsigned down, unsigned keypos) {
    if (!down) {
        uint16_t *slot = position((keypos >> 8) & 255, keypos & 255);
        if (slot && *slot) {
            unsigned code = *slot;
            *slot = 0;
            return code_to_action(code);
        }
    }
    return lookup_action(down,keypos);
}

/* VIA 0x21 selects two different interpretations of the same 32-byte USB
 * buffer. Wait for key-up in the old encoding before changing its meaning.
 * The host driver's NKRO prefix is transport framing, not a held key. */
static void apply_rollover(void) {
    uint8_t request = state.pending_rollover;
    if (!request || state.usb_in_flight) return;
    if (!MODE) {
        volatile uint8_t *live = USB_NOW;
        if (USB_LAST[0] || live[0]) return;
        for (unsigned i = 2; i < 32; ++i)
            if (USB_LAST[i] || live[i]) return;
    }
    CONFIG = (CONFIG & 0x7f) | (request & 0x80);
    state.pending_rollover = 0;
}

void set_rollover(unsigned enabled) {
    uint32_t mask = lock_reports();
    uint8_t bit = enabled ? 0x80 : 0;
    state.pending_rollover = ((CONFIG & 0x80) == bit) ? 0 : (bit | 1);
    apply_rollover();
    unlock_reports(mask);
}

void send_and_set_rollover(uint8_t *report) {
    state.usb_in_flight = true;
    uint8_t modifiers = report[0];
    send_usb(report);
    uint32_t mask = lock_reports();
    /* The synchronous driver writes the report ID and modifiers in-place.
     * Restore the internal layout before the next change comparison. */
    report[0] = modifiers;
    report[1] = 0;
    state.usb_in_flight = false;
    apply_rollover();
    unlock_reports(mask);
}

/* USB shutdown sets the device state to stopped before the vendor asks
 * clear_transport() to clear the active host. That path now selects the
 * radio instead. Discard local USB state without waiting on a stopped
 * endpoint, then preserve the original transport cleanup. */
void clear_on_switch(void) {
    if (!MODE && BYTE(0x2000429c) == 1) {
        uint32_t mask = lock_reports();
        volatile uint8_t *live = USB_NOW;
        BYTE(0x200014f7) = 0;  /* one-shot modifiers */
        BYTE(0x200014f8) = 0;
        BYTE(0x200014f9) = 0;
        USB_MEDIA = 0;
        USB_SYSTEM = 0;
        for (unsigned i = 0; i < 32; ++i) {
            live[i] = 0;
            USB_LAST[i] = 0;
            USB_IDLE[i] = 0;
        }
        apply_rollover();
        unlock_reports(mask);
        clear_mouse();
    }
    clear_transport();
}

/* These reports each represent one usage. Releasing a superseded key
 * must not release its replacement, e.g. Volume Up then Volume Down. */
void usb_action(unsigned value, unsigned action) {
    unsigned usage = action & 0x3ff;
    if (action & 0x400) {
        if (value || USB_MEDIA == usage) usb_media(value);
    } else {
        if (value || USB_SYSTEM == usage) usb_system(value);
    }
}

void usb_release_keycode(unsigned code) {
    if (code >= 0xa8 && code <= 0xc2) {
        if (USB_MEDIA == MEDIA_MAP[code-0xa8]) usb_media(0);
    } else if (USB_SYSTEM == code-0x24) usb_system(0);
}

/* Preserve the immediate transmission path for media keys, system keys
 * and mouse buttons. Retry the latest state, never relative motion. */
uint32_t queue_control(unsigned id, const volatile void *data, unsigned size) {
    unsigned flag = id == 3 ? SEND_MEDIA : id == 4 ? SEND_SYSTEM : SEND_BUTTONS;
    uint32_t mask = lock_reports();
    uint32_t sent = queue_packet(id, data, size);
    if (sent) DIRTY &= ~flag;
    else DIRTY |= flag;
    unlock_reports(mask);
    return sent;
}

void update_media(unsigned code, unsigned down) {
    uint32_t mask = lock_reports();
    unsigned usage = MEDIA_MAP[code - 0xa8];
    if (down || MEDIA == usage) {
        MEDIA = down ? usage : 0;
        queue_control(3, &MEDIA, 2);
    }
    unlock_reports(mask);
}

/* Called after the original raw and cooked matrices have both been reset.
 * This path runs at boot and on one of the vendor's wake paths. */
void reset_matrix(uint32_t rows) {
    (void)rows;
    state.busy = false;
    if (state.momentary) LAYERS &= ~state.momentary;
    state.momentary = 0;
    for (unsigned i = 0; i < ROWS*COLS+2; ++i) state.down[i] = 0;
    for (unsigned r = 0; r < ROWS; ++r) state.waiting[r] = 0;

    if (!MODE) return;
    uint32_t mask = lock_reports();
    uint8_t flags = 0;
    if (MODIFIERS) {
        MODIFIERS = 0;
        flags |= SEND_SLOTS;
    }
    for (unsigned i = 0; i < SLOTS; ++i) {
        if (KEYS[i]) {
            KEYS[i] = 0;
            flags |= SEND_SLOTS;
        }
    }
    for (unsigned i = 0; i < BITMAP_BYTES; ++i) {
        if (BITMAP[i]) {
            BITMAP[i] = 0;
            flags |= SEND_BITMAP;
        }
    }
    if (MEDIA) { MEDIA = 0; flags |= SEND_MEDIA; }
    if (SYSTEM) { SYSTEM = 0; flags |= SEND_SYSTEM; }
    if (MOUSE[0]) { MOUSE[0] = 0; flags |= SEND_BUTTONS; }
    if (flags) DIRTY |= flags;
    unlock_reports(mask);
}

/* The scanner calls this every scan even if no switch changed. A switch
 * returning to the cooked state cancels its own pending edge immediately. */
uint32_t debounce_keys(const uint16_t *raw, uint16_t *cooked, uint32_t rows, uint32_t changed) {
    if (rows != ROWS || (!changed && !state.busy)) return 0;
    /* A pending edge lasts 5 or 8 ms. Subtract modulo 65536, including
     * when the counter crosses zero between successive scans. */
    const uint16_t now = millis();
    bool emitted = false;
    uint16_t pending = 0;
    for (unsigned r = 0; r < ROWS; ++r) {
        uint16_t diff = (raw[r] ^ cooked[r]) & 0x7fff;
        uint16_t bits = diff;
        while (bits) {
            unsigned c = __builtin_ctz((unsigned)bits);
            uint16_t bit = 1u << c;
            bits &= bits - 1;
            if (!(state.waiting[r] & bit)) {
                state.since[r][c] = now;
            } else if ((uint16_t)(now - state.since[r][c]) >= ((raw[r] & bit) ? PRESS_MS : RELEASE_MS)) {
                cooked[r] ^= bit;
                diff &= ~bit;
                emitted = true;
            }
        }
        pending |= diff;
        state.waiting[r] = diff;
    }
    state.busy = pending != 0;
    return emitted;
}

static void submit(uint8_t kind, noargs enqueue, bool immediate);

/* Preserve an intervening edge of this same key when two transitions
 * fall between scheduled sends. Only copy a packet if a previous change
 * would be undone before the radio task can observe it. */
static void before_press(unsigned code) {
    if (!READY || !(DIRTY & (SEND_SLOTS|SEND_BITMAP))) return;
    if (DIRTY & SEND_SLOTS) {
        for (unsigned i = 0; i < SLOTS; ++i) {
            if (state.sent_slots[i] == code) {
                submit(SEND_SLOTS,queue_slots,false);
                break;
            }
        }
    }
    if ((DIRTY & SEND_BITMAP) && code < BITMAP_BYTES * 8 &&
        (state.sent_bitmap[code >> 3] & (1u << (code & 7))))
        submit(SEND_BITMAP,queue_bitmap,false);
}

/* Return the changed report types. Clear every occurrence even if the
 * key was first pressed when the rollover setting was different. */
static uint8_t remove_usage(unsigned code) {
    uint8_t flags = 0;
    for (unsigned i = 0; i < SLOTS; ++i) {
        if (KEYS[i] == code) {
            if (READY && (DIRTY & SEND_SLOTS) && state.sent_slots[i] != code)
                submit(SEND_SLOTS,queue_slots,false);
            KEYS[i] = 0;
            flags |= SEND_SLOTS;
        }
    }
    if (code < BITMAP_BYTES * 8) {
        uint8_t bit = 1u << (code & 7);
        if (BITMAP[code >> 3] & bit) {
            if (READY && (DIRTY & SEND_BITMAP) && !(state.sent_bitmap[code >> 3] & bit))
                submit(SEND_BITMAP,queue_bitmap,false);
            BITMAP[code >> 3] &= ~bit;
            flags |= SEND_BITMAP;
        }
    }
    return flags;
}

static uint8_t insert_usage(unsigned code, unsigned nkro) {
    unsigned empty = SLOTS;
    for (unsigned i = 0; i < SLOTS; ++i) {
        uint8_t entry = KEYS[i];
        if (entry == code) return 0;
        if (entry == 0 && empty == SLOTS) empty = i;
    }
    uint8_t bit = 1u << (code & 7);
    if (code < BITMAP_BYTES * 8 && (BITMAP[code >> 3] & bit)) return 0;
    before_press(code);
    if (empty < SLOTS) {
        KEYS[empty] = code;
        return SEND_SLOTS;
    }
    if (nkro && code < BITMAP_BYTES * 8) {
        BITMAP[code >> 3] |= bit;
        return SEND_BITMAP;
    }
    return 0;
}

/* Only the stock normal-usage case (0x04..0xa4) enters this function.
 * The existing system handler remains in place. */
void update_usage(uint32_t code, uint32_t pressed, uint32_t nkro) {
    uint32_t mask = lock_reports();
    uint8_t flags = pressed ? insert_usage(code, nkro) : remove_usage(code);
    if (flags) DIRTY |= flags;
    unlock_reports(mask);
}

void update_modifier(unsigned code, unsigned down, unsigned gui_lock) {
    if (down && gui_lock && code == 0xe3) return;
    uint32_t mask = lock_reports();
    uint8_t bit = 1u << (code - 0xe0);
    uint8_t old = MODIFIERS;
    uint8_t next = down ? (old | bit) : (old & ~bit);
    if (next != old) {
        if (READY && (DIRTY & SEND_SLOTS) && ((state.sent_modifiers ^ old) & bit))
            submit(SEND_SLOTS,queue_slots,false);
        MODIFIERS = next;
        DIRTY |= SEND_SLOTS;
    }
    unlock_reports(mask);
}

/* Preserve the board's filtering of presses during sleep or link loss.
 * A consumed key-up must still release anything left in the radio cache.
 * A second release of an already cleared usage has no effect. */
uint32_t process_with_release(uint32_t code, const uint8_t *record) {
    const bool release = record[2] == 0;
    /* The macro processor at 0xc93a consumes macro presses before the
     * counter at 0x3f10. A macro release must not subtract another key. */
    bool macro_up = release && code >= 0x7700 && code <= 0x777f;
    uint32_t result = macro_up ? 0 : process_record(code, record);
    if (release && !result && !MODE && (BYTE(0x20001350) || BYTE(0x20001351))) {
        /* Permit QMK's normal key-up in the two vendor input gates.
         * Keep all presses, macros and power/layer actions filtered. */
        if ((code >= 4 && code <= 0xc2) || (code >= 0xe0 && code <= 0xe7)) return 1;
    }
    if (release && !result) {
        uint16_t *slot = position(record[1], record[0]);
        if (slot) *slot = 0;
    }
    if (release && !result && MODE) {
        if (code >= 4 && code <= 0xa4) {
            update_usage(code, 0, 0);
        } else if (code >= 0xa8 && code <= 0xc2) {
            update_media(code, 0);
        } else if (code >= 0xa5 && code <= 0xa7) {
            uint32_t mask = lock_reports();
            unsigned bit = 1u << (code - 0xa5);
            if (SYSTEM & bit) {
                SYSTEM &= ~bit;
                DIRTY |= SEND_SYSTEM;
            }
            unlock_reports(mask);
        } else if (code >= 0xe0 && code <= 0xe7) {
            update_modifier(code, 0, 0);
        }
    }
    return result;
}

/* The stock enqueue routines synchronously copy the report into a ring.
 * They return zero if no slot is free. Preserve dirty state until accepted. */
static void submit(uint8_t kind, noargs enqueue, bool immediate) {
    uint32_t mask = lock_reports();
    if (immediate || (DIRTY & kind)) {
        if (enqueue()) {
            if (kind == SEND_SLOTS) {
                state.sent_modifiers = MODIFIERS;
                for (unsigned i = 0; i < SLOTS; ++i) state.sent_slots[i] = KEYS[i];
            } else {
                for (unsigned i = 0; i < BITMAP_BYTES; ++i) state.sent_bitmap[i] = BITMAP[i];
            }
            DIRTY &= ~kind;
        } else DIRTY |= kind;
    }
    unlock_reports(mask);
}
void retry_slots(void)  { submit(SEND_SLOTS, queue_slots, true); }
void retry_bitmap(void) { submit(SEND_BITMAP, queue_bitmap, true); }

static bool clear_state(const volatile uint8_t *p, unsigned size) {
    while (size--) if (*p++) return false;
    return true;
}

/* Preserve the vendor retry budget. A final unacknowledged release must
 * not disappear permanently. Remember the report class only, never copy
 * an old key-down, movement, mode command or configuration packet. */
void exhausted_retries(void) {
    const volatile uint8_t *data = IN_FLIGHT + 1;
    switch (IN_FLIGHT[0]) {
        case 1: if (clear_state(data,8)) state.lost |= SEND_SLOTS; break;
        case 2: if (clear_state(data,14)) state.lost |= SEND_BITMAP; break;
        case 3: if (clear_state(data,2)) state.lost |= SEND_MEDIA; break;
        case 4: if (!data[0]) state.lost |= SEND_SYSTEM; break;
        case 7: if (!data[0]) state.lost |= SEND_BUTTONS; break;
    }
    drop_packet();
}

/* The radio task has confirmed the selected connection. Re-send only if
 * the matching report is still neutral. A full ring uses normal retries. */
void resync_releases(void) {
    if (!state.lost) return;
    uint32_t mask = lock_reports();
    unsigned lost = state.lost;
    state.lost = 0;
    if ((lost & SEND_SLOTS) && clear_state(&MODIFIERS,8)) retry_slots();
    if ((lost & SEND_BITMAP) && clear_state(BITMAP,BITMAP_BYTES)) retry_bitmap();
    if ((lost & SEND_MEDIA) && !MEDIA) queue_control(3, &MEDIA, 2);
    if ((lost & SEND_SYSTEM) && !SYSTEM) queue_control(4, &SYSTEM, 1);
    if ((lost & SEND_BUTTONS) && !MOUSE[0]) {
        const uint8_t clear[5] = {0};
        queue_control(7, clear, 5);
    }
    unlock_reports(mask);
}

void flush_reports(void) {
    if (!DIRTY || !READY) return;
    submit(SEND_SLOTS, queue_slots, false);
    submit(SEND_BITMAP, queue_bitmap, false);
    if (DIRTY & (SEND_MEDIA | SEND_SYSTEM | SEND_BUTTONS)) {
        uint32_t mask = lock_reports();
        if (DIRTY & SEND_MEDIA) queue_control(3, &MEDIA, 2);
        if (DIRTY & SEND_SYSTEM) queue_control(4, &SYSTEM, 1);
        if (DIRTY & SEND_BUTTONS) {
            uint8_t buttons[5] = { MOUSE[0], 0, 0, 0, 0 };
            queue_control(7, buttons, 5);
        }
        unlock_reports(mask);
    }
}
