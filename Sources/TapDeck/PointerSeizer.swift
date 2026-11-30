import Foundation
import IOKit.hid

/// Takes the pointer function of an external trackpad away from macOS while TapDeck plays it,
/// so the Mac's own trackpad or a mouse keeps working normally. Experimental: needs the
/// "Input Monitoring" permission and has to be confirmed on real hardware.
final class PointerSeizer {
    private var manager: IOHIDManager?
    private var seized: [IOHIDDevice] = []

    var isActive: Bool { !seized.isEmpty }

    /// Returns true when at least one external trackpad was taken over.
    func seize() -> Bool {
        release()
        let hid = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Mouse,
        ]
        IOHIDManagerSetDeviceMatching(hid, matching as CFDictionary)
        _ = IOHIDManagerOpen(hid, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = hid

        guard let devices = IOHIDManagerCopyDevices(hid) as? Set<IOHIDDevice> else { return false }
        for device in devices {
            let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
            let builtIn = IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? Bool ?? false
            guard product.localizedCaseInsensitiveContains("trackpad"), !builtIn else { continue }
            if IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) == kIOReturnSuccess {
                seized.append(device)
            }
        }
        return !seized.isEmpty
    }

    func release() {
        for device in seized {
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        }
        seized.removeAll()
        if let hid = manager {
            IOHIDManagerClose(hid, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
    }
}
