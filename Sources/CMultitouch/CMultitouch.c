#include "CMultitouch.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <stdbool.h>

// Layout of the touch record delivered by MultitouchSupport (undocumented, stable for many macOS releases).
typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTVector;
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t fingerId;
    int32_t handId;
    MTVector normalized;
    float total;
    float pressure;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector absolute;
    int32_t field14;
    int32_t field15;
    float density;
} MTTouch;

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, MTTouch *, int, double, int);

#define TD_MAX_TOUCHES 32
#define TD_MAX_DEVICES 8

static CFArrayRef (*sCreateList)(void);
static void (*sRegister)(MTDeviceRef, MTContactCallback);
static void (*sUnregister)(MTDeviceRef, MTContactCallback);
static int (*sDeviceStart)(MTDeviceRef, int);
static bool (*sIsRunning)(MTDeviceRef);
static void (*sDeviceStop)(MTDeviceRef);
static bool (*sIsBuiltIn)(MTDeviceRef);
static int (*sGetDeviceID)(MTDeviceRef, uint64_t *);
static CFTypeRef (*sActuatorCreate)(uint64_t);
static int (*sActuatorOpen)(CFTypeRef);
static int (*sActuatorClose)(CFTypeRef);
static int (*sActuatorActuate)(CFTypeRef, int32_t, uint32_t, float, float);
static int (*sActuatorSetSystem)(CFTypeRef, bool);
static int (*sActuatorSetFirmware)(CFTypeRef, bool);
static CFTypeRef sActuators[TD_MAX_DEVICES];
static int32_t sActuatorCount = 0;

static CFArrayRef sDeviceList = NULL;
static MTDeviceRef sDevices[TD_MAX_DEVICES];
static int32_t sDeviceCount = 0;
static int32_t sStartResult[TD_MAX_DEVICES];
static volatile int64_t sFrameCount = 0;
static TDFrameCallback sCallback = NULL;
static void *sContext = NULL;

static int frameCallback(MTDeviceRef device, MTTouch *data, int n, double timestamp, int frame) {
    (void)timestamp; (void)frame;
    sFrameCount++;
    TDFrameCallback cb = sCallback;
    if (!cb) return 0;

    int32_t dev = 0;
    for (int32_t i = 0; i < sDeviceCount; i++) {
        if (sDevices[i] == device) { dev = i; break; }
    }

    TDTouch out[TD_MAX_TOUCHES];
    int count = (n < 0 || data == NULL) ? 0 : (n > TD_MAX_TOUCHES ? TD_MAX_TOUCHES : n);
    for (int i = 0; i < count; i++) {
        out[i].identifier = data[i].identifier;
        out[i].state = data[i].state;
        out[i].x = data[i].normalized.position.x;
        out[i].y = data[i].normalized.position.y;
        out[i].size = data[i].total;
        out[i].pressure = data[i].pressure;
        out[i].majorAxis = data[i].majorAxis;
        out[i].minorAxis = data[i].minorAxis;
    }
    cb(out, (int32_t)count, dev, sContext);
    return 0;
}

static void addActuator(uint64_t deviceID) {
    if (deviceID == 0 || sActuatorCount >= TD_MAX_DEVICES) return;
    CFTypeRef actuator = sActuatorCreate(deviceID);
    if (!actuator) return;
    if (sActuatorOpen(actuator) == 0) {
        sActuators[sActuatorCount++] = actuator;
    } else {
        CFRelease(actuator);
    }
}

/// Opens the haptic motor of every trackpad that has one.
static void openActuators(void) {
    sActuatorCount = 0;
    if (!sActuatorCreate || !sActuatorOpen || !sActuatorActuate) return;

    // The IO registry lists every multitouch device with the ID the actuator API expects.
    io_iterator_t iterator = 0;
    if (IOServiceGetMatchingServices(0, IOServiceMatching("AppleMultitouchDevice"), &iterator) == KERN_SUCCESS) {
        io_object_t service;
        while ((service = IOIteratorNext(iterator)) != 0) {
            CFTypeRef value = IORegistryEntryCreateCFProperty(service, CFSTR("Multitouch ID"), kCFAllocatorDefault, 0);
            if (value) {
                uint64_t deviceID = 0;
                if (CFGetTypeID(value) == CFNumberGetTypeID()
                    && CFNumberGetValue((CFNumberRef)value, kCFNumberSInt64Type, &deviceID)) {
                    addActuator(deviceID);
                }
                CFRelease(value);
            }
            IOObjectRelease(service);
        }
        IOObjectRelease(iterator);
    }

    // Fallback: ask the multitouch devices themselves.
    if (sActuatorCount == 0 && sGetDeviceID) {
        for (int32_t i = 0; i < sDeviceCount; i++) {
            uint64_t deviceID = 0;
            if (sGetDeviceID(sDevices[i], &deviceID) == 0) addActuator(deviceID);
        }
    }
}

