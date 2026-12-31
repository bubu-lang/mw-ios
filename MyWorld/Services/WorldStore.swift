import Foundation
import Observation

@MainActor
@Observable
final class WorldStore {
    let client: ArchiveClient
    let images: ImagePipeline
    let playback = FeedPlayback()
    private let files: LocalFiles
    private let repository: ArchiveRepository

    private(set) var catalog = Catalog()
    private(set) var social = SocialState()
    private(set) var revision = 0
    private(set) var ready = false
    private(set) var refreshing = false
    private(set) var failure: ServiceFailure?
    var saveFailed = false

    init(client: ArchiveClient, files: LocalFiles = LocalFiles()) {
        self.client = client
        self.files = files
        images = ImagePipeline(client: client)
        repository = ArchiveRepository(files: files)
    }

    func refresh(requireOnline: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        failure = nil
        defer { refreshing = false }
        do {
            var pendingSocial: SocialState?
            if !ready {
                let initial = try await repository.bootstrap(using: client)
                // A newly typed credential must have one successful server response
                // before either cached posts or social data become visible.
                if requireOnline && initial.cached {
                    pendingSocial = initial.social
                } else {
                    social = initial.social
                    install(initial.catalog)
                }
            }
            let updated = try await repository.update(using: client)
            if let pendingSocial { social = pendingSocial }
            install(updated)
        } catch let error as ServiceFailure {
            failure = error
        } catch {
            failure = .network
        }
    }

    private func install(_ newCatalog: Catalog) {
        catalog = newCatalog
        revision += 1
        ready = true
    }

    func change(_ edit: (inout SocialState) -> Void) {
        edit(&social)
        persist()
    }

    func persist() {
        do {
            try files.saveSocial(social)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }

    var me: Me { Me(catalog: catalog, social: social) }
    var notifications: [Notice] { social.notifications(in: catalog) }
    var inbox: Inbox { Inbox(notifications: notifications, conversations: social.conversations) }
    var unread: Int { inbox.unread }

    func post(_ key: String) -> Post? { catalog.postsByKey[key]?.applying(social) }

    func user(_ id: Int) -> User? { catalog.user(id, social: social) }

    func name(_ id: Int) -> String {
        if id == 0 { return social.profile.name }
        return catalog.users[id]?.name ?? "账号 \(id)"
    }
}
