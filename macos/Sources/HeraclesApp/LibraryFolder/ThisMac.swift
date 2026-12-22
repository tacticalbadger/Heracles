import Foundation
import HeraclesCore
import IOKit

/// The Device of this Mac, as the core is told it. The hardware id is
/// handed to the core, which hashes it: it is written nowhere else and
/// never logged.
enum ThisMac {
    /// HERACLES_DEVICE ("hardware|name") in a trial, a run with HERACLES_DATA_DIR set; else the Mac's hardware UUID and its name ("This Mac" if it has none).
    /// It can wait: `Host.current()` may ask the network for the name. Never called on the main thread.
    static func device(environment: [String: String]) -> Device {
        // Two trial runs on one machine are two Macs only if they say so.
        // An ordinary run is always this Mac.
        let trial = !(environment["HERACLES_DATA_DIR"] ?? "").isEmpty
        if trial, let given = environment["HERACLES_DEVICE"], !given.isEmpty {
            let parts = given.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let name = parts.count > 1 ? String(parts[1]) : ""
            return Device(hardware: String(parts[0]), name: name.isEmpty ? "This Mac" : name)
        }
        let name = Host.current().localizedName ?? ""
        return Device(hardware: hardwareUUID() ?? "", name: name.isEmpty ? "This Mac" : name)
    }

    /// The Mac's hardware UUID, from the platform expert.
    private static func hardwareUUID() -> String? {
        let platform = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard platform != 0 else { return nil }
        defer { IOObjectRelease(platform) }
        let value = IORegistryEntryCreateCFProperty(platform, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? String
    }
}
