import SwiftUI

enum PremiumScope: Equatable { case main, preview, deposit, report, widgets }

struct PremiumPrompt {
    let feature: PremiumFeature
    let scope: PremiumScope
    let perform: (Bool) -> Void
}

private struct PremiumPresentation: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let scope: PremiumScope

    func body(content: Content) -> some View {
        content
            .alert(L.t("Use this premium feature once for free"), isPresented: promptPresented, presenting: model.premiumPrompt) { prompt in
                Button(L.t("Continue")) {
                    model.premiumPrompt = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(450))
                        if model.hasPro { prompt.perform(false) }
                        else if model.samples.hasUsed(prompt.feature) { model.openPaywall(scope) }
                        else { prompt.perform(true) }
                    }
                }.accessibilityIdentifier("premium.sample.continue")
                Button(L.t("Cancel"), role: .cancel) {}.accessibilityIdentifier("premium.sample.cancel")
            } message: { _ in EmptyView() }
            .fullScreenCover(isPresented: paywallPresented) {
                PaywallView(purchases: model.purchases) { model.paywallScope = nil }.environmentObject(model)
            }
    }

    private var promptPresented: Binding<Bool> {
        Binding(get: { model.premiumPrompt?.scope == scope }, set: { presented in
            if !presented && model.premiumPrompt?.scope == scope { model.premiumPrompt = nil }
        })
    }

    private var paywallPresented: Binding<Bool> {
        Binding(get: { model.paywallScope == scope }, set: { presented in
            if !presented && model.paywallScope == scope { model.paywallScope = nil }
        })
    }
}

extension View {
    func premiumPresentation(_ scope: PremiumScope) -> some View {
        modifier(PremiumPresentation(scope: scope))
    }
}
