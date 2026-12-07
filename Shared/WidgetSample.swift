import Foundation

enum WidgetSample {
    static func isAvailable(_ feature: PremiumFeature) -> Bool {
        guard let directory = WidgetSnapshot.groupDirectory else { return false }
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(feature.rawValue + ".widget-sample").path)
    }

    static func wasClaimed(_ feature: PremiumFeature) -> Bool {
        guard let directory = WidgetSnapshot.groupDirectory else { return false }
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(feature.rawValue + ".widget-sample-claimed").path)
    }

    static func grant(_ feature: PremiumFeature) throws {
        guard let directory = WidgetSnapshot.groupDirectory else { throw CocoaError(.fileNoSuchFile) }
        try Data().write(to: directory.appendingPathComponent(feature.rawValue + ".widget-sample"), options: .atomic)
    }

    static func claim(_ feature: PremiumFeature) -> Bool {
        guard let directory = WidgetSnapshot.groupDirectory else { return false }
        let available = directory.appendingPathComponent(feature.rawValue + ".widget-sample")
        let claimed = directory.appendingPathComponent(feature.rawValue + ".widget-sample-claimed")
        do {
            try FileManager.default.moveItem(at: available, to: claimed)
            return true
        } catch { return false }
    }
}
