import ApplicationServices
import CMultitouch
import CoreGraphics
import Foundation

/// Swallows the pointer events of the played trackpad (movement, clicks, scrolling, gestures) while a mouse
/// keeps working. Where macOS names the sending device, events are sorted by device; otherwise everything
/// that arrives while fingers are on the played trackpad is swallowed. Needs the "Accessibility" permission.
final class PointerTap {
    struct Stats {
        var droppedByDevice = 0
        var droppedByTouch = 0
        var passed = 0
        var senderKnown = false
    }

    var trackpadIDs = Set<UInt64>()
    var otherIDs = Set<UInt64>()
    /// true while fingers are on the played trackpad.
    var isTouching: () -> Bool = { false }

    private(set) var stats = Stats()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Where the pointer was before the trackpad tried to move it.
    private var anchor = CGPoint.zero

    var isActive: Bool { tap != nil }

    static var trusted: Bool { AXIsProcessTrusted() }

    /// Shows the system dialog that leads to the Accessibility setting.
    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func start() -> Bool {
        stop()
        stats = Stats()
        anchor = CGEvent(source: nil)?.location ?? .zero

        // Mouse buttons, movement, drags, scrolling and the trackpad gesture events.
        let types: [UInt64] = [1, 2, 3, 4, 5, 6, 7, 18, 19, 20, 22, 25, 26, 27, 29, 30, 31, 32, 34]
        let mask = types.reduce(UInt64(0)) { $0 | (UInt64(1) << $1) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        var port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                     eventsOfInterest: mask, callback: pointerTapCallback, userInfo: context)
        if port == nil {
            port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                     eventsOfInterest: mask, callback: pointerTapCallback, userInfo: context)
        }
        guard let created = port else { return false }
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: created, enable: true)
        tap = created
        source = runLoopSource
        return true
    }

    func stop() {
        if let source = source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap = tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        source = nil
        tap = nil
    }

    fileprivate func reenable() {
        if let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Decides about one event. Returns true when it came from the played trackpad and must not reach the system.
    fileprivate func shouldDrop(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let sender = TDEventSenderID(Unmanaged.passUnretained(event).toOpaque())
        if sender != 0 { stats.senderKnown = true }

        var drop = false
        if sender != 0 && otherIDs.contains(sender) {
            drop = false
        } else if sender != 0 && trackpadIDs.contains(sender) {
            drop = true
            stats.droppedByDevice += 1
        } else if isTouching() {
            drop = true
            stats.droppedByTouch += 1
        }

        if drop {
            // macOS moves the pointer before anyone can swallow the event, so put it back where it was.
            if type == .mouseMoved || type == .leftMouseDragged || type == .rightMouseDragged || type == .otherMouseDragged {
                CGWarpMouseCursorPosition(anchor)
                // Without this, macOS ignores the mouse for a quarter second after every warp.
                CGAssociateMouseAndMouseCursorPosition(1)
            }
            return true
        }
        stats.passed += 1
        if type.rawValue <= 7 || (type.rawValue >= 25 && type.rawValue <= 27) {
            anchor = event.location
        }
        return false
    }
}

private func pointerTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<PointerTap>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        tap.reenable()
        return Unmanaged.passUnretained(event)
    }
    return tap.shouldDrop(type, event) ? nil : Unmanaged.passUnretained(event)
}
