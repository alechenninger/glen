#include "DellUSB.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdlib.h>

struct DellCamera {
    IOUSBDeviceInterface500 **device;
};

static io_service_t findCamera(uint64_t *session);

DellCamera *DellCameraConnect(uint64_t *session, uint64_t *linkSpeed) {
    io_service_t service = findCamera(session);
    if (!service) return NULL;

    *linkSpeed = 0;
    CFTypeRef speed = IORegistryEntryCreateCFProperty(service, CFSTR("UsbLinkSpeed"), NULL, 0);
    if (speed) {
        if (CFGetTypeID(speed) == CFNumberGetTypeID()) {
            CFNumberGetValue(speed, kCFNumberSInt64Type, linkSpeed);
        }
        CFRelease(speed);
    }

    // Control transfers on endpoint zero leave the streaming interfaces with macOS.
    // Never seize the device, configure it, or change its USB power state.
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    IOReturn result = IOCreatePlugInInterfaceForService(service, kIOUSBDeviceUserClientTypeID,
                                                        kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    if (result != kIOReturnSuccess || !plugin) return NULL;

    DellCamera *camera = calloc(1, sizeof(*camera));
    if (camera) {
        HRESULT status = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID500),
                                                   (LPVOID *)&camera->device);
        if (status != S_OK || !camera->device) {
            free(camera);
            camera = NULL;
        }
    }
    (*plugin)->Release(plugin);
    return camera;
}

void DellCameraRelease(DellCamera *camera) {
    if (!camera) return;
    (*camera->device)->Release(camera->device);
    free(camera);
}

int32_t DellCameraRequest(DellCamera *camera, uint16_t address, uint8_t request,
                          uint8_t width, uint16_t *value) {
    if (!camera || !value || (width != 1 && width != 2)) return kIOReturnBadArgument;
    // The camera terminal is entity 1, the processing unit is entity 3 and
    // both address video control interface 0 on the U3224KB.
    IOUSBDevRequestTO transfer = {
        .bmRequestType = request == 1 ? 0x21 : 0xa1,
        .bRequest = request,
        .wValue = (address & 0xff) << 8,
        .wIndex = address & 0xff00,
        .wLength = width,
        .pData = value,
        .noDataTimeout = 300,
        .completionTimeout = 500
    };
    IOReturn status = (*camera->device)->DeviceRequestTO(camera->device, &transfer);
    if (status != kIOReturnSuccess) return status;
    if (request != 1 && transfer.wLenDone != width) return kIOReturnUnderrun;
    return kIOReturnSuccess;
}

uint64_t DellCameraSession(void) {
    uint64_t session = 0;
    io_service_t service = findCamera(&session);
    if (!service) return 0;
    IOObjectRelease(service);
    return session;
}

static io_service_t findCamera(uint64_t *session) {
    CFMutableDictionaryRef match = IOServiceMatching(kIOUSBDeviceClassName);
    if (!match) return IO_OBJECT_NULL;
    int vendor = 0x413c, product = 0xc03d;
    CFNumberRef vid = CFNumberCreate(NULL, kCFNumberIntType, &vendor);
    CFNumberRef pid = CFNumberCreate(NULL, kCFNumberIntType, &product);
    CFDictionarySetValue(match, CFSTR("idVendor"), vid);
    CFDictionarySetValue(match, CFSTR("idProduct"), pid);
    CFRelease(vid);
    CFRelease(pid);

    io_iterator_t iterator = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &iterator) != kIOReturnSuccess)
        return IO_OBJECT_NULL;
    io_service_t first = IOIteratorNext(iterator);
    io_service_t second = IOIteratorNext(iterator);
    IOObjectRelease(iterator);
    if (second) IOObjectRelease(second);
    if (!first) return IO_OBJECT_NULL;
    if (second || IORegistryEntryGetRegistryEntryID(first, session) != kIOReturnSuccess) {
        IOObjectRelease(first);
        return IO_OBJECT_NULL;
    }
    return first;
}
