import Foundation
import IOKit.hid

/// Takes the pointer function of the played trackpad away from macOS while TapDeck plays it,
/// so a mouse (or the other trackpad) keeps moving the pointer normally. Experimental: needs the
/// "Input Monitoring" permission and has to be confirmed on real hardware.
final class PointerSeizer {
    enum Outcome {
        case seized
        /// Nothing else could move the pointer, so taking the trackpad away would lock the user out.
        case noOtherPointer
        case failed
    }

    private var manager: IOHIDManager?
    private var seized: [IOHIDDevice] = []

    var isActive: Bool { !seized.isEmpty }

    func seize(target: InputDevice) -> Outcome {
        release()
        let hid = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Mouse,
        ]
        IOHIDManagerSetDeviceMatching(hid, matching as CFDictionary)
        _ = IOHIDManagerOpen(hid, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = hid

        guard let devices = IOHIDManagerCopyDevices(hid) as? Set<IOHIDDevice> else {
            release()
            return .failed
        }

        var targets: [IOHIDDevice] = []
        var others = 0
        for device in devices {
            let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
            let builtIn = IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? Bool ?? false
            let isTrackpad = product.localizedCaseInsensitiveContains("trackpad")
            let wanted: Bool
            switch target {
            case .all: wanted = isTrackpad
            case .builtIn: wanted = isTrackpad && builtIn
            case .external: wanted = isTrackpad && !builtIn
            }
            if wanted { targets.append(device) } else { others += 1 }
        }

        if others == 0 {
            release()
            return .noOtherPointer
        }

        for device in targets {
            if IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) == kIOReturnSuccess {
                seized.append(device)
            }
        }
        if seized.isEmpty {
            release()
            return .failed
        }
        return .seized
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
