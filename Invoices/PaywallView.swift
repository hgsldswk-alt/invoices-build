import SwiftUI
import StoreKit

struct PaywallView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var purchases: PurchaseStore
    let close: () -> Void
    private let buyColor = Color(red: 0.12, green: 0.36, blue: 0.29)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(action: close) {
                    Label(model.entitlement.purchasedPro ? L.t("Close") : L.t("Continue with Free"), systemImage: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Design.soft, in: Capsule())
                }.buttonStyle(.plain).foregroundStyle(Design.ink).accessibilityIdentifier("paywall.close")
            }.padding(.horizontal, 20).padding(.vertical, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    hero
                    comparison
                    features
                }.frame(maxWidth: 600).padding(.horizontal, 20).padding(.bottom, 20)
                    .frame(maxWidth: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { purchaseBar }
        .background(Design.background.ignoresSafeArea())
        .task { if !model.ephemeral || ProcessInfo.processInfo.arguments.contains("-paywall") { await purchases.loadProducts() } }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                Image(systemName: "doc.text.fill").font(.system(size: 41, weight: .medium))
                    .rotationEffect(.degrees(-12)).foregroundStyle(Color(red: 0.78, green: 0.90, blue: 0.78))
                Image(systemName: "checkmark.seal.fill").font(.system(size: 27))
                    .foregroundStyle(Color(red: 1, green: 0.82, blue: 0.47)).offset(x: -5, y: 12)
            }.padding(.bottom, 5).accessibilityHidden(true)
            Text(L.t("Unlock Premium")).font(.largeTitle.bold()).accessibilityIdentifier("paywall.title")
            Text(L.t("Send polished invoices and stay on top of what you’re owed.")).font(.subheadline)
            if !model.entitlement.purchasedPro && model.entitlement.isPremium(at: model.now) {
                Text(L.f("%d days left with premium features", model.entitlement.remainingDays(at: model.now)))
                    .font(.caption.weight(.semibold))
            }
        }.foregroundStyle(.white).padding(24).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color(red: 0.09, green: 0.23, blue: 0.19), buyColor],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 22))
    }

    private var comparison: some View {
        VStack(spacing: 11) {
            comparisonRow("", L.t("Free"), L.t("Premium"), heading: true)
            Divider()
            comparisonRow(L.t("Invoices & estimates"), L.f("Up to %d", FreeEdition.documentLimit), L.t("Unlimited"))
            Divider()
            comparisonRow(L.t("History"), L.t("Recent"), L.t("Complete"))
            Divider()
            comparisonRow(L.t("Reports & exports"), "—", "✓")
            Divider()
            comparisonRow(L.t("Widgets"), L.t("Small"), L.t("All sizes"))
        }.padding(16).background(Design.card, in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.07), radius: 12, y: 4)
    }

    private func comparisonRow(_ label: String, _ free: String, _ premium: String, heading: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).frame(maxWidth: .infinity, alignment: .leading)
            Text(free).frame(maxWidth: .infinity, alignment: .center)
            Text(premium).fontWeight(.semibold).foregroundStyle(Design.accent)
                .frame(maxWidth: .infinity, alignment: .center)
        }.font(heading ? .subheadline.bold() : .caption)
            .foregroundStyle(Design.ink).accessibilityElement(children: .combine)
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 14) {
            feature("rectangle.stack.fill", .mint, L.t("Unlimited invoices and complete history"),
                    L.t("Keep every invoice, estimate, client and saved item in reach."))
            feature("chart.bar.xaxis", .blue, L.t("Reports and exports"),
                    L.t("Track payments and export CSV, batches of PDFs or full backups."))
            feature("paintpalette.fill", .orange, L.t("Branded documents"),
                    L.t("Make each PDF yours with themes, templates, logos and signatures."))
            feature("bell.badge.fill", .orange, L.t("Advanced reminders"),
                    L.t("Get notified before invoices are due and follow up after the due date."))
            feature("rectangle.on.rectangle.angled", .mint, L.t("Home and Lock Screen widgets"),
                    L.t("See what you’re owed at a glance in more sizes."))
            feature("building.2.fill", .blue, L.t("Multiple business profiles"),
                    L.t("Use separate business identities, defaults and invoice numbering."))
            feature("lock.shield.fill", .mint, L.t("More ways to work"),
                    L.t("Use payment QR codes, photos, recurring drafts, iCloud sync and Face ID."))
        }.padding(16).background(Design.card, in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.07), radius: 12, y: 4)
    }

    private func feature(_ icon: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Design.ink).frame(width: 40, height: 40)
                .background(color.opacity(0.19), in: RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Design.ink)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }

    private var purchaseBar: some View {
        VStack(spacing: 4) {
            if model.entitlement.purchasedPro {
                Label(L.t("Premium is unlocked"), systemImage: "checkmark.seal.fill").foregroundStyle(Design.accent)
            } else if let product = purchases.products.first(where: { $0.id == purchases.proID }) {
                Button { Task { await purchases.purchase(product) } } label: {
                    Label(L.f("Buy once · %@", product.displayPrice), systemImage: "lock.open")
                        .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 52)
                        .padding(.horizontal, 12)
                        .background(buyColor, in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain).disabled(purchases.busy).accessibilityIdentifier("paywall.buy")
                Text(L.t("One purchase · Lifetime access")).font(.caption.weight(.semibold)).foregroundStyle(Design.ink)
            } else if purchases.loadingProducts {
                ProgressView().frame(minHeight: 52)
            } else {
                Button { Task { await purchases.loadProducts() } } label: {
                    Text(L.t("Reload App Store price")).frame(minHeight: 44)
                }.accessibilityIdentifier("paywall.reload")
            }
            Text(L.t("No subscriptions or ads")).font(.caption).foregroundStyle(.secondary)
            if let error = purchases.error { Text(error).font(.caption).foregroundStyle(Design.red) }
            Button { Task { await purchases.restore() } } label: {
                Text(L.t("Restore purchases")).font(.footnote.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
            }.disabled(purchases.busy).accessibilityIdentifier("paywall.restore")
        }.multilineTextAlignment(.center).frame(maxWidth: 600).padding(.horizontal, 20)
            .padding(.top, 12).padding(.bottom, 2).frame(maxWidth: .infinity).background(.regularMaterial)
    }
}
