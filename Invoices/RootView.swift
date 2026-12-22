import SwiftUI
import StoreKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var phase
    @Environment(\.requestReview) private var requestReview
    @StateObject private var lock = LockManager()
    @State private var started = false
    var body: some View {
        ZStack {
            if model.showWelcomePaywall {
                PaywallView(purchases: model.purchases) { model.showWelcomePaywall = false }
            } else if model.welcomeEligible {
                ProgressView().accessibilityIdentifier("startup.loading")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Design.background.ignoresSafeArea())
            } else if sizeClass == .regular { tablet } else { phone }
            if lock.covered || lock.locked {
                Design.background.ignoresSafeArea()
                Button { Task { await lock.unlock() } } label: { Label(L.t("Unlock your invoices"), systemImage: "lock.fill") }.buttonStyle(PrimaryButtonStyle()).padding(40).accessibilityIdentifier("unlock")
            }
        }
        .tint(Design.accent)
        .safeAreaInset(edge: .bottom, spacing: 0) { if !lock.covered && !lock.locked { toast } }
        .premiumPresentation(.main)
        .sheet(isPresented: $model.showMilestone) { ShareCardScreen(milestone: true).environmentObject(model) }
        .sheet(isPresented: $model.showInvite) { ShareCardScreen(milestone: false).environmentObject(model) }
        .alert(L.t("Could not complete this action"), isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button(L.t("OK"), role: .cancel) { model.error = nil }.accessibilityIdentifier("RootView.button.24") } message: { Text(model.error ?? "") }
        .onChange(of: phase) { _, value in
            if value != .active { model.save() } else { model.now = Date(); try? model.reload(); model.reschedule(); model.updateSnapshot() }
            lock.transition(value, enabled: model.faceLock && model.hasPro)
        }
        .reviewAfterCoreAction(when: reviewHome) { requestReview() }
        .task(id: reviewHome && model.shouldReview && phase == .active) {
            guard reviewHome, model.shouldReview, phase == .active else { return }
            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
            guard !Task.isCancelled, reviewHome else { return }
            if CoreReview.shared.attempt({ requestReview() }) { model.markReviewRequested() }
        }
        .task(id: model.entitlement) {
            guard !Launch.isFree, !model.entitlement.purchasedPro, model.entitlement.isPremium(at: Date()) else { return }
            let remaining = max(0, model.entitlement.trialEnd.timeIntervalSinceNow)
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            model.now = Date()
            model.reschedule()
            model.updateSnapshot()
            lock.transition(phase, enabled: model.faceLock && model.hasPro)
        }
        .task {
            guard !started else { return }; started = true
            if model.faceLock && model.hasPro { lock.locked = true; await lock.unlock() }
            model.reschedule()
            await model.startPurchases()
        }
    }
    private var reviewHome: Bool {
        !model.ephemeral && model.selected == nil && !lock.covered && !lock.locked && model.error == nil
            && model.toast == nil && !model.hasPaywall && !model.welcomeEligible && !model.showMilestone && !model.showInvite
    }

    private var phone: some View {
        NavigationStack {
            TabView(selection: $model.section) {
                DocumentListView(kind: "invoice").tabItem { Label(L.t("Invoices"), systemImage: "receipt") }.tag("invoices")
                DocumentListView(kind: "estimate").tabItem { Label(L.t("Estimates"), systemImage: "doc.text") }.tag("estimates")
                ClientsView().tabItem { Label(L.t("Clients"), systemImage: "person") }.tag("clients")
                MoreView().tabItem { Label(L.t("More"), systemImage: "ellipsis") }.tag("more")
            }
            .navigationDestination(item: $model.selected) { document in DocumentEditor(document: document) }
        }
    }
    private var tablet: some View {
        NavigationSplitView {
            List(selection: Binding<String?>(get: { model.section }, set: { if let value = $0 { model.section = value } })) {
                Label(L.t("Invoices"), systemImage: "receipt").tag("invoices").accessibilityIdentifier("tab.invoices")
                Label(L.t("Estimates"), systemImage: "doc.text").tag("estimates").accessibilityIdentifier("tab.estimates")
                Label(L.t("Clients"), systemImage: "person").tag("clients").accessibilityIdentifier("tab.clients")
                Label(L.t("More"), systemImage: "ellipsis").tag("more").accessibilityIdentifier("tab.more")
            }.navigationTitle(L.t("Invoices")).pageBackground()
        } content: {
            NavigationStack {
                Group {
                    switch model.section {
                    case "estimates": DocumentListView(kind: "estimate")
                    case "clients": ClientsView()
                    case "more": MoreView()
                    default: DocumentListView(kind: "invoice")
                    }
                }
            }
        } detail: {
            NavigationStack {
                if let d = model.selected { DocumentEditor(document: d).id(d.id) }
                else { ContentUnavailableView(L.t("Select a document"), systemImage: "doc.text") }
            }
        }
    }
    @ViewBuilder private var toast: some View {
        if let message = model.toast {
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Design.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(message).font(.subheadline.bold()).accessibilityIdentifier("paid.toast")
                    if model.milestone != nil { Button(L.t("Share card")) { model.showMilestone = true }.font(.caption).accessibilityIdentifier("milestone.share") }
                }
                Spacer()
                if model.undoAction != nil { Button(L.t("Undo")) { model.undoToast() }.accessibilityIdentifier("toast.undo") }
            }.padding(18).foregroundStyle(.white).background(Color(uiColor: .darkGray), in: RoundedRectangle(cornerRadius: 18)).padding(12)
        }
    }
}
