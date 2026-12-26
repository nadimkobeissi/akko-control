#include "CHID.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/hid/IOHIDManager.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>
#include <string.h>

static int property(io_service_t device, CFStringRef name) {
    CFTypeRef value = IORegistryEntryCreateCFProperty(device, name, NULL, 0);
    int number = 0;
    if (value) {
        if (CFGetTypeID(value) == CFNumberGetTypeID())
            CFNumberGetValue(value, kCFNumberIntType, &number);
        CFRelease(value);
    }
    return number;
}

akko_usb akko_devices(void) {
    akko_usb state = {0};
    io_iterator_t iter;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iter) != KERN_SUCCESS)
        return state;
    io_service_t usb;
    while ((usb = IOIteratorNext(iter))) {
        if (property(usb, CFSTR("idVendor")) == 0x342d) {
            switch (property(usb, CFSTR("idProduct"))) {
                case 0xe4d7:
                    ++state.keyboards;
                    state.port = property(usb, CFSTR("locationID"));
                    state.version = property(usb, CFSTR("bcdDevice"));
                    IORegistryEntryGetRegistryEntryID(usb, &state.registry_id);
                    break;
                case 0xdfa0:
                    ++state.bootloaders;
                    state.dfu_port = property(usb, CFSTR("locationID"));
                    IORegistryEntryGetRegistryEntryID(usb, &state.dfu_id);
                    break;
            }
        }
        IOObjectRelease(usb);
    }
    IOObjectRelease(iter);
    return state;
}

struct akko_handle {
    IOHIDDeviceRef device;
    uint8_t input[32], reply[32];
    int ready;
};

static void receive(void *context, IOReturn status, void *sender, IOHIDReportType type,
                    uint32_t report_id, uint8_t *report, CFIndex count) {
    akko_handle *h = context;
    if (!status && type == kIOHIDReportTypeInput && !report_id && count == 32 && !h->ready) {
        memcpy(h->reply, report, 32);
        h->ready = 1;
    }
}

static void add(CFMutableDictionaryRef match, CFStringRef key, int value) {
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &value);
    CFDictionarySetValue(match, key, n);
    CFRelease(n);
}

akko_handle *akko_open(uint32_t port) {
    IOHIDManagerRef manager = IOHIDManagerCreate(NULL, 0);
    if (!manager || !port) { if (manager) CFRelease(manager); return NULL; }
    CFMutableDictionaryRef match = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    add(match, CFSTR(kIOHIDVendorIDKey), 0x342d);
    add(match, CFSTR(kIOHIDProductIDKey), 0xe4d7);
    add(match, CFSTR(kIOHIDLocationIDKey), port);
    add(match, CFSTR(kIOHIDPrimaryUsagePageKey), 0xff60);
    add(match, CFSTR(kIOHIDPrimaryUsageKey), 0x61);
    add(match, CFSTR(kIOHIDMaxInputReportSizeKey), 32);
    add(match, CFSTR(kIOHIDMaxOutputReportSizeKey), 32);
    CFDictionarySetValue(match, CFSTR(kIOHIDTransportKey), CFSTR("USB"));
    IOHIDManagerSetDeviceMatching(manager, match);
    CFRelease(match);
    CFSetRef devices = IOHIDManagerCopyDevices(manager);
    akko_handle *h = NULL;
    if (devices && CFSetGetCount(devices) == 1) {
        IOHIDDeviceRef device;
        CFSetGetValues(devices, (const void **)&device);
        if (!IOHIDDeviceOpen(device, kIOHIDOptionsTypeNone)) {
            h = calloc(1, sizeof(*h));
            if (h) {
                h->device = (IOHIDDeviceRef)CFRetain(device);
                IOHIDDeviceRegisterInputReportCallback(device, h->input, 32, receive, h);
                IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
            } else IOHIDDeviceClose(device, 0);
        }
    }
    if (devices) CFRelease(devices);
    CFRelease(manager);
    return h;
}

int akko_exchange(akko_handle *h, const uint8_t *request, uint8_t *result) {
    h->ready = 0;
    IOReturn rc = IOHIDDeviceSetReport(h->device, kIOHIDReportTypeOutput, 0, request, 32);
    if (rc) return rc;
    CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + 1.5;
    while (!h->ready && CFAbsoluteTimeGetCurrent() < end)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.015, true);
    if (!h->ready) return -1;
    memcpy(result, h->reply, 32);
    return 0;
}

void akko_close(akko_handle *h) {
    if (!h) return;
    IOHIDDeviceUnscheduleFromRunLoop(h->device, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    IOHIDDeviceClose(h->device, 0);
    CFRelease(h->device);
    free(h);
}
