import Foundation

struct LocalFiles {
    let directory: URL

    init(directory: URL = .applicationSupportDirectory.appendingPathComponent("MyWorld")) {
        self.directory = directory
    }

    private enum File: String { case social = "social.json", archive = "archive.json" }

    private func load<Value: Decodable>(_ file: File) throws -> Value? {
        let url = directory.appendingPathComponent(file.rawValue)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
        } catch {
            // A damaged or temporarily inaccessible file must never look like a new user.
            throw ServiceFailure.storage
        }
    }

    private func save<Value: Encodable>(_ value: Value, to file: File) throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(value)
            try data.write(to: directory.appendingPathComponent(file.rawValue),
                           options: [.atomic, .completeFileProtection])
        } catch {
            throw ServiceFailure.storage
        }
    }

    func readArchive() throws -> Archive? { try load(.archive) }
    func saveArchive(_ archive: Archive) throws { try save(archive, to: .archive) }
    func saveSocial(_ social: SocialState) throws { try save(social, to: .social) }

    func social(importing seed: SocialSeed? = nil) throws -> SocialState {
        if let saved: SocialState = try load(.social) {
            if saved.migratedLegacyLikes { try saveSocial(saved) }
            return saved
        }
        let initial = SocialState(seed: seed)
        try saveSocial(initial)
        return initial
    }
}

// Keep archive decoding, grouping and large writes off the main actor.
actor ArchiveRepository {
    private let files: LocalFiles
    private var archive: Archive?

    init(files: LocalFiles) { self.files = files }

    func bootstrap(using client: any ArchiveFetching) async throws -> (catalog: Catalog, social: SocialState, cached: Bool) {
        if let existing = try files.readArchive() {
            archive = existing
            return (Catalog(existing), try files.social(), true)
        }
        let packet = try await client.fetch(since: nil)
        var initial = Archive()
        initial.merge(packet)
        let social = try files.social(importing: packet.social)
        try files.saveArchive(initial)
        archive = initial
        return (Catalog(initial), social, false)
    }

    func update(using client: any ArchiveFetching) async throws -> Catalog {
        guard var merged = archive else { throw ServiceFailure.storage }
        let packet = try await client.fetch(since: merged.since)
        merged.merge(packet)
        try files.saveArchive(merged)
        archive = merged
        return Catalog(merged)
    }
}
