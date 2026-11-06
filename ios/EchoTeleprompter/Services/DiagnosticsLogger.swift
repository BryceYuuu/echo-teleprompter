import Foundation

private struct DiagnosticEntry: Codable {
    let timestamp: String
    let event: String
    let metadata: [String: String]
}

final class DiagnosticsLogger {
    static let shared = DiagnosticsLogger()

    private let queue = DispatchQueue(label: "com.bryceyuuu.echo.diagnostics")
    private let encoder = JSONEncoder()
    private let formatter = ISO8601DateFormatter()
    private let maximumBytes: UInt64 = 1_000_000

    private init() {}

    func log(_ event: String, metadata: [String: String] = [:]) {
        queue.async { [weak self] in
            guard let self else { return }
            self.rotateIfNeeded()
            let entry = DiagnosticEntry(
                timestamp: self.formatter.string(from: .now),
                event: event,
                metadata: metadata
            )
            guard var data = try? self.encoder.encode(entry) else { return }
            data.append(0x0A)
            self.append(data)
        }
    }

    func makeExportCopy() -> URL? {
        queue.sync {
            let source = logURL
            guard FileManager.default.fileExists(atPath: source.path) else {
                let header = DiagnosticEntry(
                    timestamp: formatter.string(from: .now),
                    event: "diagnostics_exported_empty",
                    metadata: [:]
                )
                if var data = try? encoder.encode(header) {
                    data.append(0x0A)
                    try? data.write(to: source, options: .atomic)
                }
                return FileManager.default.fileExists(atPath: source.path) ? source : nil
            }

            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("EchoDiagnostics-\(Int(Date().timeIntervalSince1970)).jsonl")
            try? FileManager.default.removeItem(at: destination)
            do {
                try FileManager.default.copyItem(at: source, to: destination)
                return destination
            } catch {
                return nil
            }
        }
    }

    func clear() {
        queue.async { [weak self] in
            guard let self else { return }
            try? FileManager.default.removeItem(at: self.logURL)
        }
    }

    private var diagnosticsDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("EchoDiagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private var logURL: URL {
        diagnosticsDirectory.appendingPathComponent("events.jsonl")
    }

    private func append(_ data: Data) {
        let url = logURL
        if !FileManager.default.fileExists(atPath: url.path) {
            try? data.write(to: url, options: .atomic)
            return
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    private func rotateIfNeeded() {
        guard
            let attributes = try? FileManager.default.attributesOfItem(atPath: logURL.path),
            let size = attributes[.size] as? UInt64,
            size > maximumBytes
        else { return }
        try? FileManager.default.removeItem(at: logURL)
    }
}
