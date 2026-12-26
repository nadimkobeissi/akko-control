#pragma once
#include <stdint.h>
typedef struct akko_handle akko_handle;
typedef struct { uint32_t keyboards, bootloaders, port, dfu_port, version; uint64_t registry_id, dfu_id; } akko_usb;
akko_usb akko_devices(void);
// Open, exchange, and close on the same thread. No boot keyboard interface is opened.
akko_handle *akko_open(uint32_t port);
int akko_exchange(akko_handle *handle, const uint8_t *request, uint8_t *result);
void akko_close(akko_handle *handle);
