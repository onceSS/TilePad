import Foundation
import os

/// Lightweight diagnostics for TilePad.
///
/// - `TILEPAD_DEBUG=1` enables verbose (per-frame / per-drag) messages.
/// - `TILEPAD_LOG_FILE=/path/to/file.log` mirrors every message to a file, which is
///   handy when launching the app from Finder while debugging scrolling or dragging.
enum TileLog {
    private static let logger = Logger(subsystem: "com.local.tilepad", category: "tilepad")
    private static let queue = DispatchQueue(label: "com.local.tilepad.log")
    private static let logURL: URL? = {
        guard let path = ProcessInfo.processInfo.environment["TILEPAD_LOG_FILE"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }()

    static var verbose: Bool { ProcessInfo.processInfo.environment["TILEPAD_DEBUG"] != nil }

    static func info(_ category: String, _ message: String) {
        logger.info("[\(category, privacy: .public)] \(message, privacy: .public)")
        append(category, message)
    }

    static func debug(_ category: String, _ message: @autoclosure () -> String) {
        guard verbose else { return }
        let text = message()
        logger.debug("[\(category, privacy: .public)] \(text, privacy: .public)")
        append(category, text)
    }

    private static func append(_ category: String, _ message: String) {
        guard let logURL else { return }
        let line = "\(timestamp()) [\(category)] \(message)\n"
        queue.async {
            let fm = FileManager.default
            if !fm.fileExists(atPath: logURL.path) {
                fm.createFile(atPath: logURL.path, contents: nil)
            }
            guard let handle = try? FileHandle(forWritingTo: logURL) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }

    private static func timestamp() -> String {
        let now = Date()
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        let ms = Int((now.timeIntervalSince1970 * 1000).truncatingRemainder(dividingBy: 1000))
        return String(format: "%02d:%02d:%02d.%03d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0, ms)
    }
}
