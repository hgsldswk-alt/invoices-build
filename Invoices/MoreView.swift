import SwiftUI

enum SettingsRoute: String, CaseIterable, Identifiable {
    case business, profiles, defaults, payments, style, reminders, cloud, lock, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .business: return L.t("Business")
        case .profiles: return L.t("Business profiles")
        case .defaults: return L.t("Invoice defaults")
        case .payments: return L.t("Payment options")
        case .style: return L.t("Template & style")
        case .reminders: return L.t("Reminders")
        case .cloud: return L.t("iCloud sync")
        case .lock: return L.t("Face ID lock")
        case .about: return L.t("About")
        }
    }
}
struct MoreView: View {
    @EnvironmentObject private var model: AppModel
    @State private var reports = false
    @State private var reportsSampled = false
    var body: some View {
        List {
            if !Launch.isFree && !model.entitlement.purchasedPro {
                Section {
                    Button { model.openPaywall() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(.yellow)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L.t("Unlock Premium")).font(.headline)
                                Text(L.t("Unlimited invoices and complete history")).font(.caption)
                                if model.entitlement.isPremium(at: model.now) {
                                    Text(L.f("%d days left with premium features", model.entitlement.remainingDays(at: model.now))).font(.caption)
                                }
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                        }.foregroundStyle(.white).padding(16).frame(maxWidth: .infinity, minHeight: 56)
                            .background(LinearGradient(colors: [Color(red: 0.09, green: 0.23, blue: 0.19), Color(red: 0.12, green: 0.36, blue: 0.29)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18))
                    }.buttonStyle(.plain).accessibilityIdentifier("more.pro")
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            Section {
                NavigationLink(L.t("Items")) { ItemsView() }.accessibilityIdentifier("more.items")
                Button(L.t("Reports")) {
                    model.usePremium(.reports) { sample in model.finishSample(.reports, sample); reportsSampled = sample; reports = true }
                }.accessibilityIdentifier("more.reports")
                NavigationLink(L.t("Recently Deleted")) { RecentlyDeletedView() }.accessibilityIdentifier("more.deleted")
            }
            Section {
                ForEach(SettingsRoute.allCases.filter { $0 != .about }) { route in NavigationLink(route.title) { SettingsPage(route: route) }.accessibilityIdentifier("more." + route.rawValue) }
                NavigationLink(L.t("Widgets")) { WidgetSettingsView() }.accessibilityIdentifier("more.widgets")
                NavigationLink(L.t("Backup & export")) { BackupExportView() }.accessibilityIdentifier("more.backup")
            }
            Section {
                Button(L.t("Tell a fellow tradesperson")) { model.showInvite = true }.accessibilityIdentifier("more.invite")
                if let url = AppLinks.store { Link(L.t("Rate"), destination: url).accessibilityIdentifier("more.rate") }
                NavigationLink(L.t("About")) { SettingsPage(route: .about) }.accessibilityIdentifier("more.about")
            }
        }.pageBackground().navigationTitle(L.t("More"))
            .navigationDestination(isPresented: $reports) { ReportsView(sampled: reportsSampled) }
            .navigationDestination(isPresented: $model.showWidgetSettings) { WidgetSettingsView() }
            .onAppear { if model.ephemeral && model.hasPro && ProcessInfo.processInfo.arguments.contains("-reports") { reports = true } }
    }
}
struct RecentlyDeletedView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        List {
            Text(L.t("Restore documents before they are permanently deleted.")).font(.caption).foregroundStyle(Design.muted)
            ForEach(model.documents.filter { $0.deletedAt != nil }) { d in HStack { VStack(alignment: .leading) { Text(d.number); Text(d.clientName).font(.caption) }; Spacer(); Button(L.t("Restore")) { d.deletedAt = nil; model.syncDepositPayments(); model.save() }.accessibilityIdentifier("restore." + d.number) } }
        }.pageBackground().navigationTitle(L.t("Recently Deleted"))
    }
}
