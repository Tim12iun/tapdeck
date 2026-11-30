import Foundation
import IOKit
import IOKit.hid

/// Finds out which HID devices belong to the played trackpad and which other pointing devices exist,
/// and tries to take the trackpad's pointer function away from macOS (which macOS often refuses).
/// The reliable part of the lock is `PointerTap`; this class tells it which device is which.
final class PointerSeizer {
    private var manager: IOHIDManager?
    private var seized: [IOHIDDevice] = []

    /// Registry IDs belonging to the played trackpad.
    private(set) var trackpadIDs = Set<UInt64>()
    /// Registry IDs belonging to every other pointing device.
    private(set) var otherIDs = Set<UInt64>()
    private(set) var otherCount = 0

    var seizedCount: Int { seized.count }

    /// Returns false when nothing else could move the pointer, so locking the trackpad would lock the user out.
    func prepare(target: InputDevice) -> Bool {
        release()
        let hid = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(hid, nil)
        _ = IOHIDManagerOpen(hid, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = hid

        guard let devices = IOHIDManagerCopyDevices(hid) as? Set<IOHIDDevice> else {
            release()
            return false
        }

        var targets: [IOHIDDevice] = []
        for device in devices {
            let page = UInt32(kHIDPage_GenericDesktop)
            let isPointer = IOHIDDeviceConformsTo(device, page, UInt32(kHIDUsage_GD_Mouse))
                || IOHIDDeviceConformsTo(device, page, UInt32(kHIDUsage_GD_Pointer))
            guard isPointer else { continue }
            let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
            let builtIn = IOHIDDeviceGetProperty(device, kIOHIDBuiltInKey as CFString) as? Bool ?? false
            let isTrackpad = product.localizedCaseInsensitiveContains("trackpad")
            let wanted: Bool
            switch target {
            case .all: wanted = isTrackpad
            case .builtIn: wanted = isTrackpad && builtIn
            case .external: wanted = isTrackpad && !builtIn
            }
            let ids = registryIDs(of: IOHIDDeviceGetService(device))
            if wanted {
                trackpadIDs.formUnion(ids)
                // Never seize something that is also a keyboard, Esc has to keep working.
                if !IOHIDDeviceConformsTo(device, page, UInt32(kHIDUsage_GD_Keyboard)) { targets.append(device) }
            } else {
                otherIDs.formUnion(ids)
                otherCount += 1
            }
        }

        if otherCount == 0 {
            release()
            return false
        }
        for device in targets {
            if IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) == kIOReturnSuccess {
                seized.append(device)
            }
        }
        return true
    }

    /// The service itself, everything below it and its direct parent: pointer events name one of these as sender.
    private func registryIDs(of service: io_service_t) -> Set<UInt64> {
        var ids = Set<UInt64>()
        guard service != 0 else { return ids }
        func add(_ entry: io_registry_entry_t) {
            var id: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS, id != 0 { ids.insert(id) }
        }
        add(service)
        var iterator: io_iterator_t = 0
        if IORegistryEntryCreateIterator(service, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS {
            var child = IOIteratorNext(iterator)
            while child != 0 {
                add(child)
                IOObjectRelease(child)
                child = IOIteratorNext(iterator)
            }
            IOObjectRelease(iterator)
        }
        var parent: io_registry_entry_t = 0
        if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
            add(parent)
            IOObjectRelease(parent)
        }
        return ids
    }

    func release() {
        for device in seized {
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        }
        seized.removeAll()
        trackpadIDs.removeAll()
        otherIDs.removeAll()
        otherCount = 0
        if let hid = manager {
            IOHIDManagerClose(hid, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
    }
}
