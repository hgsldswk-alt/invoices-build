import Foundation

enum PremiumFeature: String {
    case history, reports, backup, dataExport, reportExport, batchPDF, statement, csvImport
    case template, theme, font, brandFooter, styleImport, logo, ownSignature, photos, signature, paymentQR
    case extraReminders, recurring, widgetSizes, widgetStyles, lockScreenWidget
}

enum FreeEdition {
    static let documentLimit = 5
    static let libraryLimit = 5
    static let historyDays = 30

    static func shows(issueDate: Date, at now: Date, calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now)
        let earliest = calendar.date(byAdding: .day, value: -(historyDays - 1), to: today) ?? today
        return issueDate >= earliest
    }
}

struct PremiumSamples {
    let preferences: UserDefaults
    private let key = "premiumSamples.used"

    func hasUsed(_ feature: PremiumFeature) -> Bool {
        (preferences.stringArray(forKey: key) ?? []).contains(feature.rawValue)
    }

    func markUsed(_ feature: PremiumFeature) {
        var used = Set(preferences.stringArray(forKey: key) ?? [])
        used.insert(feature.rawValue)
        preferences.set(used.sorted(), forKey: key)
    }
}
