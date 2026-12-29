import CoreGraphics
import Foundation

/// The real corner radii of windows. macOS rounds windows differently (by their toolbar, by the system version), and
/// there is no public API that tells, so we use the SkyLight window query that border-drawing tools rely on. Loaded
/// via dlsym like in Spaces: without it, callers fall back to a typical radius.
enum WindowCorners {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias QueryWindows = @convention(c) (Int32, CFArray, Int32) -> Unmanaged<CFTypeRef>?
    private typealias CopyWindows = @convention(c) (CFTypeRef) -> Unmanaged<CFTypeRef>?
    private typealias Advance = @convention(c) (CFTypeRef) -> Bool
    private typealias WindowID = @convention(c) (CFTypeRef) -> UInt32
    private typealias CornerRadii = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?

    private static let handle = dlopen(nil, RTLD_NOW)
    private static let mainConnection: MainConnection? = load("CGSMainConnectionID")
    private static let queryWindows: QueryWindows? = load("SLSWindowQueryWindows")
    private static let copyWindows: CopyWindows? = load("SLSWindowQueryResultCopyWindows")
    private static let advance: Advance? = load("SLSWindowIteratorAdvance")
    private static let windowID: WindowID? = load("SLSWindowIteratorGetWindowID")
    private static let cornerRadii: CornerRadii? = load("SLSWindowIteratorGetCornerRadii")

    private static func load<T>(_ name: String) -> T? {
        guard let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    /// One request for all the windows (about 20 µs). Windows it knows nothing about are left out.
    static func radii(of ids: [CGWindowID]) -> [CGWindowID: CGFloat] {
        guard !ids.isEmpty, let mainConnection, let queryWindows, let copyWindows, let advance, let windowID,
              let cornerRadii,
              let query = queryWindows(mainConnection(), ids.map { NSNumber(value: $0) } as CFArray, Int32(ids.count))?
                .takeRetainedValue(),
              let iterator = copyWindows(query)?.takeRetainedValue()
        else { return [:] }
        var result: [CGWindowID: CGFloat] = [:]
        while advance(iterator) {
            // Despite "Get" in its name, the array is ours to release (it leaks otherwise).
            guard let radii = cornerRadii(iterator)?.takeRetainedValue() as? [NSNumber] else { continue }
            // The corners of a window are normally the same. If not, the largest: a corner slightly dimmed is less
            // visible than a bright sliver outside it.
            if let radius = radii.map(\.doubleValue).max(), radius >= 0 { result[windowID(iterator)] = CGFloat(radius) }
        }
        return result
    }
}
