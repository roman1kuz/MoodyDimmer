import AppKit
import IOKit

/// Tells displays shown through one of the Mac's graphics outputs (the built-in display, a monitor on a cable) from
/// displays that a program draws and streams elsewhere: a virtual display sent to an iPad or another Mac, a
/// DisplayLink adapter, AirPlay, Sidecar. Those programs get the picture through screen capture, so an overlay left
/// out of capture (Hide in Screenshots) would never reach the device: on such displays it has to stay capturable.
///
/// A streamed display has no graphics output of its own. CoreDisplay's description of a display
/// (`CoreDisplay_DisplayCreateInfoDictionary`, private) names the output it's attached to: `IODisplayLocation`, the
/// IORegistry path of its framebuffer (`…/disp0@7C000000/IOMobileFramebufferShim` for the built-in display of an
/// M3 MacBook Pro). A display that a program creates has no framebuffer, so no location (checked with OpenDisplay,
/// whose display CoreDisplay also marks `kCGDisplayIsVirtualDevice`). Each display is judged by itself, so a virtual
/// display that copies a real monitor's identity (vendor and model numbers) still counts as streamed.
///
/// Fallback, when CoreDisplay names no output for any display (the function is gone, or a future macOS describes
/// displays differently): the vendor numbers of the displays attached to IOKit framebuffers (`IOMobileFramebuffer` on
/// Apple silicon, whose `DisplayAttributes` carry them). A display counts as hardware when it's built in or a
/// framebuffer's display has its vendor number, which a virtual display with a real monitor's vendor number gets
/// past. Without framebuffers to look at either (an Intel Mac), every display counts as hardware.
enum Displays {
    /// How the displays are attached right now, looked up for all of them at once: whether CoreDisplay can tell
    /// depends on all of them (see the type's notes).
    struct Snapshot {
        /// Displays CoreDisplay names a graphics output for; nil when it names none (then the vendor numbers decide).
        private let attached: Set<CGDirectDisplayID>?
        /// Vendor numbers of the displays attached to framebuffers; nil when there are no framebuffers to look at.
        private let vendors: Set<UInt32>?

        init(screens: [NSScreen]) {
            let attached = Set(screens.compactMap(Displays.number(of:)).filter(Displays.hasGraphicsOutput))
            self.attached = attached.isEmpty ? nil : attached
            vendors = attached.isEmpty ? Displays.hardwareVendors() : nil
            if attached.isEmpty { log.debug("CoreDisplay names no graphics outputs: displays told apart by vendor") }
        }

        /// The screen gets its picture from a program rather than from a graphics output of this Mac.
        func isStreamed(_ screen: NSScreen) -> Bool {
            guard let id = Displays.number(of: screen), CGDisplayIsBuiltin(id) == 0 else { return false }
            if let attached { return !attached.contains(id) }
            guard let vendors else { return false }
            return !vendors.contains(CGDisplayVendorNumber(id))
        }
    }

    private static func number(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { $0.uint32Value }
    }

    private typealias InfoFunction = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private static let displayInfo: InfoFunction? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
              let symbol = dlsym(handle, "CoreDisplay_DisplayCreateInfoDictionary") else { return nil }
        return unsafeBitCast(symbol, to: InfoFunction.self)
    }()

    /// CoreDisplay names the graphics output (framebuffer) the display is attached to.
    private static func hasGraphicsOutput(_ id: CGDirectDisplayID) -> Bool {
        guard let info = displayInfo?(id)?.takeRetainedValue() as? [String: Any] else { return false }
        return info["IODisplayLocation"] is String
    }

    /// Vendor numbers of the displays attached to framebuffers; nil when there are no framebuffers to look at.
    private static func hardwareVendors() -> Set<UInt32>? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebuffer"), &iterator)
                == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var vendors: Set<UInt32> = []
        var framebuffers = 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            framebuffers += 1
            guard let attributes = IORegistryEntryCreateCFProperty(service, "DisplayAttributes" as CFString,
                                                                   kCFAllocatorDefault, 0)?.takeRetainedValue()
                    as? [String: Any],
                  let product = attributes["ProductAttributes"] as? [String: Any],
                  let vendor = product["LegacyManufacturerID"] as? NSNumber else { continue }
            vendors.insert(vendor.uint32Value)
        }
        return framebuffers > 0 ? vendors : nil
    }
}
