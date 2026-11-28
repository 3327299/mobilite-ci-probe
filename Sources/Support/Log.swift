import Foundation

/// 极简日志：内存环形缓冲 + 落盘到 Documents/MobiLite/logs/launcher.log
final class Log: ObservableObject {
    static let shared = Log()

    @Published private(set) var lines: [String] = []

    private let queue = DispatchQueue(label: "mobilite.log")
    private let maxLines = 2000
    private lazy var fileURL: URL = {
        let dir = VersionStorage.sharedRoot.appendingPathComponent("logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("launcher.log")
    }()

    func info(_ s: String) { append("INFO", s) }
    func warn(_ s: String) { append("WARN", s) }
    func error(_ s: String) { append("ERR ", s) }

    private func append(_ level: String, _ message: String) {
        let ts = Self.fmt.string(from: Date())
        let line = "[\(ts)] [\(level)] \(message)"
        queue.async {
            DispatchQueue.main.async {
                self.lines.append(line)
                if self.lines.count > self.maxLines {
                    self.lines.removeFirst(self.lines.count - self.maxLines)
                }
            }
            self.writeToDisk(line)
        }
    }

    private func writeToDisk(_ line: String) {
        guard let data = (line + "\n").data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: fileURL)
        }
    }

    func clear() {
        DispatchQueue.main.async { self.lines.removeAll() }
    }

    func dump() -> String { lines.joined(separator: "\n") }

    /// 诊断导出用：日志文件路径
    var fileURLForDiagnostics: URL { fileURL }

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
}
