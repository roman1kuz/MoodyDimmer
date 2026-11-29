import AppKit
import IOKit

/// Tells displays shown through one of the Mac's graphics outputs (the built-in display, a monitor on a cable) from
/// displays that a program draws and streams elsewhere: a virtual display sent to an iPad or another Mac, a
/// DisplayLink adapter, AirPlay, Sidecar. Those programs get the picture through screen capture, so an overlay left
/// out of capture (Hide in Screenshots) would never reach the device: on such displays it has to stay capturable.
///
/// A streamed display has no graphics output of its own. The outputs with a display attached are IOKit's
/// framebuffers (`IOMobileFramebuffer` on Apple silicon), whose `DisplayAttributes` carry the display's vendor
/// number; a display counts as hardware when it's built in or a framebuffer's display has its vendor number.
/// A virtual display gets a vendor number from the program that creates it (OpenDisplay, for example, uses 0x5043).
/// Without framebuffers to look at (an Intel Mac), every display counts as hardware: the previous behavior.
enum Displays {
    /// Vendor numbers of the displays attached to framebuffers; nil when there are no framebuffers to look at.
    static func hardwareVendors() -> Set<UInt32>? {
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

    /// The screen shows its picture through a graphics output of this Mac (see the type's notes).
    static func isHardware(_ screen: NSScreen, vendors: Set<UInt32>?) -> Bool {
        guard let vendors,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return true }
        let id = CGDirectDisplayID(number.uint32Value)
        return CGDisplayIsBuiltin(id) != 0 || vendors.contains(CGDisplayVendorNumber(id))
    }
}