int32_t TDMultitouchStart(TDFrameCallback callback, void *context) {
    if (sDeviceList) return sDeviceCount;

    void *lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (!lib) return -1;

    sCreateList = dlsym(lib, "MTDeviceCreateList");
    sRegister = dlsym(lib, "MTRegisterContactFrameCallback");
    sUnregister = dlsym(lib, "MTUnregisterContactFrameCallback");
    sDeviceStart = dlsym(lib, "MTDeviceStart");
    sDeviceStop = dlsym(lib, "MTDeviceStop");
    sIsBuiltIn = dlsym(lib, "MTDeviceIsBuiltIn");
    sIsRunning = dlsym(lib, "MTDeviceIsRunning");
    sGetDeviceID = dlsym(lib, "MTDeviceGetDeviceID");
    sActuatorCreate = dlsym(lib, "MTActuatorCreateFromDeviceID");
    sActuatorOpen = dlsym(lib, "MTActuatorOpen");
    sActuatorClose = dlsym(lib, "MTActuatorClose");
    sActuatorActuate = dlsym(lib, "MTActuatorActuate");
    sActuatorSetSystem = dlsym(lib, "MTActuatorSetSystemActuationsEnabled");
    sActuatorSetFirmware = dlsym(lib, "MTActuatorSetFirmwareClicks");
    if (!sCreateList || !sRegister || !sDeviceStart) return -2;

    CFArrayRef list = sCreateList();
    if (!list) return -3;

    sCallback = callback;
    sContext = context;
    sDeviceList = list;

    CFIndex n = CFArrayGetCount(list);
    sDeviceCount = 0;
    for (CFIndex i = 0; i < n && sDeviceCount < TD_MAX_DEVICES; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        if (!device) continue;
        sRegister(device, frameCallback);
        sStartResult[sDeviceCount] = sDeviceStart(device, 0);
        sDevices[sDeviceCount++] = device;
    }
    openActuators();
    return sDeviceCount;
}

void TDMultitouchStop(void) {
    if (!sDeviceList) return;
    for (int32_t i = 0; i < sDeviceCount; i++) {
        if (sUnregister) sUnregister(sDevices[i], frameCallback);
        if (sDeviceStop) sDeviceStop(sDevices[i]);
    }
    for (int32_t i = 0; i < sActuatorCount; i++) {
        if (sActuatorSetSystem) sActuatorSetSystem(sActuators[i], true);
        if (sActuatorSetFirmware) sActuatorSetFirmware(sActuators[i], true);
        if (sActuatorClose) sActuatorClose(sActuators[i]);
        CFRelease(sActuators[i]);
        sActuators[i] = NULL;
    }
    sActuatorCount = 0;
    sCallback = NULL;
    sContext = NULL;
    sDeviceCount = 0;
    CFRelease(sDeviceList);
    sDeviceList = NULL;
}

int32_t TDMultitouchDeviceIsBuiltIn(int32_t device) {
    if (!sIsBuiltIn || device < 0 || device >= sDeviceCount) return -1;
    return sIsBuiltIn(sDevices[device]) ? 1 : 0;
}

int32_t TDHapticActuate(int32_t device, int32_t pattern) {
    (void)device;
    if (sActuatorCount == 0 || !sActuatorActuate) return -1;
    int32_t ok = 0;
    for (int32_t i = 0; i < sActuatorCount; i++) {
        if (sActuatorActuate(sActuators[i], pattern, 0, 0.0f, 2.0f) == 0) ok++;
    }
    return ok > 0 ? 0 : -2;
}

int32_t TDHapticSetSystemClicks(int32_t enabled) {
    int32_t changed = 0;
    for (int32_t i = 0; i < sActuatorCount; i++) {
        bool ok = false;
        if (sActuatorSetSystem && sActuatorSetSystem(sActuators[i], enabled != 0) == 0) ok = true;
        if (sActuatorSetFirmware && sActuatorSetFirmware(sActuators[i], enabled != 0) == 0) ok = true;
        if (ok) changed++;
    }
    return changed;
}

int32_t TDHapticActuatorCount(void) {
    return sActuatorCount;
}

uint64_t TDEventSenderID(void *cgEvent) {
    static bool resolved = false;
    static CFTypeRef (*copyHIDEvent)(void *) = NULL;
    static uint64_t (*senderID)(CFTypeRef) = NULL;
    if (!resolved) {
        copyHIDEvent = (CFTypeRef (*)(void *))dlsym(RTLD_DEFAULT, "CGEventCopyIOHIDEvent");
        senderID = (uint64_t (*)(CFTypeRef))dlsym(RTLD_DEFAULT, "IOHIDEventGetSenderID");
        resolved = true;
    }
    if (!copyHIDEvent || !senderID || !cgEvent) return 0;
    CFTypeRef hidEvent = copyHIDEvent(cgEvent);
    if (!hidEvent) return 0;
    uint64_t result = senderID(hidEvent);
    CFRelease(hidEvent);
    return result;
}

int64_t TDMultitouchFrameCount(void) {
    return sFrameCount;
}

int32_t TDMultitouchStartResult(int32_t device) {
    if (device < 0 || device >= sDeviceCount) return -1;
    return sStartResult[device];
}

int32_t TDMultitouchIsRunning(int32_t device) {
    if (!sIsRunning || device < 0 || device >= sDeviceCount) return -1;
    return sIsRunning(sDevices[device]) ? 1 : 0;
}
