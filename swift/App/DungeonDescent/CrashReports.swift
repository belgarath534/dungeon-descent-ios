import Foundation
import MachO
#if os(iOS) && !targetEnvironment(macCatalyst)
import UIKit
#endif
#if canImport(MetricKit) && (os(iOS) || os(visionOS))
import MetricKit
#endif

/// The last screens opened, kept across launches, so a crash report (which iOS delivers on the
/// next launch) can say where the player was. Only screen names, nothing about the player.
enum ScreenTrail {
    private static let key = "swift_screen_trail"
    /// The trail from the previous launch, read once before this launch writes its own.
    static let previous: String = {
        let t = UserDefaults.standard.stringArray(forKey: key) ?? []
        UserDefaults.standard.removeObject(forKey: key)
        return t.isEmpty ? "(none)" : t.joined(separator: " > ")
    }()

    static func note(_ screen: String) {
        _ = previous
        var t = UserDefaults.standard.stringArray(forKey: key) ?? []
        let time = Int(Date().timeIntervalSince1970) % 100_000
        t.append("\(screen.prefix(60)) @\(time)")
        UserDefaults.standard.set(Array(t.suffix(8)), forKey: key)
    }
}

/// 12.5: CRASH REPORTS, sent only when the player says yes. 12.6: on the
/// Mac and Vision Pro too, not only iPhone and iPad.
///
/// A player's game closed twice in the Abyssal Deep and nothing told us why:
/// the crash-logs workflow only sees TestFlight reports, and App Store
/// reports only show in Xcode on a Mac. iOS's MetricKit hands the game a
/// report of its own crashes the next time it opens, and once a day a count
/// of the times iOS closed it (too much memory, frozen too long). Those wait
/// here, and the main menu asks: "Send the crash report to Leo?" Nothing is
/// sent without a yes. A report holds where in the code it stopped, the
/// version and the device model; nothing about the player.
@MainActor
final class CrashReports: ObservableObject {
    static let shared = CrashReports()

    /// Reports waiting for the player's answer (newest last).
    @Published private(set) var waiting: [String] = []

    private let key = "swift_crash_reports"
    private static let maxReports = 3
    private static let maxLength = 12_000

    #if canImport(MetricKit) && (os(iOS) || os(visionOS))
    private let receiver = Receiver()
    #endif

