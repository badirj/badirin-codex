import Foundation
import CryptoKit

// The Mac remembers references, never a second copy of a transcript or a credential.
struct ThreadRef: Codable, Hashable {
    let slot: Int
    let profile: Data
    let thread: String

    @MainActor static func fingerprint(_ item: Account) -> Data? {
        guard let identity = item.identity, !identity.email.isEmpty else { return nil }
        let key = item.runtime.profile(item.id).path + "\n" + identity.email.lowercased()
        return Data(SHA256.hash(data:Data(key.utf8)))
    }
    @MainActor init?(_ item: Account) {
        guard !item.threadID.isEmpty, let hash = Self.fingerprint(item) else { return nil }
        slot = item.id
        profile = hash
        thread = item.threadID
    }
}

struct TransferLink: Codable, Identifiable {
    let id: UUID
    let source: ThreadRef
    let target: ThreadRef
    let date: Date
    static let key = "handoff.links.v1"
}

extension Panel {
    var neighbours: [(TransferLink, ThreadRef, Bool)] {
        guard let active = ThreadRef(account) else { return [] }
        return links.reversed().compactMap { item in
            if item.source == active { return (item,item.target,true) }
            if item.target == active { return (item,item.source,false) }
            return nil
        }
    }

    func remember(_ source: ThreadRef, _ target: ThreadRef) {
        links.append(TransferLink(id:UUID(),source:source,target:target,date:Date()))
        links = Array(links.suffix(500))
        if let data = try? JSONEncoder().encode(links) {
            account.runtime.defaults.set(data,forKey:TransferLink.key)
        }
    }

    func navigate(to ref: ThreadRef) async {
        let origin = account
        let fromShared = showingShared
        guard let dest = accounts.first(where:{ $0.id == ref.slot }),
              dest.status == .ready, let client = dest.service, ref.profile == ThreadRef.fingerprint(dest)
        else {
            origin.notice = "Sign in to the original profile in Account \(ref.slot) to open this link."
            return
        }
        if dest.threadID == ref.thread { select(dest.id); return }
        guard dest.free, !dest.hasDraft else {
            origin.notice = "Account \(ref.slot) is busy or has a draft. Switch to that account to check."
            return
        }
        let version = dest.version
        let current = dest.epoch
        do {
            let response = try await client.call("thread/read",["threadId":ref.thread,"includeTurns":false])
            guard let chat = Conversation(response.object("thread")), chat.id == ref.thread else {
                throw PanelError("Linked chat was not found.")
            }
            guard account === origin, showingShared == fromShared, !overview, dest.free, !dest.hasDraft, dest.version == version,
                  current == dest.epoch, ref.profile == ThreadRef.fingerprint(dest) else { return }
            select(dest.id)
            await dest.open(chat)
        } catch { origin.notice = "Could not open the linked chat. It may have been archived or deleted." }
    }
}
