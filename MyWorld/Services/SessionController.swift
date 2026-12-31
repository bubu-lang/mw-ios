import Foundation
import Observation

@MainActor
@Observable
final class SessionController {
    private(set) var world: WorldStore?
    private(set) var checking = true
    private(set) var connecting = false
    private(set) var failure: ServiceFailure?
    private var activeID: UUID?

    func restore() async {
        guard checking else { return }
        defer { checking = false }
        do {
            guard let saved = try Keychain.read() else { return }
            let store = try makeWorld(saved)
            world = store
            checking = false
            await store.refresh()
        } catch {
            failure = error as? ServiceFailure ?? .keychain
        }
    }

    func connect(_ input: String) async {
        guard !connecting else { return }
        connecting = true
        failure = nil
        defer { connecting = false }
        do {
            let value = input.trimmed
            let store = try makeWorld(value)
            await store.refresh(requireOnline: true)
            guard activeID == store.client.id else { return }
            guard store.ready else { throw store.failure ?? ServiceFailure.network }
            try Keychain.save(value)
            world = store
        } catch {
            failure = error as? ServiceFailure ?? .network
        }
    }

    private func makeWorld(_ value: String) throws -> WorldStore {
        let client = try ArchiveClient(credential: value) { [weak self] id in
            guard let self, activeID == id else { return }
            disconnect(expired: true)
        }
        activeID = client.id
        return WorldStore(client: client)
    }

    func disconnect(expired: Bool = false) {
        activeID = nil
        world?.client.cancel()
        world = nil
        failure = expired ? .forbidden : nil
        do { try Keychain.clear() } catch { failure = .keychain }
    }
}
