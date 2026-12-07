import Foundation
import os
import UIKit

/// Measurements for test runs (debug builds launched with -voiceSpike): a line
/// per event in Library/Caches/voice-spike.log and the system log.
enum VoiceLog {
    private static let logger = Logger(subsystem: "com.bentarcau.lamplight", category: "voice")
    private static let lock = NSLock()
    static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("voice-spike.log")
    }

    static func write(_ message: String) {
        guard ReaderPlayer.spikeRun else { return }
        let at = Date()
        DispatchQueue.main.async {
            let state = MainActor.assumeIsolated { UIApplication.shared.applicationState == .background ? "bg" : "fg" }
            append(message, at: at, state: state)
        }
    }

    private static func append(_ message: String, at: Date, state: String) {
        let thermal = ["nominal", "fair", "serious", "critical"][ProcessInfo.processInfo.thermalState.rawValue]
        let line = "\(ISO8601DateFormatter().string(from: at)) [\(state), \(thermal)] \(message)\n"
        logger.info("\(line, privacy: .public)")
        lock.withLock {
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }

    static func cpuSeconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9 }

    /// The memory iOS counts against the app (what Xcode's gauge shows).
    static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
}
