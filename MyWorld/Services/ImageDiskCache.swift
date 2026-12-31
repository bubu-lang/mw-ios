import Foundation

actor ImageDiskCache {
    static let shared = ImageDiskCache()

    struct Entry {
        let name: String
        let bytes: Int
        var date: Date
    }

    private let directory: URL
    private let capacity: Int
    private var entries: [String: Entry] = [:]
    private var total = 0
    private var indexed = false

    init(directory: URL = .cachesDirectory.appendingPathComponent("MyWorldImages-v1"),
         capacity: Int = 300 * 1024 * 1024) {
        self.directory = directory
        self.capacity = max(0, capacity)
    }

    static func key(_ source: ImageSource) -> String {
        // Encode the complete short path, including thumbnail width, without path separators.
        source.path.utf8.map { String(format: "%02x", Int($0)) }.joined() + ".img"
    }

    static func oldestFirst(_ entries: [Entry]) -> [Entry] {
        entries.sorted { $0.date == $1.date ? $0.name < $1.name : $0.date < $1.date }
    }

    private func replace(_ name: String, with value: Entry?) {
        total -= entries[name]?.bytes ?? 0
        entries[name] = value
        total += value?.bytes ?? 0
    }

    // Use modification time to persist last access. No directory scan on a cold read.
    private func index() throws {
        guard !indexed else { return }
        let files = try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: .skipsHiddenFiles)
        entries.removeAll()
        total = 0
        for file in files where file.pathExtension == "img" {
            let values = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let name = file.lastPathComponent
            replace(name, with: Entry(name: name, bytes: values.fileSize ?? 0,
                                      date: values.contentModificationDate ?? .distantPast))
        }
        indexed = true
    }

    func touch(_ source: ImageSource) {
        let name = Self.key(source)
        let now = Date()
        entries[name]?.date = now
        try? FileManager.default.setAttributes([.modificationDate: now],
            ofItemAtPath: directory.appendingPathComponent(name).path)
    }

    func contains(_ source: ImageSource) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(Self.key(source)).path)
    }

    func read(_ source: ImageSource) -> Data? {
        let name = Self.key(source)
        let url = directory.appendingPathComponent(name)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            if !contains(source) { replace(name, with: nil) }
            return nil
        }
        // Reject oversized or empty files before allocating a download-sized buffer.
        guard size > 0, size <= capacity else { delete(name); return nil }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        touch(source)
        return data
    }

    private func delete(_ name: String) {
        let url = directory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        if !FileManager.default.fileExists(atPath: url.path) { replace(name, with: nil) }
    }

    func removeCorrupt(_ source: ImageSource, matching data: Data) {
        // Decoding happens off this actor. A different pipeline may already have repaired the file.
        let name = Self.key(source)
        let url = directory.appendingPathComponent(name)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size == data.count, let current = try? Data(contentsOf: url, options: .mappedIfSafe),
              current == data else { return }
        delete(name)
    }

    func write(_ data: Data, for source: ImageSource) {
        guard !Task.isCancelled, !data.isEmpty, data.count <= capacity else { return }
        do {
            if !FileManager.default.fileExists(atPath: directory.path) {
                indexed = false
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try index()
            try Task.checkCancellation()
            let name = Self.key(source)
            try data.write(to: directory.appendingPathComponent(name),
                           options: [.atomic, .completeFileProtection])
            replace(name, with: Entry(name: name, bytes: data.count, date: Date()))
            guard total > capacity else { return }
            for entry in Self.oldestFirst(Array(entries.values)) {
                if total <= capacity { break }
                delete(entry.name)
            }
        } catch {
            // Storage pressure or file protection must not fail a valid network image.
        }
    }
}
