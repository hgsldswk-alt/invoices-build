import SwiftUI
import WidgetKit

struct InvoiceEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
    var sampled = false
}

enum InvoiceWidgetStyle {
    case outstanding, overdue

    func premiumFeature(for family: WidgetFamily) -> PremiumFeature? {
        if self == .overdue { return .widgetStyles }
        switch family {
        case .systemSmall: return nil
        case .accessoryInline, .accessoryRectangular, .accessoryCircular: return .lockScreenWidget
        default: return .widgetSizes
        }
    }
}

struct InvoiceProvider: TimelineProvider {
    var style: InvoiceWidgetStyle = .outstanding
    func placeholder(in context: Context) -> InvoiceEntry { InvoiceEntry(date: Date(), snapshot: WidgetSnapshot()) }
    func getSnapshot(in context: Context, completion: @escaping (InvoiceEntry) -> Void) {
        completion(InvoiceEntry(date: Date(), snapshot: WidgetSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<InvoiceEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshot.load()
        let sampled = !context.isPreview && !snapshot.entitlement.hasPro(at: now)
            && (style.premiumFeature(for: context.family).map(WidgetSample.claim) ?? false)
        let entry = InvoiceEntry(date: now, snapshot: snapshot, sampled: sampled)
        let next = now.addingTimeInterval(1800)
        var entries = [entry]
        if sampled {
            entries.append(InvoiceEntry(date: next, snapshot: snapshot))
        } else if !snapshot.entitlement.purchasedPro, snapshot.entitlement.isPremium(at: now), snapshot.entitlement.trialEnd < next {
            entries.append(InvoiceEntry(date: snapshot.entitlement.trialEnd, snapshot: snapshot))
        }
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

struct InvoiceWidgetView: View {
    var entry: InvoiceEntry
    var style: InvoiceWidgetStyle = .outstanding
    @Environment(\.widgetFamily) private var family
    private var premiumContent: Bool { entry.sampled || entry.snapshot.entitlement.hasPro(at: entry.date) }
    private var balances: [WidgetBalance] { premiumContent ? entry.snapshot.balances : entry.snapshot.freeBalances ?? [] }
    private var overdue: Int { premiumContent ? entry.snapshot.overdue : entry.snapshot.freeOverdue ?? 0 }
    private var destination: URL? {
        guard let feature = style.premiumFeature(for: family), !premiumContent else { return URL(string: "invoices:home") }
        switch feature {
        case .lockScreenWidget: return URL(string: "invoices://widgets/lock-screen")
        case .widgetStyles: return URL(string: "invoices://widgets/styles")
        default: return URL(string: "invoices://widgets/sizes")
        }
    }

    var body: some View {
        Group {
            if style.premiumFeature(for: family) != nil && !premiumContent {
                Label(L.t("Unlock Premium"), systemImage: "lock.fill").font(.caption)
            } else if style == .overdue {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "clock.badge.exclamationmark").font(.title3).foregroundStyle(.orange)
                    Text(String(overdue)).font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text(L.t("Overdue invoices")).font(.caption.weight(.semibold))
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore).accessibilityLabel(L.f("%d overdue", overdue))
            } else if family == .accessoryInline {
                Text(L.f("%@ outstanding · %d overdue", balances.first?.amount ?? "—", overdue))
            } else if family == .accessoryCircular {
                VStack(spacing: 1) {
                    Image(systemName: "clock.badge.exclamationmark").font(.caption2)
                    Text(String(overdue)).font(.headline.monospacedDigit())
                }.accessibilityLabel(L.f("%d overdue", overdue))
            } else if family == .accessoryRectangular {
                VStack(alignment: .leading) {
                    Text(L.t("Outstanding")).font(.caption)
                    Text(balances.map(\.amount).joined(separator: " · ")).bold().minimumScaleFactor(0.6)
                    Text(L.f("%d overdue", overdue)).font(.caption)
                }
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text(L.t("Outstanding")).font(.caption).foregroundStyle(.secondary)
                    if balances.isEmpty { Text("—").font(.title2.bold()) }
                    ForEach(balances.prefix(family == .systemSmall ? 1 : 3)) { balance in
                        Text(balance.amount).font(.title3.bold()).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    }
                    Text(L.f("%d overdue", overdue)).font(.caption)
                    if family == .systemMedium || family == .systemLarge {
                        ForEach(entry.snapshot.invoices) { document in
                            if let url = URL(string: "invoices:document/" + document.id.uuidString) {
                                Link(destination: url) {
                                    HStack { Text(document.name).lineLimit(1); Spacer(); Text(document.amount).monospacedDigit() }
                                        .font(.caption)
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
            .widgetURL(destination).privacySensitive().tint(Color(red: 0.12, green: 0.36, blue: 0.29))
    }
}

struct InvoicesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InvoicesOutstanding", provider: InvoiceProvider()) { InvoiceWidgetView(entry: $0) }
            .configurationDisplayName(L.t("Outstanding invoices")).description(L.t("Your balance due and overdue documents."))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular, .accessoryCircular])
    }
}

struct OverdueInvoicesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InvoicesOverdue", provider: InvoiceProvider(style: .overdue)) {
            InvoiceWidgetView(entry: $0, style: .overdue)
        }
        .configurationDisplayName(L.t("Overdue invoices"))
        .description(L.t("See the number of invoices that need your attention."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main struct InvoicesWidgetBundle: WidgetBundle {
    var body: some Widget {
        InvoicesWidget()
        OverdueInvoicesWidget()
    }
}
