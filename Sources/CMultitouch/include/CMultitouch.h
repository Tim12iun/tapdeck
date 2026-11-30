#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H

#include <stdint.h>

/// One finger on a trackpad, reduced to what the app needs.
typedef struct {
    int32_t identifier; ///< stable per finger while it stays on the surface
    int32_t state;      ///< 1 not tracking, 2 hovering, 3 making contact, 4 touching, 5 breaking, 6 lingering, 7 leaving
    float x;            ///< 0...1, left to right
    float y;            ///< 0...1, bottom to top
    float size;         ///< contact size (capacitance total), roughly 0...1.5
    float pressure;     ///< Force Touch pressure, 0 when not pressing
    float majorAxis;
    float minorAxis;
} TDTouch;

/// Called once per sensor frame, on a background thread owned by the system.
/// `touches` is always a valid pointer, `count` may be 0 (all fingers lifted).
typedef void (*TDFrameCallback)(const TDTouch *touches, int32_t count, int32_t device, void *context);

/// Starts listening on every multitouch device. Returns the number of devices, or a negative error code.
int32_t TDMultitouchStart(TDFrameCallback callback, void *context);
void TDMultitouchStop(void);

/// 1 = built into the Mac, 0 = external (Magic Trackpad), -1 = unknown.
int32_t TDMultitouchDeviceIsBuiltIn(int32_t device);

/// Fires the trackpad's haptic motor. `pattern` is a system actuation ID (1 light, 3 medium, 5 strong).
/// Returns 0 on success, negative when the device has no actuator or it could not be opened.
int32_t TDHapticActuate(int32_t device, int32_t pattern);

/// Switches the trackpad's own click feedback (click and force click) on or off.
/// Returns the number of trackpads that accepted the change, 0 when the system offers no way to do it.
int32_t TDHapticSetSystemClicks(int32_t enabled);

/// Number of haptic motors that could be opened.
int32_t TDHapticActuatorCount(void);

/// Registry ID of the HID service that produced a CGEvent (pass the CGEventRef), 0 when the system does not tell.
uint64_t TDEventSenderID(void *cgEvent);

/// Sensor frames received since launch, with or without fingers. 0 means macOS delivers nothing at all.
int64_t TDMultitouchFrameCount(void);
/// What the system answered when the device was started (0 = fine), and whether it reports itself as running (1/0, -1 unknown).
int32_t TDMultitouchStartResult(int32_t device);
int32_t TDMultitouchIsRunning(int32_t device);

#endif