    private init() {
        waiting = (UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    /// 12.6: which device family sent it (the Mac and Vision Pro report crashes too now).
    static var platform: String {
        #if targetEnvironment(macCatalyst)
        return "mac-swift"
        #elseif os(visionOS)
        return "visionos-swift"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "ipad-swift" : "ios-swift"
        #endif
    }

    /// Called once at launch.
    func start() {
        _ = ScreenTrail.previous   // keep last launch's screens before this launch records its own
        #if canImport(MetricKit) && (os(iOS) || os(visionOS))
        MXMetricManager.shared.add(receiver)
        #endif
    }

    func add(_ report: String) {
        waiting.append(String(report.prefix(Self.maxLength)))
        waiting = Array(waiting.suffix(Self.maxReports))
        UserDefaults.standard.set(waiting, forKey: key)
    }

    func discard() {
        waiting = []
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Sends what's waiting to the developer's email, like Send Feedback.
    func send(note: String = "") async -> Bool {
        guard !waiting.isEmpty else { return true }
        let said = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let body: [String: String] = ["type": "Crash report", "platform": Self.platform,
                                      "gameVersion": "\(version) (\(build))",
                                      "email": "no-reply@dungen-descent.org",
                                      "whatTheyWereDoing": said.isEmpty ? "(not given)" : String(said.prefix(1000)),
                                      "message": "What they were doing: \(said.isEmpty ? "(not given)" : String(said.prefix(1000)))\n\n"
                                          + waiting.joined(separator: "\n\n======\n\n")]
        var req = URLRequest(url: URL(string: "https://formspree.io/f/mkjnkenn")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let ok = ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false
        if ok { discard() }
        return ok
    }

    #if canImport(MetricKit) && (os(iOS) || os(visionOS))
    /// MetricKit's deliveries come on a background queue.
    final class Receiver: NSObject, MXMetricManagerSubscriber {
        func didReceive(_ payloads: [MXDiagnosticPayload]) {
            var reports: [String] = []
            for p in payloads {
                for c in p.crashDiagnostics ?? [] {
                    let m = c.metaData
                    var lines = ["CRASH", "Version \(m.applicationBuildVersion), \(m.osVersion), \(m.deviceType)",
                                 "Screens before (oldest first): \(ScreenTrail.previous)",
                                 "Game UUID \(Self.gameUUID)"]
                    if let t = c.exceptionType { lines.append("Exception type \(t)") }
                    if let code = c.exceptionCode { lines.append("Exception code \(code)") }
                    if let s = c.signal { lines.append("Signal \(s)") }
                    if let r = c.terminationReason { lines.append("Reason: \(r)") }
                    // The error iOS threw, if any (e.g. NSInternalInconsistencyException, "endUndoGrouping ...").
                    if #available(iOS 17.0, *), let e = c.exceptionReason {
                        lines.append("Error: \(e.exceptionName) (\(e.className)): \(e.composedMessage)")
                    }
                    if let r = c.virtualMemoryRegionInfo { lines.append("Memory: \(r)") }
                    let json = c.callStackTree.jsonRepresentation()
                    // A short list first, so an email preview (cut off after ~1,000 characters) shows
                    // where it stopped: one line per step, crash point first, with the library's name.
                    lines.append("Where (crash point first):\n" + Self.summary(json))
                    lines.append("Call stack: " + (String(data: json, encoding: .utf8) ?? ""))
                    reports.append(lines.joined(separator: "\n"))
                }
            }
            guard !reports.isEmpty else { return }
            Task { @MainActor in reports.forEach { CrashReports.shared.add($0) } }
        }

        /// The crashed thread's steps as "name +offset" lines (the game's own steps marked with *).
        static func summary(_ json: Data, limit: Int = 25) -> String {
            guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
                  let stacks = root["callStacks"] as? [[String: Any]] else { return "(unreadable)" }
            let thread = stacks.first { ($0["threadAttributed"] as? Bool) == true } ?? stacks.first
            var frame = (thread?["callStackRootFrames"] as? [[String: Any]])?.first
            let app = Bundle.main.executableURL?.lastPathComponent ?? ""
            let appUUID = Self.gameUUID
            var out: [String] = []
            while let f = frame, out.count < limit {
                let uuid = (f["binaryUUID"] as? String ?? "?").uppercased()
                let name = f["binaryName"] as? String ?? String(uuid.prefix(8))
                let offset = (f["offsetIntoBinaryTextSegment"] as? NSNumber)?.intValue ?? -1
                // iOS 27 leaves out binaryName, so the game's own steps are found by its UUID.
                let mine = name == app || uuid == appUUID
                out.append("\(mine ? "* GAME " : "")\(name) +\(offset)")
                frame = (f["subFrames"] as? [[String: Any]])?.first
            }
            return out.joined(separator: "\n")
        }

        /// This build's own UUID (LC_UUID of the main executable), to spot the game's steps in a call stack.
        static let gameUUID: String = {
            guard let header = _dyld_get_image_header(0) else { return "" }
            var cmd = UnsafeRawPointer(header).advanced(by: MemoryLayout<mach_header_64>.size)
            for _ in 0..<header.pointee.ncmds {
                let lc = cmd.assumingMemoryBound(to: load_command.self).pointee
                if lc.cmd == UInt32(LC_UUID) {
                    let u = cmd.assumingMemoryBound(to: uuid_command.self).pointee.uuid
                    return UUID(uuid: u).uuidString
                }
                cmd = cmd.advanced(by: Int(lc.cmdsize))
            }
            return ""
        }()

        /// Once a day: how the game ended while it was open. A close by iOS
        /// for memory leaves no crash report, so this is the only sign of it.
        func didReceive(_ payloads: [MXMetricPayload]) {
            var reports: [String] = []
            for p in payloads {
                guard let f = p.applicationExitMetrics?.foregroundExitData else { continue }
                let counts: [(String, Int)] = [
                    ("closed by iOS for using too much memory", f.cumulativeMemoryResourceLimitExitCount),
                    ("stopped by iOS for freezing too long", f.cumulativeAppWatchdogExitCount),
                    ("crashed (bad memory access)", f.cumulativeBadAccessExitCount),
                    ("crashed (illegal instruction, a Swift check)", f.cumulativeIllegalInstructionExitCount),
                    ("crashed (other)", f.cumulativeAbnormalExitCount),
                ]
                let bad = counts.filter { $0.1 > 0 }
                guard !bad.isEmpty else { continue }
                let m = p.metaData
                var lines = ["EXITS WHILE PLAYING, \(p.timeStampBegin) to \(p.timeStampEnd)"]
                if let m { lines.append("Version \(m.applicationBuildVersion), \(m.osVersion), \(m.deviceType)") }
                lines += bad.map { "\($0.1) time\($0.1 == 1 ? "" : "s"): \($0.0)" }
                if let peak = p.memoryMetrics?.peakMemoryUsage {
                    lines.append("Peak memory: \(Int(peak.converted(to: .megabytes).value)) MB")
                }
                reports.append(lines.joined(separator: "\n"))
            }
            guard !reports.isEmpty else { return }
            Task { @MainActor in reports.forEach { CrashReports.shared.add($0) } }
        }
    }
    #endif
}
