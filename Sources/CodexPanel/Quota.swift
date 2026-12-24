import Foundation

struct QuotaSnapshot {
    let windows: [Usage]
    let blocked: Bool?
    let checkedAt: Date

    init(_ response: Object, now: Date = Date(), fallback: QuotaSnapshot? = nil) {
        windows = ["primary", "secondary"].compactMap { id in
            Usage(response.object(id), id:id) ?? fallback?.windows.first { $0.id == id }
        }
        if response["spendControlReached"] as? Bool == true || response.string("rateLimitReachedType").nonempty != nil {
            blocked = true
        } else {
            blocked = fallback?.blocked
        }
        checkedAt = fallback?.checkedAt ?? now
    }

    func remaining(at now: Date) -> Int? {
        if blocked == true { return 0 }
        guard now.timeIntervalSince(checkedAt) < 300, !windows.isEmpty,
              !windows.contains(where: { $0.reset.map { $0 <= now } ?? false }) else { return nil }
        return windows.map(\.remaining).min()
    }

    static func isLimitError(_ error: Object) -> Bool {
        ["rateLimitExceeded", "usageLimitExceeded"].contains(error.string("codexErrorInfo")) ||
        ["rateLimitExceeded", "usageLimitExceeded"].contains(error.object("data").string("codexErrorInfo"))
    }
}

extension Account {
    var quotaReached: Bool {
        if quotaFailedThread == threadID, !quotaFailedThread.isEmpty { return true }
        if ordinaryUsageAllowed == false { return true }
        return quotaForModel(modelID.nonempty ?? selectedModel?.id)?.remaining(at:Date()) == 0
    }

    func quotaForModel(_ model: String?) -> QuotaSnapshot? {
        model.flatMap { modelQuotas[$0] } ?? defaultQuota
    }

    func recordQuotaFailure(_ error: Object) {
        if QuotaSnapshot.isLimitError(error), !threadID.isEmpty { quotaFailedThread = threadID }
    }
}

extension Panel {
    func handoffModel(from source: Account, to target: Account) -> CatalogModel? {
        let sourceModel = source.modelID.nonempty ?? source.selectedModel?.id
        return target.models.first(where:{ $0.id == sourceModel })
    }

    func handoffRemaining(from source: Account, to target: Account) -> Int? {
        let model = handoffModel(from:source,to:target) ??
                    target.models.first(where:{ $0.primary }) ?? target.models.first
        return target.quotaForModel(model?.id)?.remaining(at:Date())
    }

    func handoffObstacle(from source: Account, to target: Account) -> String? {
        if !target.free { return "Task running" }
        if target.hasDraft { return "Unsent draft" }
        if target.ordinaryUsageAllowed == false { return "Usage limit reached" }
        if handoffRemaining(from:source,to:target) == 0 { return "Usage limit reached" }
        if accounts.contains(where:{
            $0.id != source.id && ($0.starting || $0.busy) && !$0.readOnly && !source.readOnly &&
            Runtime.overlaps($0.project,source.project)
        }) { return "Another account is working in this folder" }
        return nil
    }

    func recommendHandoff(from source: Account) -> Account? {
        let ranked: [(Account, Int)] = accounts.compactMap { target in
            guard target.id != source.id, target.status == .ready, target.identity != nil,
                  target.identity?.email.lowercased() != source.identity?.email.lowercased(),
                  handoffObstacle(from:source,to:target) == nil else { return nil }
            guard let remaining = handoffRemaining(from:source,to:target), remaining > 0 else { return nil }
            return (target,remaining)
        }
        return ranked.sorted { $0.1 == $1.1 ? $0.0.id < $1.0.id : $0.1 > $1.1 }.first?.0
    }

    func refreshHandoffUsage() async {
        let lookups = accounts.filter { $0.status == .ready }.map { item in Task { await item.loadUsage() } }
        for task in lookups { await task.value }
    }
}
