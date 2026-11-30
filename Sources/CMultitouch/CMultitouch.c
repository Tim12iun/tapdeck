#include "CMultitouch.h"
#include <CoreFoundation/CoreFoundation.h>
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
static void (*sDeviceStart)(MTDeviceRef, int);
static void (*sDeviceStop)(MTDeviceRef);
static bool (*sIsBuiltIn)(MTDeviceRef);

static CFArrayRef sDeviceList = NULL;
static MTDeviceRef sDevices[TD_MAX_DEVICES];
static int32_t sDeviceCount = 0;
static TDFrameCallback sCallback = NULL;
static void *sContext = NULL;

static int frameCallback(MTDeviceRef device, MTTouch *data, int n, double timestamp, int frame) {
    (void)timestamp; (void)frame;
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
        sDevices[sDeviceCount++] = device;
        sRegister(device, frameCallback);
        sDeviceStart(device, 0);
    }
    return sDeviceCount;
}

void TDMultitouchStop(void) {
    if (!sDeviceList) return;
    for (int32_t i = 0; i < sDeviceCount; i++) {
        if (sUnregister) sUnregister(sDevices[i], frameCallback);
        if (sDeviceStop) sDeviceStop(sDevices[i]);
    }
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
