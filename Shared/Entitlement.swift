import Foundation

struct Entitlement: Codable, Equatable {
    var firstOpen = Date()
    var proStartedAt: Date?
    var trialClaimedAt: Date?
    var purchasedPro = false
    static let legacyTrialDays = 30
    var trialDays = 0

    init() {}

    private enum CodingKeys: String, CodingKey {
        case firstOpen, proStartedAt, trialClaimedAt, purchasedPro, trialDays
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        firstOpen = try values.decode(Date.self, forKey: .firstOpen)
        proStartedAt = try values.decodeIfPresent(Date.self, forKey: .proStartedAt)
        trialClaimedAt = try values.decodeIfPresent(Date.self, forKey: .trialClaimedAt)
        purchasedPro = try values.decode(Bool.self, forKey: .purchasedPro)
        trialDays = max(0, min(Self.legacyTrialDays, try values.decodeIfPresent(Int.self, forKey: .trialDays) ?? Self.legacyTrialDays))
    }

    var trialStart: Date { trialClaimedAt ?? proStartedAt ?? firstOpen }
    var trialEnd: Date { trialStart.addingTimeInterval(Double(trialDays) * 86400) }
    func isPremium(at now: Date) -> Bool {
        purchasedPro || (trialDays > 0 && now >= trialStart.addingTimeInterval(-600) && now < trialEnd)
    }
    func hasPro(at now: Date = Date(), isFree: Bool = Launch.isFree) -> Bool { isFree || isPremium(at: now) }
    func remainingDays(at now: Date) -> Int {
        max(0, min(trialDays, Int(ceil(trialEnd.timeIntervalSince(now) / 86400))))
    }

    mutating func restore(pro: Bool, legacyDate: Date?) {
        purchasedPro = pro
        if let legacyDate {
            trialClaimedAt = min(trialClaimedAt ?? legacyDate, legacyDate)
            trialDays = Self.legacyTrialDays
        }
    }
}
