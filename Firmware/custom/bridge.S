.syntax unified
.cpu cortex-m3
.thumb
.section .text.key_bridge,"ax",%progbits
.global key_bridge
.type key_bridge, %function
.thumb_func
key_bridge:
    /* The vendor prologue already saved {r3-r7, lr}. Its normal key
       branch holds the usage in r4, down in r5 and NKRO enable in r6. */
    mov r0, r4
    mov r1, r5
    mov r2, r6
    bl update_usage
    movs r0, #0
    pop {r3-r7, pc}
.size key_bridge, .-key_bridge

.section .text.rollover_bridge,"ax",%progbits
.global rollover_bridge
.type rollover_bridge, %function
.thumb_func
rollover_bridge:
    ldrb r0, [r4, #2]
    b.w set_rollover
.size rollover_bridge, .-rollover_bridge

.section .text.media_bridge,"ax",%progbits
.global media_bridge
.type media_bridge, %function
.thumb_func
media_bridge:
    mov r0, r4
    mov r1, r5
    bl update_media
    movs r0, #0
    pop {r3-r7, pc}
.size media_bridge, .-media_bridge

.section .text.modifier_bridge,"ax",%progbits
.global modifier_bridge
.type modifier_bridge, %function
.thumb_func
modifier_bridge:
    mov r0, r4
    mov r1, r5
    mov r2, r7
    bl update_modifier
    movs r0, #0
    pop {r3-r7, pc}
.size modifier_bridge, .-modifier_bridge

.section .text.reconnect_bridge,"ax",%progbits
.global reconnect_bridge
.type reconnect_bridge, %function
.thumb_func
reconnect_bridge:
    push {r3, lr}
    bl resync_releases
    pop {r3, lr}
    mov.w r2, #0x100
    bx lr
.size reconnect_bridge, .-reconnect_bridge

.section .text.action_bridge,"ax",%progbits
.global action_bridge
.type action_bridge, %function
.thumb_func
action_bridge:
    mov r1, r4
    b.w usb_action
.size action_bridge, .-action_bridge

/* The setters use floor(via * limit / 255). Return the smallest VIA value
   that maps to this physical level, so reading and restoring is lossless.
   The caller has already multiplied the level by 255 in r0. */
.section .text.brightness_read,"ax",%progbits
.global brightness_read
.type brightness_read, %function
.thumb_func
brightness_read:
    add r0, r3
    subs r0, #1
    udiv r0, r0, r3
    bx lr
.size brightness_read, .-brightness_read

.section .text.brightness_matrix,"ax",%progbits
.global brightness_matrix
.type brightness_matrix, %function
.thumb_func
brightness_matrix:
    uxth r0, r5
    movs r3, #255
    udiv r2, r2, r3
    bx lr
.size brightness_matrix, .-brightness_matrix
